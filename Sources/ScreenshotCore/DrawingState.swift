//
//  DrawingState.swift
//  The active tool, the selected mark and the gesture in progress. Points are
//  display-local.
//

import CoreGraphics

struct DrawingState {
    enum Gesture: Equatable {
        case drawing(Annotation, start: CGPoint)
        case moving(Annotation, start: CGPoint)
        case resizing(Annotation, MarkHandle, start: CGPoint)
    }

    /// Pencil points closer than this to the previous one are dropped.
    static let pencilSpacing: CGFloat = 1.5

    private(set) var document = AnnotationDocument()
    private(set) var tool: MarkTool = .select
    private(set) var selectedID: Int?
    private(set) var gesture: Gesture?
    var color: MarkColor
    /// The solid cover keeps its own colour.
    var coverColor: MarkColor
    /// And so does the highlight marker.
    var markerColor: MarkColor
    var sizes: [MarkTool: CGFloat]
    private var nextID = 1

    init(color: MarkColor = .red, coverColor: MarkColor = .black, markerColor: MarkColor = .markerYellow,
         sizes: [MarkTool: CGFloat] = [:]) {
        self.color = color
        self.coverColor = coverColor
        self.markerColor = markerColor
        self.sizes = sizes
    }

    var marks: [Annotation] { document.marks }
    var hasMarks: Bool { !marks.isEmpty }

    var selected: Annotation? { marks.first { $0.id == selectedID } }

    /// Committed marks plus the one being drawn.
    var visibleMarks: [Annotation] {
        if case .drawing(let mark, _) = gesture { return marks + [mark] }
        return marks
    }

    func style(for tool: MarkTool) -> MarkStyle {
        let size = sizes[tool] ?? tool.defaultSize
        return MarkStyle(color: tool == .cover ? coverColor : tool == .highlight ? markerColor : color,
                         size: min(max(size, tool.sizeRange.lowerBound), tool.sizeRange.upperBound))
    }

    /// What the style popover shows: the selected mark, else the active tool.
    var styleTarget: (tool: MarkTool, style: MarkStyle)? {
        if let selected { return (selected.tool, selected.style) }
        return tool == .select ? nil : (tool, style(for: tool))
    }

    // MARK: Tools and selection

    /// Choosing the active tool again returns to the selection tool.
    mutating func choose(_ new: MarkTool) {
        abortGesture()
        document.endChange()
        tool = tool == new ? .select : new
        selectedID = nil
    }

    mutating func select(_ id: Int?) {
        document.endChange()
        selectedID = id
    }

    mutating func reset() {
        document = AnnotationDocument()
        tool = .select
        selectedID = nil
        gesture = nil
    }

    private mutating func newID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    // MARK: Gestures

    mutating func beginDraw(at p: CGPoint) {
        document.endChange()
        selectedID = nil
        let shape: MarkShape
        switch tool {
        case .rectangle: shape = .rectangle(CGRect(origin: p, size: .zero))
        case .ellipse: shape = .ellipse(CGRect(origin: p, size: .zero))
        case .line: shape = .line(p, p)
        case .arrow: shape = .arrow(p, p)
        case .pencil: shape = .freehand([p])
        case .pixelate: shape = .pixelate(CGRect(origin: p, size: .zero))
        case .cover: shape = .cover(CGRect(origin: p, size: .zero))
        case .highlight: shape = .highlight(CGRect(origin: p, size: .zero))
        case .number: shape = .number(p)
        case .select, .text: return
        }
        gesture = .drawing(Annotation(id: newID(), shape: shape, style: style(for: tool)), start: p)
    }

    mutating func beginMove(_ id: Int, at p: CGPoint) {
        select(id)
        guard let mark = selected else { return }
        document.beginChange()
        gesture = .moving(mark, start: p)
    }

    mutating func beginResize(_ handle: MarkHandle, at p: CGPoint) {
        guard let mark = selected else { return }
        document.endChange()
        document.beginChange()
        gesture = .resizing(mark, handle, start: p)
    }

    /// `bounds` is the selection; drawing is kept inside it.
    mutating func drag(to p: CGPoint, constrain: Bool, bounds: CGRect) {
        switch gesture {
        case .drawing(var mark, let start):
            var end = AnnotationGeometry.drawingEnd(from: start, to: p, tool: mark.tool,
                                                    constrain: constrain, bounds: bounds)
            // Shift keeps the height of the highlight before, for even lines.
            if constrain, mark.tool == .highlight,
               let last = marks.last(where: { $0.tool == .highlight }) {
                let height = AnnotationGeometry.frame(last).height
                end.y = min(max(start.y + (p.y < start.y ? -height : height), bounds.minY), bounds.maxY)
            }
            switch mark.shape {
            case .rectangle: mark.shape = .rectangle(AnnotationGeometry.box(start, end))
            case .ellipse: mark.shape = .ellipse(AnnotationGeometry.box(start, end))
            case .line: mark.shape = .line(start, end)
            case .arrow: mark.shape = .arrow(start, end)
            case .freehand(var points):
                if let last = points.last,
                   hypot(end.x - last.x, end.y - last.y) >= Self.pencilSpacing {
                    points.append(end)
                }
                mark.shape = .freehand(points)
            case .pixelate: mark.shape = .pixelate(AnnotationGeometry.box(start, end))
            case .cover: mark.shape = .cover(AnnotationGeometry.box(start, end))
            case .highlight: mark.shape = .highlight(AnnotationGeometry.box(start, end))
            // Dragging before release positions the marker.
            case .number: mark.shape = .number(end)
            case .text: break
            }
            gesture = .drawing(mark, start: start)
        case .moving(let original, let start):
            replace(AnnotationGeometry.moved(original, by: CGVector(dx: p.x - start.x, dy: p.y - start.y)))
        case .resizing(let original, let handle, let start):
            replace(AnnotationGeometry.resized(
                original, handle: handle, by: CGVector(dx: p.x - start.x, dy: p.y - start.y),
                constrain: constrain))
        case nil:
            break
        }
    }

