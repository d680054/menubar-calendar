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

    var onFinish: ((Outcome) -> Void)?
    /// Where C puts the colour (replaced in tests).
    var pasteboard = NSPasteboard.general

    private(set) var state: SelectionState
    /// Window under the pointer while nothing is selected.
    private(set) var hover: (rect: CGRect, display: Int)?
    /// Last known pointer position and the display it is on.
    private(set) var pointer: (point: CGPoint, display: Int)?
    private(set) var copiedColor: String?

    let displays: [DisplayCapture]
    private let windows: [WindowInfo]
    private let primaryHeight: CGFloat
    private let lastRegion: LastRegion?

    private var overlays: [OverlayWindow] = []
    private(set) var views: [SelectionView] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var finished = false

    init(displays: [DisplayCapture], windows: [WindowInfo], primaryHeight: CGFloat,
         lastRegion: LastRegion? = nil) {
        self.displays = displays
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
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.cancel() }
            }
            observers.append((center, token))
        }
    }

    func focus(display: Int) {
        guard overlays.indices.contains(display), !overlays[display].isKeyWindow else { return }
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

    func mouseDown(at point: CGPoint, display: Int) {
        focus(display: display)
        track(point, display)
        state.press(at: point, display: display)
        redraw()
    }

    func mouseDragged(to point: CGPoint) {
        guard let display = pointer?.display else { return }
        track(point, display)
        state.drag(to: point)
        if state.isDragging { hover = nil }
        redraw()
    }

    func mouseUp(at point: CGPoint) {
        guard let display = pointer?.display else { return }
        track(point, display)
        state.release(at: point, window: windowRect(at: point, display: display))
        if state.rect != nil { hover = nil }
        redraw()
    }

    private func track(_ point: CGPoint, _ display: Int) {
        if pointer?.point != point { copiedColor = nil }
        pointer = (point, display)
    }

    /// Right-click: drop the selection, or leave if there is none.
    func secondaryClick(at point: CGPoint, display: Int) {
        if state.hasSomethingToClear {
            state.clear()
            pointerMoved(to: point, display: display)
        } else {
            cancel()
        }
    }

    // MARK: Keys

    func nudge(dx: CGFloat, dy: CGFloat) {
        state.nudge(CGVector(dx: dx, dy: dy))
        redraw()
    }

    func selectFullDisplay() {
        guard let pointer, !state.isDragging else { return }
        state.select(displays[pointer.display].frame, display: pointer.display)
        hover = nil
        redraw()
    }

    /// Does nothing if that display is no longer connected.
    func selectLastRegion() {
        guard !state.isDragging, let lastRegion,
              let index = displays.firstIndex(where: { $0.uuid == lastRegion.displayUUID }) else { return }
        state.select(lastRegion.rect(in: displays[index].frame), display: index)
        hover = nil
        redraw()
    }

    func toggleRatioLock() {
        state.toggleRatioLock()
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
        views.forEach { $0.refresh() }
    }

    // MARK: Ending

    func cancel() { finish(.cancelled) }
    func copy() { complete(.copy) }
    func save() { complete(.save) }

    private func complete(_ action: Action) {
        guard let rect = state.rect, !state.isDragging else { return }
        let display = displays[state.display]
        guard let crop = SelectionGeometry.pixelCrop(
                rect, screenFrame: display.frame,
                imageWidth: display.image.width, imageHeight: display.image.height),
              let image = display.image.cropping(to: crop) else {
            finish(.failed(CaptureError.cropFailed))
            return
        }
        let shot = Screenshot(
            image: image,
            scale: SelectionGeometry.pixelScale(imageWidth: display.image.width,
                                                screenWidth: display.frame.width),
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
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
        NSCursor.arrow.set()
        onFinish?(outcome)
    }
}
