//
//  ScrollMatcher.swift
//  Finds how far the content moved between two frames of a scrolling capture.
//  When it is not sure it says so, and nothing is added.
//

import Foundation
import simd

/// Every threshold of the scrolling capture, in one place for tuning.
/// "Per scale" values are multiplied by the display's pixels per point.
enum ScrollTuning {
    /// Grey levels two pixels may differ by and still be the same.
    static let pixelTolerance: UInt8 = 12
    /// A row is one colour when its grey range is at most this.
    static let flatRange: UInt8 = 8
    /// Differing pixels a row may have and still be the same (cursor), per scale.
    static let rowPixels: CGFloat = 6
    /// Columns are sorted into moving and fixed in blocks this wide, per scale.
    static let columnBlock: CGFloat = 16
    /// A block with fewer of its pixels changed than this did not scroll.
    static let fixedColumnChange = 0.01
    /// The scrolling columns must be at least this part of the compared width.
    static let minMovingPart = 0.5
    /// Columns at the right left out of matching (scrollbar), per scale.
    static let scrollbarStrip: CGFloat = 20
    /// Overlap needed: at least this many rows per scale, and this part of the area.
    static let minOverlapRows: CGFloat = 60
    static let minOverlapPart = 0.2
    /// Rows with detail needed in the overlap: per scale, and part of the area.
    static let minDetailRows: CGFloat = 24
    static let minDetailPart = 0.05
    /// The best shift may mismatch this part of the detailed rows.
    static let accept = 0.02
    /// Every other shift must mismatch more than this, and three times the best.
    static let rival = 0.06
    /// A row is busy (text, a picture's edges) with this many sharp steps in it.
    static let edgeStep: UInt8 = 24
    static let busyEdges = 8
    /// Shifts are first proposed from rows shrunk to this many averages, which
    /// may differ this much, then the best ones are checked at full size.
    static let signatureTolerance: UInt8 = 6
    static let candidates = 16
    /// Busy rows that must follow a shift before anything that does not is
    /// forgiven: per scale, and part of the overlap.
    static let evidenceRows: CGFloat = 48
    static let evidencePart = 0.1
    /// Rows not following are grouped across gaps this small, per scale.
    static let blockGap: CGFloat = 10
    /// A group this near the end of the overlap is a header or footer, per
    /// scale, and it may be this part of the area at most.
    static let edgeReach: CGFloat = 24
    static let maxBand = 0.4
    /// Changed blocks inside the overlap: how many, and their part of it.
    static let maxBlocks = 4
    static let maxBlockPart = 0.6
    /// Busy rows needed above and below a block, per scale, unless the rows
    /// that follow fill this part of the overlap.
    static let sideRows: CGFloat = 8
    static let fillPart = 0.4
    /// Another shift that explains this much of what the best one explains
    /// makes it ambiguous.
    static let rivalEvidence = 0.5
    /// Busy rows another shift must explain to mean the layout moved, per scale.
    static let layoutRows: CGFloat = 12

    static let maxHeight = 65_500
    static let maxPixels = 100_000_000
    /// Areas smaller than this (points) cannot be matched.
    static let minArea = CGSize(width: 80, height: 120)

    static func maxRows(width: Int) -> Int { min(maxHeight, maxPixels / max(width, 1)) }
}

/// One frame's grey pixels, tightly packed, top row first.
struct ScrollRows {
    let width: Int
    let height: Int
    let grey: [UInt8]
    /// Columns compared.
    let compared: Int
    /// The grey value of a one-colour row, else -1.
    let flat: [Int16]

    init(grey: [UInt8], width: Int, height: Int, scale: CGFloat) {
        self.init(grey: grey, width: width, height: height,
                  compared: max(1, width - Int(ScrollTuning.scrollbarStrip * scale)))
    }

    private init(grey: [UInt8], width: Int, height: Int, compared: Int) {
        self.grey = grey
        self.width = width
        self.height = height
        self.compared = compared
        var flat = [Int16](repeating: -1, count: height)
        grey.withUnsafeBufferPointer { pixels in
            for y in 0..<height {
                var low: UInt8 = 255, high: UInt8 = 0
                for x in (y * width)..<(y * width + compared) {
                    low = min(low, pixels[x])
                    high = max(high, pixels[x])
                }
                if high - low <= ScrollTuning.flatRange { flat[y] = Int16(low) }
            }
        }
        self.flat = flat
    }

