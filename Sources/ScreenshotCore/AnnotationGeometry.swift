//
//  AnnotationGeometry.swift
//  Bounds, hit testing, moving, resizing and Shift constraints for marks.
//

import CoreGraphics

enum MarkHandle: Equatable {
    case box(Handle)
    case start, end
}

enum AnnotationGeometry {
    static let tolerance: CGFloat = 6
    /// Drags smaller than this leave no mark (the pencil makes a dot).
    static let smallestDrag: CGFloat = 3
    static let thinnestHighlight: CGFloat = 2

    static func box(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private static func pointsBox(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        return points.reduce(CGRect(origin: first, size: .zero)) { rect, p in
            let x0 = min(rect.minX, p.x), y0 = min(rect.minY, p.y)
            return CGRect(x: x0, y: y0, width: max(rect.maxX, p.x) - x0, height: max(rect.maxY, p.y) - y0)
        }
    }

    /// The shape's own frame, without stroke width.
    static func frame(_ mark: Annotation) -> CGRect {
        switch mark.shape {
        case .rectangle(let r), .ellipse(let r), .pixelate(let r), .cover(let r), .highlight(let r): return r
        case .number(let c):
            let d = mark.style.size
            return CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
        case .line(let a, let b), .arrow(let a, let b): return box(a, b)
        case .freehand(let points): return pointsBox(points)
        case .text(let origin, let string):
            let size = AnnotationRenderer.textSize(string, fontSize: mark.style.size)
            return CGRect(x: origin.x, y: origin.y - size.height, width: size.width, height: size.height)
        }
    }

    /// Everything the mark paints, for redrawing.
    static func paintedBounds(_ mark: Annotation) -> CGRect {
        var reach = mark.style.size / 2 + 2
        if case .arrow = mark.shape { reach = arrowHeadLength(size: mark.style.size, length: .infinity) }
        if case .text = mark.shape { reach = mark.style.size / 4 }
        // Their size is not a stroke width.
        if [.pixelate, .cover, .highlight, .number].contains(mark.tool) { reach = 2 }
        return frame(mark).insetBy(dx: -reach, dy: -reach)
    }

    // MARK: Arrow

    static func arrowHeadLength(size: CGFloat, length: CGFloat) -> CGFloat {
        min(size * 3 + 8, length * 0.6)
    }

    /// Head triangle: tip (exactly the end point) and the two base corners.
    static func arrowHead(from a: CGPoint, to b: CGPoint, size: CGFloat) -> [CGPoint] {
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return [b, b, b] }
        let head = arrowHeadLength(size: size, length: length)
        let ux = (b.x - a.x) / length, uy = (b.y - a.y) / length
        let base = CGPoint(x: b.x - ux * head, y: b.y - uy * head)
        let half = head * 0.45
        return [b, CGPoint(x: base.x - uy * half, y: base.y + ux * half),
                CGPoint(x: base.x + uy * half, y: base.y - ux * half)]
    }

    // MARK: Hit testing

