//
//  SelectionState.swift
//  What the user is doing with the selection, as a value type. Rects and points
//  are global AppKit points (bottom-left origin).
//

import CoreGraphics

struct DisplayGeometry: Equatable {
    var frame: CGRect
    /// Points covered by one image pixel.
    var pixel: CGFloat

    func snapX(_ x: CGFloat) -> CGFloat { frame.minX + ((x - frame.minX) / pixel).rounded() * pixel }
    func snapY(_ y: CGFloat) -> CGFloat { frame.minY + ((y - frame.minY) / pixel).rounded() * pixel }

    func clamp(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, frame.minX), frame.maxX), y: min(max(p.y, frame.minY), frame.maxY))
    }

    func snap(_ rect: CGRect) -> CGRect {
        let x0 = snapX(rect.minX), y0 = snapY(rect.minY)
        return CGRect(x: x0, y: y0, width: snapX(rect.maxX) - x0, height: snapY(rect.maxY) - y0)
    }
}

/// `dx`/`dy`: which edge the handle moves (-1 min edge, 1 max edge, 0 neither).
struct Handle: Equatable {
    var dx: Int
    var dy: Int

    var isCorner: Bool { dx != 0 && dy != 0 }

    static let topLeft = Handle(dx: -1, dy: 1), top = Handle(dx: 0, dy: 1)
    static let topRight = Handle(dx: 1, dy: 1), right = Handle(dx: 1, dy: 0)
    static let bottomRight = Handle(dx: 1, dy: -1), bottom = Handle(dx: 0, dy: -1)
    static let bottomLeft = Handle(dx: -1, dy: -1), left = Handle(dx: -1, dy: 0)
    static let all = [topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left]

    func position(on rect: CGRect) -> CGPoint {
        CGPoint(x: dx < 0 ? rect.minX : dx > 0 ? rect.maxX : rect.midX,
                y: dy < 0 ? rect.minY : dy > 0 ? rect.maxY : rect.midY)
    }
}

enum HitTarget: Equatable {
    case handle(Handle), inside, outside
}

enum SelectionMath {
    /// How far from an edge a handle can be grabbed.
    static let reach: CGFloat = 6
    /// Small selections are grabbed as if at least this big, so they can move.
    static let minimumGrab: CGFloat = 12

    /// Corners win over edges, edges over the interior.
    static func hit(_ p: CGPoint, rect: CGRect) -> HitTarget {
        let grab = rect.insetBy(dx: min(0, (rect.width - minimumGrab) / 2),
                                dy: min(0, (rect.height - minimumGrab) / 2))
        // Never reach more than a quarter inward: the middle half stays movable.
        let inX = min(reach, grab.width / 4), inY = min(reach, grab.height / 4)
        guard p.x >= grab.minX - reach, p.x <= grab.maxX + reach,
              p.y >= grab.minY - reach, p.y <= grab.maxY + reach else { return .outside }
        let dx = p.x <= grab.minX + inX ? -1 : p.x >= grab.maxX - inX ? 1 : 0
        let dy = p.y <= grab.minY + inY ? -1 : p.y >= grab.maxY - inY ? 1 : 0
        if dx != 0 || dy != 0 { return .handle(Handle(dx: dx, dy: dy)) }
        return .inside
    }

    /// Moves without changing size, staying on the display.
    static func move(_ rect: CGRect, by delta: CGVector, on display: DisplayGeometry) -> CGRect {
        let f = display.frame
        let x = min(max(rect.minX + delta.dx, f.minX), f.maxX - rect.width)
        let y = min(max(rect.minY + delta.dy, f.minY), f.maxY - rect.height)
        return CGRect(x: display.snapX(x), y: display.snapY(y), width: rect.width, height: rect.height)
    }

