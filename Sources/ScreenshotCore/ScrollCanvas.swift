//
//  ScrollCanvas.swift
//  The tall image of a scrolling capture, kept in strips, and its small
//  preview. Rows are added only for frames the matcher is sure about.
//

import CoreGraphics
import Foundation

/// A captured frame: BGRA pixels and their grey values, both tightly packed.
struct ScrollFrame {
    let width: Int
    let height: Int
    let bgra: [UInt8]
    let rows: ScrollRows

    /// Copies a BGRA buffer whose rows may be padded.
    init(bgra base: UnsafeRawPointer, width: Int, height: Int, bytesPerRow: Int, scale: CGFloat) {
        self.width = width
        self.height = height
        let tight = width * 4
        let pixels = [UInt8](unsafeUninitializedCapacity: tight * height) { buffer, count in
            for y in 0..<height {
                memcpy(buffer.baseAddress! + y * tight, base + y * bytesPerRow, tight)
            }
            count = tight * height
        }
        bgra = pixels
        let grey = [UInt8](unsafeUninitializedCapacity: width * height) { buffer, count in
            pixels.withUnsafeBufferPointer { p in
                for i in 0..<(width * height) {
                    buffer[i] = UInt8((Int(p[i * 4]) * 29 + Int(p[i * 4 + 1]) * 150 + Int(p[i * 4 + 2]) * 77) >> 8)
                }
            }
            count = width * height
        }
        rows = ScrollRows(grey: grey, width: width, height: height, scale: scale)
    }
}

/// Rows of equal length in fixed-size strips.
struct StripStore {
    static let stripRows = 256

    let rowBytes: Int
    private var strips: [[UInt8]] = []
    private(set) var count = 0

    init(rowBytes: Int) { self.rowBytes = rowBytes }

    mutating func truncate(to rows: Int) {
        let rows = max(0, min(rows, count))
        let full = rows / Self.stripRows, rest = rows % Self.stripRows
        strips.removeLast(strips.count - full - (rest > 0 ? 1 : 0))
        if rest > 0 { strips[full].removeLast(strips[full].count - rest * rowBytes) }
        count = rows
    }

    mutating func append(_ bytes: ArraySlice<UInt8>) {
        var next = bytes.startIndex
        while next < bytes.endIndex {
            if count % Self.stripRows == 0 {
                strips.append([])
                strips[strips.count - 1].reserveCapacity(Self.stripRows * rowBytes)
            }
            let room = (Self.stripRows - count % Self.stripRows) * rowBytes
            let end = min(bytes.endIndex, next + room)
            strips[strips.count - 1] += bytes[next..<end]
            count += (end - next) / rowBytes
            next = end
        }
    }

    func row(_ y: Int) -> ArraySlice<UInt8> {
        let start = (y % Self.stripRows) * rowBytes
        return strips[y / Self.stripRows][start..<(start + rowBytes)]
    }

    mutating func overwrite(row y: Int, at offset: Int, with bytes: ArraySlice<UInt8>) {
        let start = (y % Self.stripRows) * rowBytes + offset
        strips[y / Self.stripRows].replaceSubrange(start..<(start + bytes.count), with: bytes)
    }

    /// All rows in one buffer, releasing each strip as it is copied.
    mutating func join(extra: ArraySlice<UInt8>) -> Data {
        var data = Data(capacity: count * rowBytes + extra.count)
        for i in strips.indices {
            data.append(contentsOf: strips[i])
            strips[i] = []
        }
        strips = []
        count = 0
        data.append(contentsOf: extra)
        return data
    }
}

struct ScrollCanvas {
    enum Step: Equatable {
        /// Nothing new: no movement, or above where the capture started.
        case still
        case unsure(ScrollMatch.Refusal)
        /// Rows from `changed` on are new or gone. `atLimit`: no more fit.
        case added(changed: Int, atLimit: Bool)
    }

    let width: Int
    let scale: CGFloat
    let maxRows: Int
    private var reference: ScrollFrame
    private(set) var store: StripStore
    private var started = false
    private var position = 0
    private var footer = 0
    /// The bands at the top that have not followed, one for each movement. The
    /// middle one is the header: one frame can mistake a changed block for it,
    /// or miss a see-through header altogether.
    private var tops: [Int] = []
    private var header: Int { tops.isEmpty ? 0 : tops.sorted()[tops.count / 2] }
    /// The highest row healed since the last step, for the preview.
    private var healed: Int?
    /// Part of the area did not scroll with the rest; it repeats down the image.
    private(set) var partial = false

