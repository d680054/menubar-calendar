//
//  CaptureSession.swift
//  Owns every overlay. `finish` is the only way a session ends.
//

import AppKit

/// A cropped image, its pixels-per-point, and where it was taken from.
struct Screenshot {
    var image: CGImage
    var scale: CGFloat
    /// Where the captured area is, in global AppKit points.
    var rect: CGRect
    var region: LastRegion?
    /// For text recognition: the image with pixelation and no other marks.
    var textSource: CGImage?
}

@MainActor
final class CaptureSession {
    enum Outcome {
        case cancelled
        case copy(Screenshot)
        case save(Screenshot)
        /// The content at its captured size, without margin or shadow.
        case pin(Screenshot)
        case recognize(Screenshot)
        /// Like `recognize`, with the text then translated.
        case translate(Screenshot)
        case preview(Screenshot)
        /// A sharing service was chosen and goes on by itself.
        case share(Screenshot)
        case shareFailed(Screenshot, Error)
        /// The overlay is gone; scroll capture this part of the screen.
        case scroll(ScrollArea)
        case failed(Error)
    }

    private enum Action { case copy, save, pin, recognize, translate, preview, share }

    struct TextEdit {
        var id: Int?
        var origin: CGPoint
        var style: MarkStyle
        var string: String
    }

    /// The chosen windows of a selection that was picked, not dragged.
    struct WindowSelection {
        var windows: [WindowInfo]
        var display: Int
        var rect: CGRect
        var shadow: Bool
        /// Their image, replacing the frozen pixels. Nil while being captured
        /// and when a single window's capture failed.
        var base: FrozenImage?
        /// The base is a real window capture, not frozen pixels.
        var captured = false
        var pending = false
    }

