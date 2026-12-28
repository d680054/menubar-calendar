//
//  CaptureSession.swift
//  Owns every overlay. `finish` is the only way a session ends.
//

import AppKit

/// A cropped image, its pixels-per-point, and where it was taken from.
struct Screenshot {
    var image: CGImage
    var scale: CGFloat
    var region: LastRegion?
}

@MainActor
final class CaptureSession {
    enum Outcome {
        case cancelled
        case copy(Screenshot)
        case save(Screenshot)
        case failed(Error)
    }

    private enum Action { case copy, save }

    struct TextEdit {
        var id: Int?
        var origin: CGPoint
        var style: MarkStyle
        var string: String
    }

    var onFinish: ((Outcome) -> Void)?
    /// Where C puts the colour (replaced in tests).
    var pasteboard = NSPasteboard.general

    private(set) var state: SelectionState
    private(set) var drawing: DrawingState
    /// The text being typed; `id` is nil for a new one.
    private(set) var editing: TextEdit?
    /// Display the marks belong to.
    private var drawingDisplay = 0
    private var shift = false
    /// Window under the pointer while nothing is selected.
    private(set) var hover: (rect: CGRect, display: Int)?
    /// Last known pointer position and the display it is on.
    private(set) var pointer: (point: CGPoint, display: Int)?
    private(set) var copiedColor: String?

    let displays: [DisplayCapture]
    /// Each display's image with its pixelated versions, shared by screen and export.
    let frozen: [FrozenImage]
    private let windows: [WindowInfo]
    private let primaryHeight: CGFloat
    private let lastRegion: LastRegion?

    private var overlays: [OverlayWindow] = []
    private(set) var views: [SelectionView] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var finished = false

    init(displays: [DisplayCapture], windows: [WindowInfo], primaryHeight: CGFloat,
         lastRegion: LastRegion? = nil, drawing: DrawingState = DrawingState()) {
        self.drawing = drawing
        self.displays = displays
        frozen = displays.map {
            FrozenImage(image: $0.image, scale: SelectionGeometry.pixelScale(
                imageWidth: $0.image.width, screenWidth: $0.frame.width))
        }
        self.windows = windows
        self.primaryHeight = primaryHeight
        self.lastRegion = lastRegion
        state = SelectionState(displays: displays.map {
            DisplayGeometry(frame: $0.frame, pixel: 1 / SelectionGeometry.pixelScale(
                imageWidth: $0.image.width, screenWidth: $0.frame.width))
        })
        views = displays.indices.map { SelectionView(session: self, display: $0) }
    }

    func present() {
        overlays = zip(displays, views).map { OverlayWindow(frame: $0.frame, view: $1) }
        observeInterruptions()
        overlays.forEach { $0.orderFrontRegardless() }
        let mouse = NSEvent.mouseLocation
        let index = displays.firstIndex { $0.frame.contains(mouse) } ?? 0
        focus(display: index)
        pointerMoved(to: mouse, display: index)
    }

