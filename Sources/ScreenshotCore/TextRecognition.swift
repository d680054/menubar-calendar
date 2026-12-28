//
//  TextRecognition.swift
//  On-device text recognition with Vision, and putting its pieces in order.
//

import CoreGraphics
import Vision

/// One recognised piece. `box` is in image pixels with a bottom-left origin.
struct TextPiece: Equatable {
    var string: String
    var box: CGRect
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
    static func text(_ pieces: [TextPiece]) -> String {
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
        var result = "", bottom: CGFloat?
        for line in lines {
            let ordered = line.sorted { $0.box.minX < $1.box.minX }
            let height = ordered.map(\.box.height).max() ?? 0
            let top = ordered.map(\.box.maxY).max() ?? 0
            if let bottom { result += bottom - top > height * 1.2 ? "\n\n" : "\n" }
            bottom = ordered.map(\.box.minY).min()
            var string = ""
            for piece in ordered {
                if let last = string.last, let first = piece.string.first, !(isCJK(last) && isCJK(first)) {
                    string += " "
                }
                string += piece.string
            }
            result += tightened(string)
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
        let first = try pass(image, request)
        // With Chinese listed first (needed to read it at all) plain English is
        // read slightly worse, so text without any Chinese is read once more.
        guard !first.isEmpty, !first.contains(where: TextLayout.isCJK),
              request.recognitionLanguages.contains("en-US") else { return first }
        let languages = request.recognitionLanguages
        request.recognitionLanguages = ["en-US"]
        defer { request.recognitionLanguages = languages }
        return try pass(image, request)
    }

    private static func pass(_ image: CGImage, _ request: VNRecognizeTextRequest) throws -> String {
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let pieces = (request.results ?? []).compactMap { observation -> TextPiece? in
            guard let best = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return TextPiece(string: best.string, box: CGRect(
                x: box.minX * CGFloat(image.width), y: box.minY * CGFloat(image.height),
                width: box.width * CGFloat(image.width), height: box.height * CGFloat(image.height)))
        }
        return TextLayout.text(pieces)
    }
}