    init(first: ScrollFrame, scale: CGFloat, maxRows: Int? = nil) {
        width = first.width
        self.scale = scale
        self.maxRows = maxRows ?? ScrollTuning.maxRows(width: first.width)
        reference = first
        store = StripStore(rowBytes: first.width * 4)
        store.append(first.bgra[0..<(min(first.height, self.maxRows) * first.width * 4)])
    }

    /// Height of the image as it would be saved now.
    var height: Int { store.count + footerRows }

    mutating func add(_ frame: ScrollFrame) -> Step {
        guard frame.width == width, frame.height == reference.height else { return .unsure(.noFit) }
        let found = ScrollMatch.find(reference.rows, frame.rows, scale: scale)
        let fixed = found.fixed
        switch found.match {
        case .still: return .still
        case .unsure(let why): return .unsure(why)
        case .moved(let d, let top, var bottom):
            let h = frame.height, row = width * 4
            guard position + d >= 0 else { return .still }
            // Never leave a gap: the new view must reach what is stored.
            guard position + d + top <= store.count else { return .unsure(.noRoom) }
            // Nothing moved, so what was known about the footer still holds.
            if d == 0 || found.layoutMoved { bottom = max(footer, found.layoutMoved ? bottom : 0) }
            // The first movement shows where the footer starts.
            if !started && d != 0 {
                started = true
                store.truncate(to: h - bottom)
            }
            // Where the footer was in the last view: rows from here on may hold
            // it, if it was underestimated then.
            let edge = position + h - bottom - Int(ScrollTuning.blockGap * scale)
            position += d
            footer = bottom
            if d != 0 {
                tops.append(top)
                if tops.count > 31 { tops.removeFirst() }
            }
            let end = position + h - bottom
            var changed = store.count
            var atLimit = false
            if d < 0 {
                // Backwards only removes blank rows below the view (end bounce).
                while store.count > end && isBlank(store.count - 1) { store.truncate(to: store.count - 1) }
                changed = store.count
            } else {
                // Rewrite the lower half of the view (late content), add the
                // rest; higher up where a block or the layout changed.
                var from = max(position + top, position + h / 2)
                if d > 0 && started { from = min(from, max(position + top, edge)) }
                // Never up into the header. Its lowest rows (blank space, a
                // separator) may pass for content, so leave a margin under it.
                let gap = Int(ScrollTuning.edgeReach * scale)
                let under = header > 0 ? header + gap : 0
                if let rewrite = found.rewrite { from = min(from, position + max(rewrite, under)) }
                from = max(0, min(store.count, from))
                let cap = maxRows - bottom
                atLimit = end >= cap
                let to = min(end, cap)
                if to > from {
                    // Columns that do not scroll keep what is already there.
                    let old = fixed.isEmpty ? [] : (from..<min(to, store.count)).map { Array(store.row($0)) }
                    store.truncate(to: from)
                    store.append(frame.bgra[((from - position) * row)..<((to - position) * row)])
                    for (i, bytes) in old.enumerated() {
                        for range in fixed {
                            store.overwrite(row: from + i, at: range.lowerBound * 4,
                                            with: bytes[(range.lowerBound * 4)..<(range.upperBound * 4)])
                        }
                    }
                    changed = from
                }
            }
            if d != 0 && fixed.isEmpty { heal(with: frame, d: d, rows: max(top, header)..<max(top, header, h - bottom)) }
            reference = frame
            if !fixed.isEmpty { partial = true }
            changed = min(changed, healed ?? changed)
            healed = nil
            return .added(changed: changed, atLimit: atLimit)
        }
    }