    /// Only these columns, side by side.
    fileprivate func columns(_ ranges: [Range<Int>]) -> ScrollRows {
        var kept: [UInt8] = []
        let total = ranges.reduce(0) { $0 + $1.count }
        kept.reserveCapacity(total * height)
        for y in 0..<height {
            for range in ranges { kept += grey[(y * width + range.lowerBound)..<(y * width + range.upperBound)] }
        }
        return ScrollRows(grey: kept, width: total, height: height, compared: total)
    }

    /// The compared columns split into those that changed since `other` and
    /// those that stayed put (a sidebar, a minimap, a blank margin).
    fileprivate func split(from other: ScrollRows, scale: CGFloat) -> (moving: [Range<Int>], fixed: [Range<Int>]) {
        let size = Int(ScrollTuning.columnBlock * scale)
        var moving: [Range<Int>] = [], fixed: [Range<Int>] = []
        for start in stride(from: 0, to: compared, by: size) {
            let block = start..<min(compared, start + size)
            var changed = 0
            for y in 0..<height {
                for x in block where abs(Int(grey[y * width + x]) - Int(other.grey[y * width + x])) > Int(ScrollTuning.pixelTolerance) {
                    changed += 1
                }
            }
            if Double(changed) < Double(block.count * height) * ScrollTuning.fixedColumnChange {
                fixed.append(block)
            } else {
                moving.append(block)
            }
        }
        return (moving, fixed)
    }

    /// Whether row `i` here and row `j` of `other` differ in at most `limit` pixels.
    func same(_ i: Int, _ other: ScrollRows, _ j: Int, _ limit: Int) -> Bool {
        if flat[i] >= 0 && other.flat[j] >= 0 {
            return abs(Int(flat[i]) - Int(other.flat[j])) <= Int(ScrollTuning.flatRange)
        }
        return grey.withUnsafeBytes { a in
            other.grey.withUnsafeBytes { b in
                var bad = 0, x = 0
                let first = i * width, second = j * other.width
                let tolerance = SIMD16<UInt8>(repeating: ScrollTuning.pixelTolerance)
                while x + 16 <= compared {
                    let u = a.loadUnaligned(fromByteOffset: first + x, as: SIMD16<UInt8>.self)
                    let v = b.loadUnaligned(fromByteOffset: second + x, as: SIMD16<UInt8>.self)
                    let differs = (pointwiseMax(u, v) &- pointwiseMin(u, v)) .> tolerance
                    if any(differs) {
                        for k in 0..<16 where differs[k] { bad += 1 }
                        if bad > limit { return false }
                    }
                    x += 16
                }
                while x < compared {
                    if abs(Int(a[first + x]) - Int(b[second + x])) > Int(ScrollTuning.pixelTolerance) { bad += 1 }
                    x += 1
                }
                return bad <= limit
            }
        }
    }
}

/// A row shrunk to 32 averages, and whether it has text-like detail.
private struct RowSignatures {
    var mean: [SIMD32<UInt8>]
    var busy: [Bool]

    init(_ rows: ScrollRows) {
        let width = rows.width, compared = rows.compared, height = rows.height
        var mean = [SIMD32<UInt8>](repeating: .init(repeating: 0), count: height)
        var busy = [Bool](repeating: false, count: height)
        rows.grey.withUnsafeBufferPointer { p in
            for y in 0..<height {
                let start = y * width
                var edges = 0, last = Int(p[start])
                for bin in 0..<32 {
                    let low = bin * compared / 32, high = max(low + 1, (bin + 1) * compared / 32)
                    var sum = 0
                    for x in low..<min(high, compared) {
                        let value = Int(p[start + x])
                        sum += value
                        if abs(value - last) > Int(ScrollTuning.edgeStep) { edges += 1 }
                        last = value
                    }
                    mean[y][bin] = UInt8(sum / (high - low))
                }
                busy[y] = edges >= ScrollTuning.busyEdges
            }
        }
        self.mean = mean
        self.busy = busy
    }
}

/// How one shift explains a pair of frames. Row numbers are the new frame's.
private struct Verdict {
    var d = 0
    var top = 0
    var bottom = 0
    /// Rows outside the fixed bands compared, and with detail among them.
    var span = 0
    var detail = 0
    /// Mismatching part with only the unchanged bands left out, and with
    /// headers and footers that changed left out too.
    var raw = 1.0
    var part = 1.0
    /// Busy rows that follow the shift.
    var matched: [Int] = []
    /// Groups of rows that do not follow, inside the overlap.
    var blocks: [Range<Int>] = []
    /// Rows forgiven as a header or footer that changed.
    var bands: [Range<Int>] = []
    var core = 0..<0

