//
//  TextRecognition.swift
//  On-device text recognition with Vision, and putting its pieces in order.
//

import CoreGraphics
import Foundation
import Vision

/// One recognised piece. `box` is in image pixels with a bottom-left origin.
struct TextPiece: Equatable {
    var string: String
    var box: CGRect
}

/// One line as laid out, with where it was (image pixels, bottom left origin).
struct TextLine: Equatable {
    var text: String
    var box: CGRect
    /// The gap above is clearly a paragraph break.
    var gapBefore = false
}

enum TextLayout {
    static func isCJK(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return (0x3000...0x30FF).contains(v)      // CJK punctuation, kana
            || (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v)
            || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFFEF).contains(v) // full width
            || (0x20000...0x3FFFF).contains(v)
    }

    /// Removes spaces between two Chinese characters or their punctuation.
    static func tightened(_ text: String) -> String {
        let chars = Array(text)
        var result = ""
        for (i, c) in chars.enumerated() {
            if c == " ", let previous = result.last, isCJK(previous),
               let next = chars[(i + 1)...].first(where: { $0 != " " }), isCJK(next) { continue }
            result.append(c)
        }
        return result
    }

    /// Lines top to bottom, pieces on one line left to right, and a blank line
    /// where the gap is clearly a paragraph break.
    static func text(_ pieces: [TextPiece]) -> String { text(lines(pieces)) }

    static func text(_ lines: [TextLine]) -> String {
        lines.enumerated().map { i, line in
            (i == 0 ? "" : line.gapBefore ? "\n\n" : "\n") + line.text
        }.joined()
    }

    static func lines(_ pieces: [TextPiece]) -> [TextLine] {
        var lines: [[TextPiece]] = []
        for piece in pieces.sorted(by: { $0.box.midY > $1.box.midY }) {
            // Same line: the middle of one is within the height of the other.
            if let last = lines.last?.first,
               abs(last.box.midY - piece.box.midY) < min(last.box.height, piece.box.height) / 2 {
                lines[lines.count - 1].append(piece)
            } else {
                lines.append([piece])
            }
        }
        var result: [TextLine] = [], bottom: CGFloat?
        for line in lines {
            let ordered = line.sorted { $0.box.minX < $1.box.minX }
            let height = ordered.map(\.box.height).max() ?? 0
            let top = ordered.map(\.box.maxY).max() ?? 0
            let gap = bottom.map { $0 - top > height * 1.2 } ?? false
            bottom = ordered.map(\.box.minY).min()
            var string = ""
            for piece in ordered {
                if let last = string.last, let first = piece.string.first, !(isCJK(last) && isCJK(first)) {
                    string += " "
                }
                string += piece.string
            }
            let box = ordered.dropFirst().reduce(ordered[0].box) { $0.union($1.box) }
            result.append(TextLine(text: tightened(string), box: box, gapBefore: gap))
        }
        return result
    }
}

enum TextRecognizer {
    static let wantedLanguages = ["zh-Hans", "zh-Hant", "en-US"]

    enum Failure: Error { case noLanguages }

    /// An accurate, language-corrected request for the wanted languages this
    /// macOS actually supports.
    static func request() throws -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = try request.supportedRecognitionLanguages()
        let languages = wantedLanguages.filter(supported.contains)
        guard !languages.isEmpty else { throw Failure.noLanguages }
        request.recognitionLanguages = languages
        return request
    }

    /// Blocks until done; call off the main thread. `request.cancel()` stops it.
    static func text(in image: CGImage, using request: VNRecognizeTextRequest) throws -> String {
        TextLayout.text(try lines(in: image, using: request))
    }

    static func lines(in image: CGImage, using request: VNRecognizeTextRequest) throws -> [TextLine] {
        let first = try pass(image, request)
        // With Chinese listed first (needed to read it at all) plain English is
        // read slightly worse, so text without any Chinese is read once more.
        guard !first.isEmpty, !first.contains(where: { $0.text.contains(where: TextLayout.isCJK) }),
              request.recognitionLanguages.contains("en-US") else { return first }
        let languages = request.recognitionLanguages
        request.recognitionLanguages = ["en-US"]
        defer { request.recognitionLanguages = languages }
        return try pass(image, request)
    }

    private static func pass(_ image: CGImage, _ request: VNRecognizeTextRequest) throws -> [TextLine] {
        TextLayout.lines(try pieces(image, request))
    }

    static func pieces(_ image: CGImage, _ request: VNRecognizeTextRequest) throws -> [TextPiece] {
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { observation -> TextPiece? in
            guard let best = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return TextPiece(string: best.string, box: CGRect(
                x: box.minX * CGFloat(image.width), y: box.minY * CGFloat(image.height),
                width: box.width * CGFloat(image.width), height: box.height * CGFloat(image.height)))
        }
    }
}

// MARK: Tall images

/// Vision reads nothing from a very tall image, so it is read in overlapping
/// tiles and the pieces are put together by where they are.
enum TextTiles {
    static let maxHeight = 2000
    /// Taller than any line of text expected (240 px is 120 pt at 2x).
    static let overlap = 240
    /// Tiles read at the same time.
    static let atOnce = 2