    /// New rect from the rect and pointer movement since mouse-down (never from
    /// per-event deltas). Also returns the handle now being held, which differs
    /// from `handle` once the selection has flipped. `ratio` is width / height.
    static func resize(_ start: CGRect, handle: Handle, by delta: CGVector,
                       ratio: CGFloat?, on display: DisplayGeometry) -> (CGRect, Handle) {
        let f = display.frame, px = display.pixel

        // One axis of a free resize: anchor edge fixed, the other follows.
        func axis(_ low: CGFloat, _ high: CGFloat, _ side: Int, _ move: CGFloat,
                  _ minBound: CGFloat, _ maxBound: CGFloat,
                  _ snap: (CGFloat) -> CGFloat) -> (CGFloat, CGFloat, Int) {
            guard side != 0 else { return (low, high, 0) }
            let anchor = side > 0 ? low : high
            var edge = snap(min(max((side > 0 ? high : low) + move, minBound), maxBound))
            var direction = edge > anchor ? 1 : edge < anchor ? -1 : side
            if abs(edge - anchor) < px {
                if direction > 0, anchor + px > maxBound { direction = -1 }
                if direction < 0, anchor - px < minBound { direction = 1 }
                edge = anchor + CGFloat(direction) * px
            }
            return (min(anchor, edge), max(anchor, edge), direction)
        }

        guard let ratio, ratio > 0 else {
            let x = axis(start.minX, start.maxX, handle.dx, delta.dx, f.minX, f.maxX, display.snapX)
            let y = axis(start.minY, start.maxY, handle.dy, delta.dy, f.minY, f.maxY, display.snapY)
            return (CGRect(x: x.0, y: y.0, width: x.1 - x.0, height: y.1 - y.0),
                    Handle(dx: x.2, dy: y.2))
        }

        // Locked ratio. A corner anchors the opposite corner; an edge anchors
        // the middle of the opposite edge.
        let anchor = Handle(dx: -handle.dx, dy: -handle.dy).position(on: start)
        let from = handle.position(on: start)
        let offsetX = from.x + delta.dx - anchor.x
        let offsetY = from.y + delta.dy - anchor.y
        let sx = handle.dx == 0 ? 0 : offsetX > 0 ? 1 : offsetX < 0 ? -1 : handle.dx
        let sy = handle.dy == 0 ? 0 : offsetY > 0 ? 1 : offsetY < 0 ? -1 : handle.dy

        // Room in the growing direction; a centred axis grows both ways.
        func room(_ s: Int, _ a: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            s > 0 ? high - a : s < 0 ? a - low : 2 * min(a - low, high - a)
        }
        let roomW = room(sx, anchor.x, f.minX, f.maxX)
        let roomH = room(sy, anchor.y, f.minY, f.maxY)

        var width: CGFloat
        if handle.isCorner { width = max(abs(offsetX), abs(offsetY) * ratio) }
        else if handle.dx != 0 { width = abs(offsetX) }
        else { width = abs(offsetY) * ratio }
        width = max(width, px, px * ratio)
        // Shrink both together at a display edge so the ratio still holds.
        width = min(width, roomW, roomH * ratio)

        func whole(_ v: CGFloat, _ limit: CGFloat) -> CGFloat {
            var n = (v / px).rounded()
            if n * px > limit + 0.001 { n -= 1 }
            return max(1, n) * px
        }
        let w = whole(width, roomW)
        let h = whole(width / ratio, roomH)

        func origin(_ s: Int, _ a: CGFloat, _ length: CGFloat) -> CGFloat {
            s > 0 ? a : s < 0 ? a - length : a - length / 2
        }
        let rect = CGRect(x: display.snapX(origin(sx, anchor.x, w)),
                          y: display.snapY(origin(sy, anchor.y, h)), width: w, height: h)
        return (rect, Handle(dx: sx, dy: sy))
    }
}

struct SelectionState {
    enum Mode: Equatable {
        case idle
        /// Mouse down, not yet moved far enough to be a drag.
        case pressed(start: CGPoint, display: Int)
        case draggingNew(start: CGPoint)
        case adjusted
        case moving(origin: CGRect, start: CGPoint)
        case resizing(handle: Handle, origin: CGRect, start: CGPoint)
    }

    /// Movement below this is a click.
    static let dragThreshold: CGFloat = 3

    let displays: [DisplayGeometry]
    private(set) var mode: Mode = .idle
    private(set) var rect: CGRect?
    private(set) var display = 0
    /// Width / height while the ratio is locked.
    private(set) var ratio: CGFloat?
    /// Handle under the pointer during a resize (changes when flipped).
    private(set) var activeHandle: Handle?
    /// Set while the screen is only dimmed: where the pointer was when the
    /// overlays appeared. Nothing under it is picked out until it moves.
    private(set) var waitingFrom: CGPoint?