    var forgiven: [Range<Int>] { bands + blocks }
}

enum ScrollMatch: Equatable {
    enum Refusal: String, Codable, CaseIterable {
        /// The fixed bands leave too little to compare.
        case noRoom
        /// Too few rows with detail in any overlap.
        case noDetail
        /// No shift fits.
        case noFit
        /// More than one shift fits.
        case ambiguous
    }

    case still
    /// `d` > 0: the content moved up. `top` and `bottom` rows are fixed.
    case moved(d: Int, top: Int, bottom: Int)
    case unsure(Refusal)

    struct Found {
        var match: ScrollMatch
        /// Columns left out because they did not scroll with the rest.
        var fixed: [Range<Int>] = []
        /// Take the new frame's pixels from this row of the view down: a picture
        /// loaded, or the layout below moved. Nil when nothing changed.
        var rewrite: Int?
        /// The lower part moved apart from the upper one; `bottom` then says
        /// nothing about a footer.
        var layoutMoved = false
    }

    /// `a` is the last accepted frame, `b` the new one, of equal size.
    static func match(_ a: ScrollRows, _ b: ScrollRows, scale: CGFloat) -> ScrollMatch {
        find(a, b, scale: scale).match
    }

    /// Tries, in order: the whole width; without the columns that did not
    /// scroll; then allowing a few changed blocks inside the overlap.
    static func find(_ a: ScrollRows, _ b: ScrollRows, scale: CGFloat) -> Found {
        let limit = Int(ScrollTuning.rowPixels * scale)
        let stay = (0..<a.height).map { a.same($0, b, $0, limit) }
        if !stay.contains(false) { return Found(match: .still) }

        let whole = Comparison(a, b, stay: stay, scale: scale)
        let clean = whole.decide(blocks: false)
        if case .moved = clean.match { return clean }
        guard case .unsure(let why) = clean.match, why != .ambiguous else { return clean }

        // Part of the area may not scroll with the rest. Try again without the
        // columns that stayed put (a sidebar, a fixed pane), then without a
        // band at the right edge (a minimap, which moves at its own speed).
        if why != .noRoom {
            let (moving, fixed) = a.split(from: b, scale: scale)
            var choices = fixed.isEmpty ? [] : [(moving, fixed)]
            for part in [8, 6, 4] {
                let edge = a.compared - a.compared / part
                choices.append(([0..<edge], [edge..<a.compared]))
            }
            for (kept, left) in choices {
                let width = kept.reduce(0) { $0 + $1.count }
                guard Double(width) >= Double(a.compared) * ScrollTuning.minMovingPart else { continue }
                let part = Comparison(a.columns(kept), b.columns(kept), scale: scale)
                var found = part.decide(blocks: false)
                if case .moved = found.match {
                    found.fixed = left
                    return found
                }
            }
        }

        let changed = whole.decide(blocks: true)
        if case .moved = changed.match { return changed }
        if case .unsure(.ambiguous) = changed.match { return changed }
        return clean
    }
}

/// Two frames and the shifts worth checking between them.
private struct Comparison {
    let a: ScrollRows
    let b: ScrollRows
    let scale: CGFloat
    let stay: [Bool]
    let busy: [Bool]
    let shifts: [Int]
    /// Unchanged rows at the top and bottom, without and with blank rows.
    let still: (top: Int, bottom: Int)
    let limit: Int