    var onFinish: ((Outcome) -> Void)?
    /// Writes the picture to be shared and prepares its menu.
    var makeShare: ((Screenshot) throws -> ShareSheet)?
    /// A tap on the trackpad (edges and newly highlighted windows).
    var onHaptic: (() -> Void)?
    /// Captures windows alone; the callback gets nil on failure.
    var captureWindows: (([WindowInfo], CGFloat, @escaping ([CGImage]?) -> Void) -> Void)?
    /// A slower capture is given up and the frozen pixels are kept.
    var captureTimeout: TimeInterval = 1
    var options = FinishOptions()
    /// Where C puts the colour (replaced in tests).
    var pasteboard = NSPasteboard.general
    /// Where the pointer really is (replaced in tests).
    var pointerLocation: () -> CGPoint = { NSEvent.mouseLocation }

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
    /// Why something could not be done, shown on the overlay for a moment.
    private(set) var notice: String?
    private var noticeGeneration = 0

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
    /// Set while the share menu is open, and until the capture ends if a
    /// service was chosen. The capture takes no input meanwhile.
    private(set) var sharing: ShareSheet?
    /// Input from before the menu closed belongs to the menu.
    private var shareClosed: TimeInterval = 0
    private var ignoringPress = false
    private(set) var windowSelection: WindowSelection?
    private var windowGeneration = 0
    /// Copy or Save pressed while the windows were still being captured.
    private var waiting: (action: Action, option: Bool)?
    private var pressPoint = CGPoint.zero
    private var touchedEdges: Set<Int> = []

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
        overlays.forEach { $0.swallows = { [weak self] in self?.swallows($0) ?? false } }
        observeInterruptions()
        overlays.forEach { $0.orderFrontRegardless() }
        let mouse = pointerLocation()
        let index = displays.firstIndex { $0.frame.contains(mouse) } ?? 0
        focus(display: index)
        waitForMovement(at: mouse, display: index)
    }

    /// The first state: every display dimmed, nothing picked out.
    func waitForMovement(at point: CGPoint, display: Int) {
        state.waitForMovement(from: point)
        track(point, display)
        redraw()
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

    /// Whether an overlay should drop this event: while the share menu is open,
    /// and the click or key that closed it.
    func swallows(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            ignoringPress = sharing != nil || event.timestamp <= shareClosed
            sharing?.close()
            return ignoringPress
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
             .leftMouseUp, .rightMouseUp, .otherMouseUp:
            return sharing != nil || ignoringPress
        case .keyDown:
            if let sharing {
                if event.keyCode == 53 { sharing.close() }
                return true
            }
            return event.timestamp <= shareClosed
        case .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate, .scrollWheel, .flagsChanged:
            return sharing != nil
        default:
            return false
        }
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
        if state.isWaitingForMovement, !state.pointerIs(at: pointerLocation()) { return }
        track(point, display)
        let new = state.rect == nil && state.mode == .idle
            ? windowRect(at: point, display: display).map { ($0, display) } : nil
        // Only when it changes, so resting on a window taps once.
        if let new, new.0 != hover?.rect { onHaptic?() }
        hover = new
        redraw()
    }

    func mouseDown(at point: CGPoint, display: Int, clicks: Int = 1, shift: Bool = false) {
        guard waiting == nil else { return }
        self.shift = shift
        pressPoint = point
        // A click elsewhere only finishes the text.
        if editing != nil {
            finishEditing()
            track(point, display)
            redraw()
            return
        }
        // A press without moving first: show what is under it, as a move would.
        if state.isWaitingForMovement {
            state.stopWaiting()
            pointerMoved(to: point, display: display)
        }
        focus(display: display)
        track(point, display)
        if shift, toggleWindow(at: point, display: display) {
            redraw()
            return
        }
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
        guard waiting == nil else { return }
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

    func mouseUp(at point: CGPoint, shift: Bool = false, option: Bool = false) {
        guard waiting == nil else { return }
        self.shift = shift
        guard let display = pointer?.display, editing == nil else { return }
        track(point, display)
        if drawing.gesture != nil {
            drawing.endGesture(at: local(point), constrain: shift, bounds: selectionLocal)
        } else {
            var pressed = false, stayed = false
            if case .pressed = state.mode { pressed = true }
            if state.isMoving { stayed = hypot(point.x - pressPoint.x, point.y - pressPoint.y)
                < SelectionState.dragThreshold }
            state.release(at: point, window: windowRect(at: point, display: display))
            if state.rect != nil { hover = nil }
            adoptDisplay()
            // A click on a window picks it; in a group it starts over with one.
            let restart = stayed && !shift && (windowSelection?.windows.count ?? 0) > 1
            if pressed || restart, let info = windowInfo(at: point, display: display) {
                choose(windows: [info], display: display, shadow: options.windowShadow != option)
            }
        }
        redraw()
    }

    // MARK: Windows

    private func windowInfo(at point: CGPoint, display: Int) -> WindowInfo? {
        guard windowRect(at: point, display: display) != nil else { return nil }
        return WindowPicking.info(at: SelectionGeometry.flipped(point, primaryHeight: primaryHeight),
                                  in: windows)
    }

    /// Shift+click adds or removes a window on the selection's display.
    private func toggleWindow(at point: CGPoint, display: Int) -> Bool {
        guard drawing.tool == .select, let current = windowSelection, current.display == display,
              let info = windowInfo(at: point, display: display) else { return false }
        var chosen = current.windows
        if let index = chosen.firstIndex(where: { $0.id == info.id }) { chosen.remove(at: index) }
        else { chosen.append(info) }
        if chosen.isEmpty {
            dropWindows()
            state.clear()
        } else {
            choose(windows: chosen, display: display, shadow: current.shadow)
        }
        return true
    }

    /// The part of a window on its display, in global AppKit points.
    func visibleRect(of window: WindowInfo, display: Int) -> CGRect {
        SelectionGeometry.flipped(window.frame, primaryHeight: primaryHeight)
            .intersection(displays[display].frame)
    }

    private func choose(windows chosen: [WindowInfo], display: Int, shadow: Bool) {
        // Front to back, as they are on screen.
        let ordered = windows.filter { window in chosen.contains { $0.id == window.id } }
        let union = ordered.reduce(CGRect.null) { $0.union(visibleRect(of: $1, display: display)) }
        guard !union.isNull else { return }
        state.select(union, display: display)
        adoptDisplay()
        guard let rect = state.rect else { return }
        windowGeneration += 1
        let generation = windowGeneration
        windowSelection = WindowSelection(windows: ordered, display: display, rect: rect, shadow: shadow)
        guard let captureWindows else { return }
        windowSelection?.pending = true
        captureWindows(ordered, frozen[display].scale) { [weak self] images in
            self?.windowsArrived(images, generation: generation)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + captureTimeout) { [weak self] in
            MainActor.assumeIsolated { self?.windowsArrived(nil, generation: generation) }
        }
    }

    /// The first answer for the current selection wins: images or give up.
    private func windowsArrived(_ images: [CGImage]?, generation: Int) {
        guard !finished, generation == windowGeneration, var selection = windowSelection,
              selection.pending else { return }
        selection.pending = false
        if let images, images.count == selection.windows.count,
           let base = makeBase(selection, images: images) {
            selection.base = base
            selection.captured = true
        } else if selection.windows.count > 1 {
            // Still only the chosen windows, cut from the frozen screen.
            selection.base = makeBase(selection, images: nil)
        }
        windowSelection = selection
        redraw()
        if let waiting {
            self.waiting = nil
            complete(waiting.action, option: waiting.option)
        }
    }

    /// Nil images: use the frozen pixels inside each window's rectangle.
    private func makeBase(_ selection: WindowSelection, images: [CGImage]?) -> FrozenImage? {
        let display = displays[selection.display], screen = frozen[selection.display]
        let width = display.image.width, height = display.image.height
        let origin = SelectionGeometry.flipped(display.frame, primaryHeight: primaryHeight).origin
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        var placed: [(image: CGImage, pixels: CGRect)] = []
        for (index, window) in selection.windows.enumerated() {
            let pixels = CGRect(x: ((window.frame.minX - origin.x) * screen.scale).rounded(),
                                y: ((window.frame.minY - origin.y) * screen.scale).rounded(),
                                width: (window.frame.width * screen.scale).rounded(),
                                height: (window.frame.height * screen.scale).rounded())
            if let images { placed.append((images[index], pixels)) }
            else {
                let visible = pixels.intersection(canvas)
                guard !visible.isEmpty, let part = display.image.cropping(to: visible) else { continue }
                placed.append((part, visible))
            }
        }
        guard let image = Finishing.composite(placed, width: width, height: height,
                                              space: FrozenImage.colorSpace(of: display.image)) else { return nil }
        return FrozenImage(image: image, scale: screen.scale, shapes: placed.map(\.pixels))
    }

    private func dropWindows() {
        windowGeneration += 1
        windowSelection = nil
    }

    /// What the selection's display shows and exports.
    func baseImage(display: Int) -> FrozenImage {
        if let selection = windowSelection, selection.display == display, let base = selection.base {
            return base
        }
        return frozen[display]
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
        guard waiting == nil else { return }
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
        if waiting != nil || !stepBack() { cancel() }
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
        guard waiting == nil else { return }
        if drawing.selectedID != nil { drawing.nudge(CGVector(dx: dx, dy: dy), repeating: repeating) }
        else { state.nudge(CGVector(dx: dx, dy: dy)) }
        redraw()
    }

    func selectFullDisplay() {
        guard waiting == nil, let pointer, !state.isDragging, !drawing.hasMarks else { return }
        state.select(displays[pointer.display].frame, display: pointer.display)
        hover = nil
        adoptDisplay()
        redraw()
    }

    /// Does nothing if that display is no longer connected.
    func selectLastRegion() {
        guard waiting == nil, !state.isDragging, !drawing.hasMarks, let lastRegion,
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
        guard waiting == nil else { return }
        guard state.rect != nil, !state.isDragging else { return }
        finishEditing()
        adoptDisplay()
        drawing.choose(tool)
        redraw()
    }

    func setColor(_ color: MarkColor) {
        guard waiting == nil else { return }
        if editing != nil { editing?.style.color = color; drawing.color = color }
        else { drawing.setColor(color) }
        redraw()
    }

    func setSize(_ size: CGFloat, finished: Bool) {
        guard waiting == nil else { return }
        if editing != nil { editing?.style.size = size; drawing.sizes[.text] = size }
        else { drawing.setSize(size, finished: finished) }
        redraw()
    }

    func deleteSelected() {
        guard waiting == nil else { return }
        drawing.deleteSelected()
        redraw()
    }

    func undo() {
        guard waiting == nil, editing == nil else { return }
        drawing.undo()
        redraw()
    }

    func redo() {
        guard waiting == nil, editing == nil else { return }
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
              let hex = PixelColor.hex(of: baseImage(display: target.display).image, x: target.x, y: target.y)
        else { return }
        pasteboard.clearContents()
        pasteboard.setString(hex, forType: .string)
        copiedColor = hex
        redraw()
    }

    // MARK: Magnifier

    /// The pixel to magnify, only while choosing, drawing or resizing.
    var magnifierTarget: (display: Int, x: Int, y: Int, anchor: CGPoint)? {
        guard let pointer, !state.isWaitingForMovement else { return nil }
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
        // Once moved or resized it is an ordinary area again.
        if let selection = windowSelection,
           state.rect != selection.rect || state.display != selection.display { dropWindows() }
        noteEdges()
        // Clearing the selection drops the tool; its display is gone with it.
        if state.rect == nil, !drawing.hasMarks, drawing.tool != .select { drawing.choose(.select) }
        views.forEach { $0.refresh() }
    }

    /// Taps when a dragged selection edge reaches the display's edge.
    private func noteEdges() {
        var edges: Set<Int> = []
        if let rect = state.rect {
            let frame = displays[state.display].frame
            if rect.minX <= frame.minX { edges.insert(0) }
            if rect.maxX >= frame.maxX { edges.insert(1) }
            if rect.minY <= frame.minY { edges.insert(2) }
            if rect.maxY >= frame.maxY { edges.insert(3) }
        }
        if state.isDragging, !edges.subtracting(touchedEdges).isEmpty { onHaptic?() }
        touchedEdges = edges
    }

    // MARK: Ending

    func cancel() { finish(.cancelled) }
    /// `option`: Option was held, which flips the margin once.
    func copy(option: Bool = false) { complete(.copy, option: option) }
    func save(option: Bool = false) { complete(.save, option: option) }
    func pin() { complete(.pin, option: false) }
    func recognizeText(option: Bool = false) { complete(.recognize, option: option) }
    func translate(option: Bool = false) { complete(.translate, option: option) }
    func openInPreview(option: Bool = false) { complete(.preview, option: option) }
    func share(option: Bool = false) { complete(.share, option: option) }

    private func openShare(_ shot: Screenshot) {
        let view = views[state.display]
        guard let button = view.shareButton, let makeShare else { return }
        let sheet: ShareSheet
        do { sheet = try makeShare(shot) }
        catch { return finish(.shareFailed(shot, error)) }
        sheet.onChoice = { [weak self] chosen in
            guard let self else { return }
            guard chosen else { return self.shareMenuClosed() }
            // After the menu has started the service from its button. The
            // overlay then goes, so it cannot hide the service's window.
            DispatchQueue.main.async { MainActor.assumeIsolated { self.finish(.share(shot)) } }
        }
        sharing = sheet
        views.forEach { $0.dismissHint() }
        // The menu opens at the menu level, far below the overlays.
        setOverlayLevel(NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1))
        NSCursor.arrow.set()
        sheet.show(at: button)
    }

    private func shareMenuClosed() {
        sharing = nil
        shareClosed = ProcessInfo.processInfo.systemUptime
        setOverlayLevel(.screenSaver)
        if overlays.indices.contains(state.display) {
            overlays[state.display].makeKey()
            if editing == nil { overlays[state.display].makeFirstResponder(views[state.display]) }
        }
    }

    private func setOverlayLevel(_ level: NSWindow.Level) {
        overlays.forEach { $0.level = level }
    }

    /// Hands the selected area over to a scrolling capture.
    func startScrolling() {
        finishEditing()
        guard waiting == nil, let rect = state.rect, !state.isDragging, drawing.gesture == nil else { return }
        if drawing.hasMarks {
            show(notice: screenshotText("已有标注时不能滚动截图。", "Scrolling capture is not available once you have drawn."))
            return
        }
        let display = displays[state.display]
        if rect.width < ScrollTuning.minArea.width || rect.height < ScrollTuning.minArea.height {
            show(notice: screenshotText("选区太小，无法滚动截图。", "The area is too small for scrolling capture."))
            return
        }
        guard let source = SelectionGeometry.streamSource(
                rect, screenFrame: display.frame,
                imageWidth: display.image.width, imageHeight: display.image.height) else {
            finish(.failed(CaptureError.cropFailed))
            return
        }
        let frame = display.frame
        finish(.scroll(ScrollArea(
            displayID: display.id, screenFrame: frame,
            scale: SelectionGeometry.pixelScale(imageWidth: display.image.width, screenWidth: frame.width),
            rect: CGRect(x: frame.minX + source.rect.minX, y: frame.maxY - source.rect.maxY,
                         width: source.rect.width, height: source.rect.height),
            source: source.rect, width: source.width, height: source.height,
            colorSpace: FrozenImage.colorSpace(of: display.image),
            region: display.uuid.map { LastRegion(displayUUID: $0, selection: rect, screenFrame: frame) })))
    }

    private func show(notice text: String) {
        notice = text
        noticeGeneration += 1
        let generation = noticeGeneration
        redraw()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, generation == self.noticeGeneration else { return }
            self.notice = nil
            self.redraw()
        }
    }

    private func complete(_ action: Action, option: Bool) {
        finishEditing()
        guard sharing == nil, let rect = state.rect, !state.isDragging, drawing.gesture == nil else { return }
        // Never a mix: the windows' image arrives, or is given up, first.
        if windowSelection?.pending == true {
            waiting = (action, option)
            return
        }
        let display = displays[state.display]
        let source = baseImage(display: state.display)
        let windowImage = windowSelection?.base != nil
        guard let crop = SelectionGeometry.pixelCrop(
                rect, screenFrame: display.frame,
                imageWidth: display.image.width, imageHeight: display.image.height),
              var image = source.image.cropping(to: crop) else {
            finish(.failed(CaptureError.cropFailed))
            return
        }
        let scale = SelectionGeometry.pixelScale(imageWidth: display.image.width,
                                                 screenWidth: display.frame.width)
        let shape = image
        // Without marks the captured pixels are passed on untouched.
        if drawing.hasMarks {
            guard let marked = AnnotationRenderer.export(
                    cropped: image, crop: crop, imageHeight: display.image.height,
                    scale: scale, marks: drawing.marks, frozen: source) else {
                finish(.failed(CaptureError.cropFailed))
                return
            }
            image = marked
        }
        // Windows get a shadow (one captured window only); areas get a margin.
        var border: ShadowStyle?
        if let selection = windowSelection {
            if selection.captured, selection.windows.count == 1, selection.shadow { border = .window }
        } else if options.margin != option {
            border = .margin
        }
        // A pin is the content itself: it keeps a window's transparent corners.
        if action != .pin, border != nil || (windowImage && !options.transparent) {
            guard let composed = Finishing.compose(image, shape: shape, scale: scale, shadow: border,
                                                   transparent: options.transparent) else {
                finish(.failed(CaptureError.cropFailed))
                return
            }
            image = composed
        }
        var textSource: CGImage?
        if action == .recognize || action == .translate {
            // Pixelated and covered stay hidden; other marks would only confuse it.
            let hidden = drawing.marks.filter { $0.tool == .pixelate || $0.tool == .cover }
            guard let read = hidden.isEmpty ? shape : AnnotationRenderer.export(
                    cropped: shape, crop: crop, imageHeight: display.image.height,
                    scale: scale, marks: hidden, frozen: source),
                  // Clear areas would read as black behind black text.
                  let flat = Finishing.compose(read, shape: read, scale: scale, shadow: nil,
                                               transparent: false) else {
                finish(.failed(CaptureError.cropFailed))
                return
            }
            textSource = flat
        }
        let frame = display.frame
        let shot = Screenshot(
            image: image,
            scale: scale,
            rect: CGRect(x: frame.minX + crop.minX / scale, y: frame.maxY - crop.maxY / scale,
                         width: crop.width / scale, height: crop.height / scale),
            region: display.uuid.map {
                LastRegion(displayUUID: $0, selection: rect, screenFrame: frame)
            },
            textSource: textSource)
        switch action {
        case .copy: finish(.copy(shot))
        case .save: finish(.save(shot))
        case .pin: finish(.pin(shot))
        case .recognize: finish(.recognize(shot))
        case .translate: finish(.translate(shot))
        case .preview: finish(.preview(shot))
        case .share: openShare(shot)
        }
    }

    private func finish(_ outcome: Outcome) {
        guard !finished else { return }
        finished = true
        // A menu still open (something interrupted the capture) goes too.
        sharing?.onChoice = nil
        sharing?.close()
        sharing = nil
        windowGeneration += 1
        waiting = nil
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        ScreenshotSettings.shared.markColor = drawing.color
        ScreenshotSettings.shared.coverColor = drawing.coverColor
        ScreenshotSettings.shared.markerColor = drawing.markerColor
        ScreenshotSettings.shared.markSizes = drawing.sizes
        editing = nil
        views.forEach {
            $0.discardEditor()
            $0.dismissHint()
        }
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
        NSCursor.arrow.set()
        onFinish?(outcome)
    }
}