    var isWaitingForMovement: Bool { waitingFrom != nil }

    init(displays: [DisplayGeometry]) { self.displays = displays }

    var isDrawingNew: Bool { if case .draggingNew = mode { return true }; return false }
    var isResizing: Bool { if case .resizing = mode { return true }; return false }
    var isMoving: Bool { if case .moving = mode { return true }; return false }
    var isDragging: Bool { isDrawingNew || isResizing || isMoving }

    /// Whether a click or drag is in progress or a selection exists.
    var hasSomethingToClear: Bool { rect != nil || mode != .idle }

    mutating func waitForMovement(from p: CGPoint) { waitingFrom = p }

    /// `p` is where the pointer really is: a window appearing under a still
    /// pointer sends events too. False while it has not moved.
    mutating func pointerIs(at p: CGPoint) -> Bool {
        if p == waitingFrom { return false }
        waitingFrom = nil
        return true
    }

    /// A button press ends the wait wherever the pointer is.
    mutating func stopWaiting() { waitingFrom = nil }

    mutating func press(at p: CGPoint, display index: Int) {
        waitingFrom = nil
        if let rect, index == display {
            switch SelectionMath.hit(p, rect: rect) {
            case .handle(let handle):
                mode = .resizing(handle: handle, origin: rect, start: p)
                activeHandle = handle
                return
            case .inside:
                mode = .moving(origin: rect, start: p)
                return
            case .outside:
                break
            }
        }
        mode = .pressed(start: p, display: index)
    }

    mutating func drag(to p: CGPoint) {
        switch mode {
        case .pressed(let start, let index):
            guard hypot(p.x - start.x, p.y - start.y) >= Self.dragThreshold else { return }
            display = index
            ratio = nil
            mode = .draggingNew(start: start)
            drag(to: p)
        case .draggingNew(let start):
            let screen = displays[display]
            let a = screen.clamp(start), b = screen.clamp(p)
            rect = screen.snap(CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                      width: abs(a.x - b.x), height: abs(a.y - b.y)))
        case .moving(let origin, let start):
            rect = SelectionMath.move(origin, by: CGVector(dx: p.x - start.x, dy: p.y - start.y),
                                      on: displays[display])
        case .resizing(let handle, let origin, let start):
            let (new, held) = SelectionMath.resize(
                origin, handle: handle, by: CGVector(dx: p.x - start.x, dy: p.y - start.y),
                ratio: ratio, on: displays[display])
            rect = new
            activeHandle = held
        case .idle, .adjusted:
            break
        }
    }

    /// `window` is the window rect under the pointer, used for a plain click.
    mutating func release(at p: CGPoint, window: CGRect?) {
        if case .pressed(_, let index) = mode {
            if let window { select(window, display: index) }
            else { mode = rect == nil ? .idle : .adjusted }
            return
        }
        if isDragging { drag(to: p) }
        if let rect, rect.width < displays[display].pixel / 2 || rect.height < displays[display].pixel / 2 {
            self.rect = nil
        }
        mode = rect == nil ? .idle : .adjusted
        activeHandle = nil
    }

    /// A whole new selection (window, full display, last region).
    mutating func select(_ new: CGRect, display index: Int) {
        let screen = displays[index]
        let clipped = screen.snap(new).intersection(screen.frame)
        guard !clipped.isEmpty else { return }
        waitingFrom = nil
        rect = clipped
        display = index
        ratio = nil
        activeHandle = nil
        mode = .adjusted
    }

    mutating func nudge(_ delta: CGVector) {
        guard mode == .adjusted, let rect else { return }
        self.rect = SelectionMath.move(rect, by: delta, on: displays[display])
    }

    mutating func toggleRatioLock() {
        if ratio != nil { ratio = nil }
        else if let rect, rect.height > 0 { ratio = rect.width / rect.height }
    }

    mutating func clear() {
        rect = nil
        ratio = nil
        activeHandle = nil
        mode = .idle
    }
}