    static func distance(_ p: CGPoint, segment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let t = lengthSquared == 0 ? 0 : min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared, 0), 1)
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    private static func distance(_ p: CGPoint, polyline: [CGPoint]) -> CGFloat {
        guard polyline.count > 1 else {
            return polyline.first.map { hypot(p.x - $0.x, p.y - $0.y) } ?? .infinity
        }
        return zip(polyline, polyline.dropFirst()).map { distance(p, segment: $0, $1) }.min()!
    }

    private static func corners(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
         CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
         CGPoint(x: r.minX, y: r.minY)]
    }

    /// Outlines are hit on the stroke only; text, pixelated, covered and
    /// highlighted areas and numbered markers anywhere inside.
    static func hit(_ p: CGPoint, _ mark: Annotation) -> Bool {
        let reach = tolerance + mark.style.size / 2
        switch mark.shape {
        case .rectangle(let r):
            return distance(p, polyline: corners(r)) <= reach
        case .highlight(let r):
            // A thin strip needs a little room around it.
            return r.insetBy(dx: -2, dy: -2).contains(p)
        case .pixelate(let r), .cover(let r):
            return r.insetBy(dx: -1, dy: -1).contains(p)
        case .number(let c):
            return hypot(p.x - c.x, p.y - c.y) <= mark.style.size / 2 + 2
        case .ellipse(let r):
            let outline = (0...72).map { step -> CGPoint in
                let angle = CGFloat(step) / 72 * 2 * .pi
                return CGPoint(x: r.midX + r.width / 2 * cos(angle), y: r.midY + r.height / 2 * sin(angle))
            }
            return distance(p, polyline: outline) <= reach
        case .line(let a, let b):
            return distance(p, segment: a, b) <= reach
        case .arrow(let a, let b):
            let head = arrowHead(from: a, to: b, size: mark.style.size)
            let path = CGMutablePath()
            path.addLines(between: head)
            path.closeSubpath()
            return path.contains(p) || distance(p, segment: a, b) <= reach
        case .freehand(let points):
            return distance(p, polyline: points) <= reach
        case .text:
            return frame(mark).insetBy(dx: -2, dy: -2).contains(p)
        }
    }

    /// What is drawn over what, whatever the order of drawing: pixelated
    /// areas, then highlights, then everything else.
    static func layer(_ mark: Annotation) -> Int {
        switch mark.shape {
        case .pixelate: return 0
        case .highlight: return 1
        default: return 2
        }
    }

    static func topmost(at p: CGPoint, in marks: [Annotation]) -> Int? {
        for level in [2, 1, 0] {
            if let mark = marks.last(where: { layer($0) == level && hit(p, $0) }) { return mark.id }
        }
        return nil
    }

    /// Each numbered marker's number: its place among the markers.
    static func numbers(_ marks: [Annotation]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        for mark in marks where mark.tool == .number { result[mark.id] = result.count + 1 }
        return result
    }

    /// An area mark too thin to mean anything.
    static func isDegenerate(_ mark: Annotation) -> Bool {
        let rect = frame(mark)
        // A marker may be a thin strip under a word.
        if mark.tool == .highlight { return rect.width < smallestDrag || rect.height < thinnestHighlight }
        guard mark.tool == .pixelate || mark.tool == .cover else { return false }
        return min(rect.width, rect.height) < smallestDrag
    }

    // MARK: Handles

    /// Text is resized with the size control, so it has none.
    static func handles(_ mark: Annotation) -> [(MarkHandle, CGPoint)] {
        switch mark.shape {
        case .line(let a, let b), .arrow(let a, let b):
            return [(.start, a), (.end, b)]
        case .text, .number:
            return []
        case .freehand(let points) where points.count < 2:
            return []
        default:
            let rect = frame(mark)
            // On a thin strip the top and bottom middle handles would leave no
            // place to take hold of it.
            let thin = mark.tool == .highlight && rect.height < 12
            return Handle.all.filter { !thin || $0.dx != 0 }.map { (.box($0), $0.position(on: rect)) }
        }
    }

    static func handle(at p: CGPoint, of mark: Annotation) -> MarkHandle? {
        // Corners first, so they win on small marks.
        let ordered = handles(mark).sorted { a, _ in
            if case .box(let h) = a.0 { return h.isCorner }
            return true
        }
        return ordered.first { abs($0.1.x - p.x) <= tolerance && abs($0.1.y - p.y) <= tolerance }?.0
    }

    // MARK: Move and resize (always from the mark as it was at mouse-down)

    static func moved(_ mark: Annotation, by d: CGVector) -> Annotation {
        func shift(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + d.dx, y: p.y + d.dy) }
        var result = mark
        switch mark.shape {
        case .rectangle(let r): result.shape = .rectangle(r.offsetBy(dx: d.dx, dy: d.dy))
        case .ellipse(let r): result.shape = .ellipse(r.offsetBy(dx: d.dx, dy: d.dy))
        case .line(let a, let b): result.shape = .line(shift(a), shift(b))
        case .arrow(let a, let b): result.shape = .arrow(shift(a), shift(b))
        case .freehand(let points): result.shape = .freehand(points.map(shift))
        case .text(let origin, let string): result.shape = .text(origin: shift(origin), string: string)
        case .pixelate(let r): result.shape = .pixelate(r.offsetBy(dx: d.dx, dy: d.dy))
        case .cover(let r): result.shape = .cover(r.offsetBy(dx: d.dx, dy: d.dy))
        case .highlight(let r): result.shape = .highlight(r.offsetBy(dx: d.dx, dy: d.dy))
        case .number(let c): result.shape = .number(shift(c))
        }
        return result
    }

    static func resized(_ mark: Annotation, handle: MarkHandle, by d: CGVector,
                        constrain: Bool) -> Annotation {
        var result = mark
        switch (mark.shape, handle) {
        case (.line(let a, let b), .start), (.arrow(let a, let b), .start):
            var p = CGPoint(x: a.x + d.dx, y: a.y + d.dy)
            if constrain { p = snappedAngle(from: b, to: p) }
            if case .line = mark.shape { result.shape = .line(p, b) } else { result.shape = .arrow(p, b) }
        case (.line(let a, let b), .end), (.arrow(let a, let b), .end):
            var p = CGPoint(x: b.x + d.dx, y: b.y + d.dy)
            if constrain { p = snappedAngle(from: a, to: p) }
            if case .line = mark.shape { result.shape = .line(a, p) } else { result.shape = .arrow(a, p) }
        case (_, .box(let h)):
            // Edges follow the pointer; crossing the opposite edge flips.
            let old = frame(mark)
            let x0 = old.minX + (h.dx < 0 ? d.dx : 0), x1 = old.maxX + (h.dx > 0 ? d.dx : 0)
            let y0 = old.minY + (h.dy < 0 ? d.dy : 0), y1 = old.maxY + (h.dy > 0 ? d.dy : 0)
            let new = box(CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1))
            switch mark.shape {
            case .rectangle: result.shape = .rectangle(new)
            case .ellipse: result.shape = .ellipse(new)
            case .pixelate: result.shape = .pixelate(new)
            case .cover: result.shape = .cover(new)
            case .highlight: result.shape = .highlight(new)
            case .freehand(let points):
                // Scale the stroke into the new box, mirroring when flipped.
                func map(_ v: CGFloat, _ lo: CGFloat, _ span: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
                    span == 0 ? v - lo + a : a + (v - lo) / span * (b - a)
                }
                result.shape = .freehand(points.map {
                    CGPoint(x: map($0.x, old.minX, old.width, x0, x1),
                            y: map($0.y, old.minY, old.height, y0, y1))
                })
            default: break
            }
        default:
            break
        }
        return result
    }

    // MARK: Drawing constraints

    static func snappedAngle(from a: CGPoint, to p: CGPoint) -> CGPoint {
        let dx = p.x - a.x, dy = p.y - a.y
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        let length = dx * cos(angle) + dy * sin(angle)
        func clean(_ v: CGFloat) -> CGFloat { abs(v) < 0.0001 ? 0 : v }
        return CGPoint(x: a.x + clean(length * cos(angle)), y: a.y + clean(length * sin(angle)))
    }

    /// The end point of a shape being drawn: kept inside `bounds`, and with
    /// Shift a square/circle or a 45° line that still fits.
    static func drawingEnd(from a: CGPoint, to p: CGPoint, tool: MarkTool,
                           constrain: Bool, bounds: CGRect) -> CGPoint {
        let clamped = CGPoint(x: min(max(p.x, bounds.minX), bounds.maxX),
                              y: min(max(p.y, bounds.minY), bounds.maxY))
        guard constrain else { return clamped }
        switch tool {
        case .rectangle, .ellipse, .pixelate, .cover:
            let sx: CGFloat = clamped.x < a.x ? -1 : 1, sy: CGFloat = clamped.y < a.y ? -1 : 1
            let side = min(max(abs(clamped.x - a.x), abs(clamped.y - a.y)),
                           sx > 0 ? bounds.maxX - a.x : a.x - bounds.minX,
                           sy > 0 ? bounds.maxY - a.y : a.y - bounds.minY)
            return CGPoint(x: a.x + sx * side, y: a.y + sy * side)
        case .line, .arrow:
            let end = snappedAngle(from: a, to: clamped)
            var scale: CGFloat = 1
            if end.x > bounds.maxX { scale = min(scale, (bounds.maxX - a.x) / (end.x - a.x)) }
            if end.x < bounds.minX { scale = min(scale, (bounds.minX - a.x) / (end.x - a.x)) }
            if end.y > bounds.maxY { scale = min(scale, (bounds.maxY - a.y) / (end.y - a.y)) }
            if end.y < bounds.minY { scale = min(scale, (bounds.minY - a.y) / (end.y - a.y)) }
            return CGPoint(x: a.x + (end.x - a.x) * scale, y: a.y + (end.y - a.y) * scale)
        default:
            return clamped
        }
    }
}