    /// Top to bottom, in pixels from the top left.
    static func tiles(width: Int, height: Int) -> [CGRect] {
        let size = min(maxHeight, max(800, width * 2))
        var result: [CGRect] = []
        var top = 0
        while top + size < height {
            result.append(CGRect(x: 0, y: top, width: width, height: size))
            top += size - overlap
        }
        // The last one reaches back so that it is not a sliver.
        let last = max(0, height - size)
        result.append(CGRect(x: 0, y: last, width: width, height: height - last))
        return result
    }

    /// `pieces[i]` came from `tiles[i]`, already placed in the whole image
    /// (bottom left origin). A line seen by two tiles is kept once, from the
    /// tile where it is further from the cut edge. Position decides; equal
    /// text only helps where two readings overlap less, never on its own.
    static func merged(_ pieces: [[TextPiece]], tiles: [CGRect], height: Int) -> [TextPiece] {
        var all: [(tile: Int, room: CGFloat, piece: TextPiece)] = []
        for (i, list) in pieces.enumerated() {
            let top = tiles[i].minY > 0 ? CGFloat(height) - tiles[i].minY : CGFloat.infinity
            let bottom = tiles[i].maxY < CGFloat(height) ? CGFloat(height) - tiles[i].maxY : -CGFloat.infinity
            for piece in list {
                all.append((i, min(top - piece.box.maxY, piece.box.minY - bottom), piece))
            }
        }
        all.sort { $0.room != $1.room ? $0.room > $1.room : $0.tile < $1.tile }
        // Kept pieces by the tile they came from: only neighbours can double.
        var kept = [[TextPiece]](repeating: [], count: tiles.count)
        for entry in all {
            let others = tiles.indices.filter { $0 != entry.tile && tiles[$0].intersects(tiles[entry.tile]) }
            if !others.contains(where: { kept[$0].contains { samePlace($0, entry.piece) } }) {
                kept[entry.tile].append(entry.piece)
            }
        }
        return kept.flatMap { $0 }
    }

    static func samePlace(_ a: TextPiece, _ b: TextPiece) -> Bool {
        let h = min(a.box.maxY, b.box.maxY) - max(a.box.minY, b.box.minY)
        let w = min(a.box.maxX, b.box.maxX) - max(a.box.minX, b.box.minX)
        guard h > 0, w > 0 else { return false }
        let tall = h / max(1, min(a.box.height, b.box.height))
        let wide = w / max(1, min(a.box.width, b.box.width))
        return wide >= 0.5 && (tall >= 0.6 || (tall >= 0.3 && a.string == b.string))
    }
}

/// Stops a tiled recognition, including the requests that are running.
final class TextCancel: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [VNRequest] = []
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() {
        lock.withLock {
            cancelled = true
            requests.forEach { $0.cancel() }
            requests = []
        }
    }

    fileprivate func add(_ request: VNRequest) {
        lock.withLock {
            if cancelled { request.cancel() } else { requests.append(request) }
        }
    }
}

extension TextRecognizer {
    /// Like `text(in:using:)` for a tall image. Blocks; call off the main
    /// thread. `progress` gets tiles read and tiles to read, from any thread.
    static func tallText(in image: CGImage, cancel: TextCancel,
                         progress: @escaping (Int, Int) -> Void) throws -> String {
        TextLayout.text(try tallLines(in: image, cancel: cancel, progress: progress))
    }

    static func tallLines(in image: CGImage, cancel: TextCancel,
                          progress: @escaping (Int, Int) -> Void) throws -> [TextLine] {
        let languages = try request().recognitionLanguages
        let tiles = TextTiles.tiles(width: image.width, height: image.height)
        let lock = NSLock()
        var done = 0, chinese = false

        func read(_ languages: [String], passes: Int) throws -> [TextPiece] {
            var pieces = [[TextPiece]](repeating: [], count: tiles.count)
            var failure: Error?
            for first in stride(from: 0, to: tiles.count, by: TextTiles.atOnce) {
                if cancel.isCancelled { throw CancellationError() }
                let batch = min(TextTiles.atOnce, tiles.count - first)
                DispatchQueue.concurrentPerform(iterations: batch) { n in
                    let i = first + n, tile = tiles[i]
                    let result = Result { () throws -> [TextPiece] in
                        try autoreleasepool {
                            let request = try request()
                            request.recognitionLanguages = languages
                            cancel.add(request)
                            guard let part = image.cropping(to: tile) else { return [] }
                            let below = CGFloat(image.height) - tile.maxY
                            return try self.pieces(part, request).map {
                                TextPiece(string: $0.string, box: $0.box.offsetBy(dx: 0, dy: below))
                            }
                        }
                    }
                    lock.lock()
                    defer { lock.unlock() }
                    switch result {
                    case .success(let found):
                        pieces[i] = found
                        if found.contains(where: { $0.string.contains(where: TextLayout.isCJK) }) { chinese = true }
                        done += 1
                        progress(done, chinese ? tiles.count : tiles.count * passes)
                    case .failure(let error):
                        failure = error
                    }
                }
                if cancel.isCancelled { throw CancellationError() }
                if let failure { throw failure }
            }
            return TextTiles.merged(pieces, tiles: tiles, height: image.height)
        }

        // As for one screenshot: text without any Chinese is read once more.
        let again = languages.contains("en-US")
        let first = try read(languages, passes: again ? 2 : 1)
        guard again, !first.isEmpty, !chinese else { return TextLayout.lines(first) }
        return TextLayout.lines(try read(["en-US"], passes: 2))
    }
}