    init(_ a: ScrollRows, _ b: ScrollRows, stay known: [Bool]? = nil, scale: CGFloat) {
        self.a = a
        self.b = b
        self.scale = scale
        let limit = Int(ScrollTuning.rowPixels * scale), h = a.height
        self.limit = limit
        let stay = known ?? (0..<h).map { a.same($0, b, $0, limit) }
        self.stay = stay
        var top = 0
        while top < h && stay[top] { top += 1 }
        // Blank space is not a header: keep a band only down to its last detail.
        while top > 0 && a.flat[top - 1] >= 0 { top -= 1 }
        var bottom = 0
        while bottom < h - top && stay[h - 1 - bottom] { bottom += 1 }
        while bottom > 0 && a.flat[h - bottom] >= 0 { bottom -= 1 }
        still = (top, bottom)

        let first = RowSignatures(a), second = RowSignatures(b)
        busy = second.busy
        // Each changed row with detail votes for the shifts that could explain
        // it; a row that could be in many places says little about each.
        var votes = [Double](repeating: 0, count: 2 * h)
        // Rows whose totals are too far apart cannot match; skip them.
        let total = { (mean: SIMD32<UInt8>) in Int(simd_reduce_add(simd_ushort32(truncatingIfNeeded: mean))) }
        let detailed = (top..<(h - bottom)).filter { a.flat[$0] < 0 }.map { (row: $0, total: total(first.mean[$0])) }
            .sorted { $0.total < $1.total }
        let spread = 32 * Int(ScrollTuning.signatureTolerance)
        var places: [Int] = []
        for j in top..<(h - bottom) where b.flat[j] < 0 && !stay[j] {
            places.removeAll(keepingCapacity: true)
            let wanted = second.mean[j]
            let sum = total(wanted)
            var low = 0, high = detailed.count
            while low < high {
                let middle = (low + high) / 2
                if detailed[middle].total < sum - spread { low = middle + 1 } else { high = middle }
            }
            while low < detailed.count && detailed[low].total <= sum + spread {
                let i = detailed[low].row
                let other = first.mean[i]
                if simd_reduce_max(simd_max(wanted, other) &- simd_min(wanted, other)) <= ScrollTuning.signatureTolerance {
                    places.append(i)
                }
                low += 1
            }
            for i in places where i != j { votes[i - j + h] += 1 / Double(places.count) }
        }
        let most = votes.max() ?? 0
        shifts = votes.indices.filter { votes[$0] > 0 && votes[$0] >= most * 0.2 }
            .sorted { votes[$0] > votes[$1] }
            .prefix(ScrollTuning.candidates)
            .map { $0 - h }
    }