    mutating func endGesture(at p: CGPoint, constrain: Bool, bounds: CGRect) {
        guard gesture != nil else { return }
        drag(to: p, constrain: constrain, bounds: bounds)
        if case .drawing(var mark, let start) = gesture {
            // The pencil keeps its exact last point, however close.
            if case .freehand(var points) = mark.shape {
                let end = AnnotationGeometry.drawingEnd(from: start, to: p, tool: .pencil,
                                                        constrain: false, bounds: bounds)
                if points.count > 1, points.last != end { points.append(end) }
                mark.shape = .freehand(points)
            }
            gesture = nil
            let frame = AnnotationGeometry.frame(mark)
            let visible = mark.tool == .pencil || mark.tool == .number
                || max(frame.width, frame.height) >= AnnotationGeometry.smallestDrag
            guard visible, !AnnotationGeometry.isDegenerate(mark) else { return }
            document.apply { $0.append(mark) }
            selectedID = mark.id
        } else {
            gesture = nil
            // A resize that flattens an area mark would leave it unreachable.
            if let selected, AnnotationGeometry.isDegenerate(selected) { document.cancelChange() }
            else { document.endChange() }
        }
    }

    mutating func abortGesture() {
        guard gesture != nil else { return }
        if case .drawing = gesture {} else { document.cancelChange() }
        gesture = nil
    }

    private mutating func replace(_ mark: Annotation) {
        document.edit { marks in
            if let i = marks.firstIndex(where: { $0.id == mark.id }) { marks[i] = mark }
        }
    }

    // MARK: Commands

    mutating func setColor(_ new: MarkColor) {
        switch selected?.tool ?? tool {
        case .cover: coverColor = new
        case .highlight: markerColor = new
        default: color = new
        }
        guard var mark = selected else { return }
        mark.style.color = new
        document.apply { marks in
            if let i = marks.firstIndex(where: { $0.id == mark.id }) { marks[i] = mark }
        }
    }

    /// `finished` is false while the slider is still being dragged.
    mutating func setSize(_ new: CGFloat, finished: Bool) {
        guard let target = styleTarget else { return }
        sizes[target.tool] = new
        guard var mark = selected else { return }
        mark.style.size = new
        document.beginChange()
        replace(mark)
        if finished { document.endChange() }
    }

    mutating func nudge(_ d: CGVector, repeating: Bool) {
        guard gesture == nil, let mark = selected else { return }
        let moved = AnnotationGeometry.moved(mark, by: d)
        let change: (inout [Annotation]) -> Void = { marks in
            if let i = marks.firstIndex(where: { $0.id == moved.id }) { marks[i] = moved }
        }
        if repeating { document.amend(change) } else { document.apply(change) }
    }

    mutating func deleteSelected() {
        guard gesture == nil, let id = selectedID else { return }
        document.apply { $0.removeAll { $0.id == id } }
        selectedID = nil
    }

    /// Adds, changes or (when blank) removes a text mark as one step.
    mutating func commitText(id: Int?, origin: CGPoint, string: String, style: MarkStyle) {
        let blank = string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let id {
            document.apply { marks in
                guard let i = marks.firstIndex(where: { $0.id == id }) else { return }
                if blank { marks.remove(at: i) }
                else {
                    marks[i].shape = .text(origin: origin, string: string)
                    marks[i].style = style
                }
            }
            selectedID = blank ? nil : id
        } else if !blank {
            let mark = Annotation(id: newID(), shape: .text(origin: origin, string: string), style: style)
            document.apply { $0.append(mark) }
            selectedID = mark.id
        }
    }

    /// Removes the dot the first click of a double-click left behind.
    mutating func dropDot(at p: CGPoint) {
        guard let last = marks.last, case .freehand(let points) = last.shape, points.count == 1,
              hypot(points[0].x - p.x, points[0].y - p.y) < 4 else { return }
        document.undo()
        selectedID = nil
    }

    mutating func undo() {
        guard gesture == nil else { return }
        document.undo()
        if selected == nil { selectedID = nil }
    }

    mutating func redo() {
        guard gesture == nil else { return }
        document.redo()
        if selected == nil { selectedID = nil }
    }
}