    /// Rows with detail that two frames show the same, moved by the shift, are
    /// content. Where the image has something else there (a picture that had not
    /// loaded), it takes the newer pixels. Headers stay put, so never qualify.
    private mutating func heal(with frame: ScrollFrame, d: Int, rows: Range<Int>) {
        let h = frame.height, row = width * 4, limit = Int(ScrollTuning.rowPixels * scale)
        for i in rows where i + d >= 0 && i + d < h {
            let y = position + i
            guard y < store.count, frame.rows.flat[i] < 0, !reference.rows.same(i, frame.rows, i, limit),
                  reference.rows.same(i + d, frame.rows, i, limit) else { continue }
            let newer = frame.bgra[(i * row)..<((i + 1) * row)]
            if store.row(y) != newer {
                store.overwrite(row: y, at: 0, with: newer)
                healed = min(healed ?? y, y)
            }
        }
    }

    /// The footer goes under the image once, if the image ends at the view or
    /// the footer has something in it.
    private var footerRows: Int {
        guard started, footer > 0 else { return 0 }
        let h = reference.height
        let real = (h - footer..<h).contains { reference.rows.flat[$0] != reference.rows.flat[h - 1] || reference.rows.flat[$0] < 0 }
        guard store.count == position + h - footer || real else { return 0 }
        return max(0, min(footer, maxRows - store.count))
    }

    private func isBlank(_ y: Int) -> Bool {
        let bytes = store.row(y)
        var low = 255, high = 0
        var i = bytes.startIndex
        let end = bytes.startIndex + max(1, width - Int(ScrollTuning.scrollbarStrip * scale)) * 4
        while i < end {
            let grey = (Int(bytes[i]) * 29 + Int(bytes[i + 1]) * 150 + Int(bytes[i + 2]) * 77) >> 8
            low = min(low, grey)
            high = max(high, grey)
            i += 4
        }
        return high - low <= Int(ScrollTuning.flatRange)
    }

    /// The finished image. The canvas is empty afterwards.
    mutating func image(colorSpace: CGColorSpace) -> CGImage? {
        let h = reference.height, rows = footerRows, total = store.count + rows
        let extra = rows > 0 ? reference.bgra[((h - footer) * width * 4)..<((h - footer + rows) * width * 4)] : []
        let data = store.join(extra: extra)
        return Self.image(data, width: width, height: total, colorSpace: colorSpace)
    }

    static func image(_ data: Data, width: Int, height: Int, colorSpace: CGColorSpace) -> CGImage? {
        guard width > 0, height > 0, let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: info),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// A small copy of the canvas. Only rows that changed are scaled again.
struct ScrollPreview {
    let width: Int
    private let factor: Double
    private var store: StripStore

    init(sourceWidth: Int, width: Int) {
        self.width = max(1, min(width, sourceWidth))
        factor = Double(self.width) / Double(max(sourceWidth, 1))
        store = StripStore(rowBytes: self.width * 4)
    }

    var height: Int { store.count }

    mutating func update(from canvas: ScrollCanvas, changed: Int) {
        let source = canvas.store
        store.truncate(to: Int(Double(changed) * factor))
        let target = Int(Double(source.count) * factor)
        guard target > store.count else { return }
        let step = 1 / factor
        var line = [UInt8](repeating: 255, count: width * 4)
        for y in store.count..<target {
            // Up to 3 × 3 samples of the block: enough for readable text.
            let rows = (0..<3).map { min(source.count - 1, Int((Double(y) + (Double($0) + 0.5) / 3) * step)) }
                .map { source.row($0) }
            for x in 0..<width {
                var b = 0, g = 0, r = 0
                for i in 0..<3 {
                    let sx = min(canvas.width - 1, Int((Double(x) + (Double(i) + 0.5) / 3) * step)) * 4
                    for bytes in rows {
                        b += Int(bytes[bytes.startIndex + sx])
                        g += Int(bytes[bytes.startIndex + sx + 1])
                        r += Int(bytes[bytes.startIndex + sx + 2])
                    }
                }
                line[x * 4] = UInt8(b / 9)
                line[x * 4 + 1] = UInt8(g / 9)
                line[x * 4 + 2] = UInt8(r / 9)
            }
            store.append(line[...])
        }
    }

    /// The newest `rows` rows.
    func tail(rows: Int, colorSpace: CGColorSpace) -> CGImage? {
        let first = max(0, store.count - rows)
        var data = Data(capacity: (store.count - first) * store.rowBytes)
        for y in first..<store.count { data.append(contentsOf: store.row(y)) }
        return ScrollCanvas.image(data, width: width, height: store.count - first, colorSpace: colorSpace)
    }
}