    /// Groups of true rows in `rows`, joined across small gaps.
    private func groups(_ rows: Range<Int>, gap: Int, _ included: (Int) -> Bool) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for i in rows where included(i) {
            if let last = found.last, i - last.upperBound <= gap {
                found[found.count - 1] = last.lowerBound..<(i + 1)
            } else {
                found.append(i..<(i + 1))
            }
        }
        return found
    }

    private func verdict(_ d: Int) -> Verdict? {
        let h = a.height
        // Still content (d == 0) has no bands: the unchanged rows are the evidence.
        let fixedTop = d == 0 ? 0 : still.top, fixedBottom = d == 0 ? 0 : still.bottom
        let low = fixedTop, high = h - fixedBottom, span = high - low
        let overlap = max(Int(ScrollTuning.minOverlapRows * scale), Int(Double(span) * ScrollTuning.minOverlapPart))
        guard span > overlap, abs(d) <= span - overlap else { return nil }
        let start = max(low, low - d), end = min(high, high - d)
        var follows = [Bool](repeating: true, count: h)
        var detailed = [Bool](repeating: false, count: h)
        var total = 0, bad = 0
        for i in start..<end {
            detailed[i] = a.flat[i + d] < 0 || b.flat[i] < 0 || a.flat[i + d] != b.flat[i]
            follows[i] = d == 0 ? stay[i] : a.same(i + d, b, i, limit)
            if detailed[i] {
                total += 1
                if !follows[i] { bad += 1 }
            }
        }
        var verdict = Verdict(d: d, top: fixedTop, bottom: fixedBottom, span: end - start)
        verdict.detail = total
        verdict.raw = total > 0 ? Double(bad) / Double(total) : 1

        var runs = groups(start..<end, gap: Int(ScrollTuning.blockGap * scale)) { !follows[$0] }
        // Not for a few stray rows: those stay counted against the shift.
        let real = Int(ScrollTuning.blockGap * scale)
        var from = start, to = end
        if d != 0 {
            let reach = Int(ScrollTuning.edgeReach * scale), most = Int(Double(h) * ScrollTuning.maxBand)
            // A header or footer that changes (translucent, or newly shown).
            // In the old frame it sits `d` rows further on.
            // Rows with detail that follow end a band: what is past them is a block.
            let follow = { (rows: Range<Int>) in rows.contains { self.busy[$0] && follows[$0] } }
            // A see-through bar's blank rows look as if they follow, so its
            // mismatches come in pieces: join those with no text between them.
            while runs.count > 1, runs[0].lowerBound <= from + reach, runs[1].lowerBound - runs[0].upperBound <= reach,
                  !follow(runs[0].upperBound..<runs[1].lowerBound) {
                runs[0] = runs[0].lowerBound..<runs[1].upperBound
                runs.remove(at: 1)
            }
            while runs.count > 1, runs[runs.count - 1].upperBound >= to - reach,
                  runs[runs.count - 1].lowerBound - runs[runs.count - 2].upperBound <= reach,
                  !follow(runs[runs.count - 2].upperBound..<runs[runs.count - 1].lowerBound) {
                let last = runs.removeLast()
                runs[runs.count - 1] = runs[runs.count - 1].lowerBound..<last.upperBound
            }
            while let run = runs.first, run.lowerBound <= from + reach, run.count >= real,
                  !follow(from..<max(from, run.lowerBound)) {
                let size = d > 0 ? run.upperBound : run.upperBound + d
                guard size <= most else { break }
                verdict.top = max(verdict.top, size)
                verdict.bands.append(run)
                from = run.upperBound
                runs.removeFirst()
            }
            // A header's last rows (a separator) may sit apart from its text.
            while verdict.top > 0, let run = runs.first, run.lowerBound <= max(from, verdict.top) + reach, run.count < real {
                let size = d > 0 ? run.upperBound : run.upperBound + d
                guard size <= most else { break }
                verdict.top = max(verdict.top, size)
                from = run.upperBound
                runs.removeFirst()
            }
            while let run = runs.last, run.upperBound >= to - reach, run.count >= real,
                  !follow(min(to, run.upperBound)..<to) {
                let size = h - (d > 0 ? run.lowerBound + d : run.lowerBound)
                guard size <= most else { break }
                verdict.bottom = max(verdict.bottom, size)
                verdict.bands.append(run)
                to = run.lowerBound
                runs.removeLast()
            }
            while verdict.bottom > 0, let run = runs.last, run.upperBound >= min(to, h - verdict.bottom) - reach, run.count < real {
                let size = h - (d > 0 ? run.lowerBound + d : run.lowerBound)
                guard size <= most, size <= verdict.bottom + reach else { break }
                verdict.bottom = max(verdict.bottom, size)
                to = run.lowerBound
                runs.removeLast()
            }
        }
        verdict.blocks = runs
        verdict.core = from..<max(from, to)
        var inside = [Bool](repeating: false, count: h)
        for run in runs { for i in run { inside[i] = true } }
        var n = 0, wrong = 0
        for i in verdict.core where detailed[i] {
            n += 1
            if !follows[i] { wrong += 1 }
            if follows[i] && !inside[i] && busy[i] { verdict.matched.append(i) }
        }
        verdict.part = n > 0 ? Double(wrong) / Double(n) : 1
        verdict.detail = n
        return verdict
    }

    private func needed(_ verdict: Verdict) -> Int {
        max(Int(ScrollTuning.evidenceRows * scale), Int(Double(verdict.span) * ScrollTuning.evidencePart))
    }

    /// Whether the changed blocks are few, compact and surrounded by evidence.
    private func blocksExplained(_ verdict: Verdict) -> Bool {
        let side = Int(ScrollTuning.sideRows * scale)
        let blocks = verdict.blocks
        guard !blocks.isEmpty, blocks.count <= ScrollTuning.maxBlocks, verdict.matched.count >= needed(verdict),
              Double(blocks.reduce(0) { $0 + $1.count }) <= Double(verdict.core.count) * ScrollTuning.maxBlockPart
        else { return false }
        if Double(verdict.matched.count) >= Double(verdict.core.count) * ScrollTuning.fillPart { return true }
        // At an end of the overlap there is only one side to look at.
        let reach = Int(ScrollTuning.edgeReach * scale)
        return blocks.allSatisfy { block in
            (block.lowerBound <= verdict.core.lowerBound + reach
                || verdict.matched.filter { $0 < block.lowerBound }.count >= side)
                && (block.upperBound >= verdict.core.upperBound - reach
                    || verdict.matched.filter { $0 >= block.upperBound }.count >= side)
        }
    }

    /// The busy rows that `verdict` leaves unexplained and shift `d` explains.
    private func explained(by d: Int, of verdict: Verdict) -> [Int] {
        let h = a.height
        return verdict.forgiven.joined().filter { i in
            !stay[i] && busy[i] && i + d >= 0 && i + d < h && a.same(i + d, b, i, limit)
        }
    }

    func decide(blocks: Bool) -> ScrollMatch.Found {
        let detailRows = { (verdict: Verdict) in
            max(Int(ScrollTuning.minDetailRows * self.scale), Int(Double(verdict.span) * ScrollTuning.minDetailPart))
        }
        var all = shifts.compactMap(verdict)
        // The view may not have moved while something in it changed.
        if blocks, let same = verdict(0) { all.append(same) }
        let detailed = all.filter { $0.detail >= detailRows($0) }
        if detailed.isEmpty {
            let room = a.height - still.top - still.bottom
            let small = room <= max(Int(ScrollTuning.minOverlapRows * scale), Int(Double(room) * ScrollTuning.minOverlapPart))
            let plain = (0..<a.height).filter { b.flat[$0] < 0 }.count
            return .init(match: .unsure(small ? .noRoom : plain < Int(ScrollTuning.minDetailRows * scale) ? .noDetail : .noFit))
        }

        /// Fits with no changed block: the rule for an ordinary page. With a
        /// header or footer forgiven, the rows that follow must have real text
        /// in them, as many as any fit needs.
        func fits(_ v: Verdict) -> Bool {
            guard v.d != 0, v.part <= ScrollTuning.accept else { return false }
            return v.bands.isEmpty || v.matched.count >= Int(ScrollTuning.minDetailRows * scale)
        }
        let usable = detailed.filter { blocks ? fits($0) || blocksExplained($0) : fits($0) }
        // Fewest mismatches for an ordinary fit, else the most rows explained.
        let order = usable.sorted {
            blocks ? $0.matched.count > $1.matched.count : ($0.part, -$0.detail) < ($1.part, -$1.detail)
        }
        // A layout that moved: part follows one shift and part another. Only the
        // upper part, tied to what is already there, can be trusted.
        let layout = Int(ScrollTuning.layoutRows * scale)
        for v in detailed.sorted(by: { ($0.matched.first ?? .max) < ($1.matched.first ?? .max) }) {
            var split: Int?
            for other in shifts where other != v.d {
                let rows = explained(by: other, of: v)
                guard rows.count >= layout, let first = rows.first else { continue }
                split = min(split ?? .max, first)
            }
            guard let split else { continue }
            let above = v.matched.filter { $0 < split }
            let wrong = v.blocks.filter { $0.lowerBound < split }
            guard above.count >= needed(v), wrong.allSatisfy({ $0.count < Int(ScrollTuning.blockGap * scale) }),
                  v.d >= 0, !detailed.contains(where: { $0.d != v.d && Double($0.matched.filter { $0 < split }.count)
                      >= Double(above.count) * ScrollTuning.rivalEvidence })
            else { continue }
            let start = v.forgiven.first { $0.contains(split) }?.lowerBound ?? split
            return .init(match: .moved(d: v.d, top: v.d == 0 ? 0 : still.top, bottom: still.bottom),
                         rewrite: start, layoutMoved: true)
        }

        guard let best = order.first else { return .init(match: .unsure(.noFit)) }
        // Another shift that explains the frame about as well, or explains rows
        // this one cannot.
        let rival = max(ScrollTuning.rival, best.part * 3)
        let others = detailed.filter { $0.d != best.d }
        let ordinary = fits(best)
        let explains = { (other: Verdict) in
            Double(other.matched.count) >= Double(best.matched.count) * ScrollTuning.rivalEvidence
        }
        if others.contains(where: { other in
            // A fit with changed blocks is judged by what each shift explains.
            if !ordinary { return explains(other) }
            return other.raw <= rival || (!best.bands.isEmpty && explains(other))
        }) { return .init(match: .unsure(.ambiguous)) }
        if shifts.contains(where: { $0 != best.d && explained(by: $0, of: best).count >= layout }) {
            return .init(match: .unsure(.noFit))
        }
        // Newer pixels for whatever did not follow.
        let changed = best.blocks.filter { $0.count >= Int(ScrollTuning.blockGap * scale) }
        let rewrite = changed.map(\.lowerBound).min()
        return .init(match: .moved(d: best.d, top: best.top, bottom: best.bottom), rewrite: rewrite)
    }
}