    /// Anything that could leave an overlay unreachable cancels the session.
    private func observeInterruptions() {
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] = [
            (.default, NSApplication.didChangeScreenParametersNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification),
            (workspace, NSWorkspace.didActivateApplicationNotification),
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.sessionDidResignActiveNotification)
        ]
        for (center, name) in events {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    if let app, Self.isOursOrInputMethod(app) { return }
                    self?.cancel()
                }
            }
            observers.append((center, token))
        }
    }

    private static func isOursOrInputMethod(_ app: NSRunningApplication) -> Bool {
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return true }
        return app.bundleURL?.path.contains("/Input Methods/") == true
            || app.bundleIdentifier?.lowercased().contains("inputmethod") == true
    }

    func focus(display: Int) {
        // Moving to another display must not take the keyboard from the text.
        guard editing == nil,
              overlays.indices.contains(display), !overlays[display].isKeyWindow else { return }
        overlays[display].makeKey()
        overlays[display].makeFirstResponder(views[display])
    }

    // MARK: Pointer (global AppKit points)

    func pointerMoved(to point: CGPoint, display: Int) {
        track(point, display)
        hover = state.rect == nil && state.mode == .idle
            ? windowRect(at: point, display: display).map { ($0, display) } : nil
        redraw()
    }

    func mouseDown(at point: CGPoint, display: Int, clicks: Int = 1, shift: Bool = false) {
        self.shift = shift
        // A click elsewhere only finishes the text.
        if editing != nil {
            finishEditing()
            track(point, display)
            redraw()
            return
        }
        focus(display: display)
        track(point, display)
        if !drawingMouseDown(at: point, display: display, clicks: clicks) {
            state.press(at: point, display: display)
        }
        redraw()
    }

    /// Returns false when the click belongs to the selection itself.
    private func drawingMouseDown(at point: CGPoint, display: Int, clicks: Int) -> Bool {
        guard let rect = state.rect else { return false }
        guard display == state.display else { return drawing.hasMarks }
        let p = local(point)

        if let mark = drawing.selected, let handle = AnnotationGeometry.handle(at: p, of: mark) {
            drawing.beginResize(handle, at: p)
            return true
        }
        let selectionHit = SelectionMath.hit(point, rect: rect)
        if case .handle = selectionHit {
            drawing.select(nil)
            return false
        }
        let inside = rect.insetBy(dx: -0.5, dy: -0.5).contains(point)
        // The first click of a double-click on text may have left a pencil dot.
        if clicks == 2, inside, drawing.marks.contains(where: { $0.tool == .text && AnnotationGeometry.hit(p, $0) }) {
            drawing.dropDot(at: p)
        }
        if inside, let id = AnnotationGeometry.topmost(at: p, in: drawing.marks),
           let mark = drawing.marks.first(where: { $0.id == id }) {
            if mark.tool == .text, clicks == 2 || drawing.tool == .text {
                beginEditing(mark)
                return true
            }
            if drawing.tool == .select {
                drawing.beginMove(id, at: p)
                return true
            }
        }
        if drawing.tool != .select {
            guard inside else { return drawing.hasMarks }
            if drawing.tool == .text { beginEditing(at: p) }
            else { drawing.beginDraw(at: p) }
            return true
        }
        drawing.select(nil)
        // Marks protect the selection: dragging outside starts nothing.
        return selectionHit == .outside && drawing.hasMarks
    }

    func mouseDragged(to point: CGPoint, shift: Bool = false) {
        self.shift = shift
        guard let display = pointer?.display, editing == nil else { return }
        track(point, display)
        if drawing.gesture != nil {
            drawing.drag(to: local(point), constrain: shift, bounds: selectionLocal)
        } else {
            state.drag(to: point)
            if state.isDragging { hover = nil }
        }
        redraw()
    }

    func mouseUp(at point: CGPoint, shift: Bool = false) {
        self.shift = shift
        guard let display = pointer?.display, editing == nil else { return }
        track(point, display)
        if drawing.gesture != nil {
            drawing.endGesture(at: local(point), constrain: shift, bounds: selectionLocal)
        } else {
            state.release(at: point, window: windowRect(at: point, display: display))
            if state.rect != nil { hover = nil }
            adoptDisplay()
        }
        redraw()
    }

    /// Pressing or releasing Shift re-constrains a drag in progress.
    func shiftChanged(_ down: Bool) {
        guard down != shift else { return }
        shift = down
        guard drawing.gesture != nil, let pointer else { return }
        drawing.drag(to: local(pointer.point), constrain: down, bounds: selectionLocal)
        redraw()
    }

    /// Marks cannot follow a selection to another display.
    private func adoptDisplay() {
        guard state.rect != nil, state.display != drawingDisplay, !drawing.hasMarks else { return }
        let tool = drawing.tool
        drawing.reset()
        if tool != .select { drawing.choose(tool) }
        drawingDisplay = state.display
    }

    /// Display-local point (of the selection's display).
    private func local(_ point: CGPoint) -> CGPoint {
        let origin = displays[state.display].frame.origin
        return CGPoint(x: point.x - origin.x, y: point.y - origin.y)
    }

    var selectionLocal: CGRect {
        guard let rect = state.rect else { return .zero }
        return SelectionGeometry.viewLocal(rect, screenFrame: displays[state.display].frame)
    }

    private func track(_ point: CGPoint, _ display: Int) {
        if pointer?.point != point { copiedColor = nil }
        pointer = (point, display)
    }

    /// Right-click and Esc step back once: text, drag, mark, tool. After
    /// that Esc leaves; right-click drops the selection unless there are marks.
    func secondaryClick(at point: CGPoint, display: Int) {
        if stepBack() { return }
        if drawing.hasMarks { return }
        if state.hasSomethingToClear {
            state.clear()
            pointerMoved(to: point, display: display)
        } else {
            cancel()
        }
    }

    func escape() {
        if !stepBack() { cancel() }
    }

    private func stepBack() -> Bool {
        if editing != nil { finishEditing() }
        else if drawing.gesture != nil { drawing.abortGesture() }
        else if drawing.selectedID != nil { drawing.select(nil) }
        else if drawing.tool != .select { drawing.choose(.select) }
        else { return false }
        redraw()
        return true
    }

    // MARK: Keys

    func nudge(dx: CGFloat, dy: CGFloat, repeating: Bool = false) {
        if drawing.selectedID != nil { drawing.nudge(CGVector(dx: dx, dy: dy), repeating: repeating) }
        else { state.nudge(CGVector(dx: dx, dy: dy)) }
        redraw()
    }

    func selectFullDisplay() {
        guard let pointer, !state.isDragging, !drawing.hasMarks else { return }
        state.select(displays[pointer.display].frame, display: pointer.display)
        hover = nil
        adoptDisplay()
        redraw()
    }

    /// Does nothing if that display is no longer connected.
    func selectLastRegion() {
        guard !state.isDragging, !drawing.hasMarks, let lastRegion,
              let index = displays.firstIndex(where: { $0.uuid == lastRegion.displayUUID }) else { return }
        state.select(lastRegion.rect(in: displays[index].frame), display: index)
        hover = nil
        adoptDisplay()
        redraw()
    }

    func toggleRatioLock() {
        state.toggleRatioLock()
        redraw()
    }

    // MARK: Drawing commands

    func choose(_ tool: MarkTool) {
        guard state.rect != nil, !state.isDragging else { return }
        finishEditing()
        adoptDisplay()
        drawing.choose(tool)
        redraw()
    }

    func setColor(_ color: MarkColor) {
        if editing != nil { editing?.style.color = color; drawing.color = color }
        else { drawing.setColor(color) }
        redraw()
    }

    func setSize(_ size: CGFloat, finished: Bool) {
        if editing != nil { editing?.style.size = size; drawing.sizes[.text] = size }
        else { drawing.setSize(size, finished: finished) }
        redraw()
    }

    func deleteSelected() {
        drawing.deleteSelected()
        redraw()
    }

    func undo() {
        guard editing == nil else { return }
        drawing.undo()
        redraw()
    }

    func redo() {
        guard editing == nil else { return }
        drawing.redo()
        redraw()
    }

    /// The popover's subject: the text being typed, else the mark or tool.
    var styleTarget: (tool: MarkTool, style: MarkStyle)? {
        if let editing { return (.text, editing.style) }
        return drawing.styleTarget
    }

    // MARK: Text

    private func beginEditing(at p: CGPoint) {
        let style = drawing.style(for: .text)
        let line = AnnotationRenderer.textSize("", fontSize: style.size).height
        drawing.select(nil)
        editing = TextEdit(id: nil, origin: CGPoint(x: p.x.rounded(), y: (p.y + line / 2).rounded()),
                           style: style, string: "")
    }

    private func beginEditing(_ mark: Annotation) {
        guard case .text(let origin, let string) = mark.shape else { return }
        drawing.select(mark.id)
        editing = TextEdit(id: mark.id, origin: origin, style: mark.style, string: string)
    }

    /// Commits whatever is typed. Safe to call when nothing is being edited.
    func finishEditing() {
        guard let edit = editing else { return }
        let string = views[state.display].editorString ?? edit.string
        editing = nil
        drawing.commitText(id: edit.id, origin: edit.origin, string: string, style: edit.style)
        redraw()
    }

    /// Copies the colour the magnifier shows. Ignored while it is hidden.
    func copyColor() {
        guard let target = magnifierTarget,
              let hex = PixelColor.hex(of: displays[target.display].image, x: target.x, y: target.y)
        else { return }
        pasteboard.clearContents()
        pasteboard.setString(hex, forType: .string)
        copiedColor = hex
        redraw()
    }

    // MARK: Magnifier

    /// The pixel to magnify, only while choosing, drawing or resizing.
    var magnifierTarget: (display: Int, x: Int, y: Int, anchor: CGPoint)? {
        guard let pointer else { return nil }
        var index = pointer.display
        var point = pointer.point
        var insideRight = false
        var insideTop = true

        switch state.mode {
        case .idle:
            guard state.rect == nil else { return nil }
        case .pressed:
            guard state.rect == nil else { return nil }
        case .adjusted, .moving:
            return nil
        case .draggingNew(let start):
            guard let rect = state.rect else { return nil }
            index = state.display
            insideRight = point.x > start.x
            insideTop = point.y > start.y
            point = CGPoint(x: insideRight ? rect.maxX : rect.minX, y: insideTop ? rect.maxY : rect.minY)
        case .resizing:
            guard let rect = state.rect, let handle = state.activeHandle else { return nil }
            index = state.display
            let free = state.displays[index].clamp(point)
            insideRight = handle.dx > 0
            insideTop = handle.dy != 0 ? handle.dy > 0 : true
            point = CGPoint(x: handle.dx > 0 ? rect.maxX : handle.dx < 0 ? rect.minX : free.x,
                            y: handle.dy > 0 ? rect.maxY : handle.dy < 0 ? rect.minY : free.y)
        }

        let image = displays[index].image
        guard let pixel = SelectionGeometry.pixel(
            at: point, insideRight: insideRight, insideTop: insideTop, screen: state.displays[index],
            imageWidth: image.width, imageHeight: image.height) else { return nil }
        return (index, pixel.x, pixel.y, point)
    }

    private func windowRect(at point: CGPoint, display: Int) -> CGRect? {
        let cgPoint = SelectionGeometry.flipped(point, primaryHeight: primaryHeight)
        let cgDisplay = SelectionGeometry.flipped(displays[display].frame, primaryHeight: primaryHeight)
        guard let found = WindowPicking.window(at: cgPoint, in: windows, display: cgDisplay) else {
            return nil
        }
        return SelectionGeometry.flipped(found, primaryHeight: primaryHeight)
    }

    private func redraw() {
        // Clearing the selection drops the tool; its display is gone with it.
        if state.rect == nil, !drawing.hasMarks, drawing.tool != .select { drawing.choose(.select) }
        views.forEach { $0.refresh() }
    }

    // MARK: Ending

    func cancel() { finish(.cancelled) }
    func copy() { complete(.copy) }
    func save() { complete(.save) }

    private func complete(_ action: Action) {
        finishEditing()
        guard let rect = state.rect, !state.isDragging, drawing.gesture == nil else { return }
        let display = displays[state.display]
        guard let crop = SelectionGeometry.pixelCrop(
                rect, screenFrame: display.frame,
                imageWidth: display.image.width, imageHeight: display.image.height),
              var image = display.image.cropping(to: crop) else {
            finish(.failed(CaptureError.cropFailed))
            return
        }
        let scale = SelectionGeometry.pixelScale(imageWidth: display.image.width,
                                                 screenWidth: display.frame.width)
        // Without marks the captured pixels are passed on untouched.
        if drawing.hasMarks {
            guard let marked = AnnotationRenderer.export(
                    cropped: image, crop: crop, imageHeight: display.image.height,
                    scale: scale, marks: drawing.marks, frozen: frozen[state.display]) else {
                finish(.failed(CaptureError.cropFailed))
                return
            }
            image = marked
        }
        let shot = Screenshot(
            image: image,
            scale: scale,
            region: display.uuid.map {
                LastRegion(displayUUID: $0, selection: rect, screenFrame: display.frame)
            })
        finish(action == .copy ? .copy(shot) : .save(shot))
    }

    private func finish(_ outcome: Outcome) {
        guard !finished else { return }
        finished = true
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        ScreenshotSettings.shared.markColor = drawing.color
        ScreenshotSettings.shared.markSizes = drawing.sizes
        editing = nil
        views.forEach { $0.discardEditor() }
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
        NSCursor.arrow.set()
        onFinish?(outcome)
    }
}
