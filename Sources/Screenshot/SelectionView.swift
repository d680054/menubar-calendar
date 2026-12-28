//
//  SelectionView.swift
//  Draws the frozen display and the selection; forwards input to the session.
//

import AppKit

final class SelectionView: NSView {
    private unowned let session: CaptureSession
    private let display: Int
    private let screenFrame: CGRect

    // The frozen image is a layer's contents, so it is never redrawn; only
    // these shapes and small subviews change as the pointer moves.
    private let backdrop = NSView()
    private let dim = CAShapeLayer()
    private let border = CAShapeLayer()
    private let handles = CAShapeLayer()
    private let toolbar = CaptureToolbar()
    private let sizeLabel = SizeLabel()
    private let magnifier: MagnifierView

    init(session: CaptureSession, display: Int) {
        self.session = session
        self.display = display
        let capture = session.displays[display]
        screenFrame = capture.frame
        magnifier = MagnifierView(image: capture.image)
        super.init(frame: CGRect(origin: .zero, size: capture.frame.size))

        let root = CALayer()
        root.contents = capture.image
        root.contentsGravity = .resize
        dim.fillColor = NSColor.black.withAlphaComponent(0.4).cgColor
        dim.fillRule = .evenOdd
        border.fillColor = nil
        border.strokeColor = NSColor.controlAccentColor.cgColor
        border.lineWidth = 2
        handles.fillColor = NSColor.white.cgColor
        handles.strokeColor = NSColor.controlAccentColor.cgColor
        handles.lineWidth = 1.5
        root.addSublayer(dim)
        root.addSublayer(border)
        root.addSublayer(handles)
        // A separate child hosts the drawing layers so the controls stay on top.
        backdrop.layer = root
        backdrop.wantsLayer = true
        backdrop.frame = bounds
        addSubview(backdrop)

        toolbar.isHidden = true
        toolbar.onCancel = { [weak session] in session?.cancel() }
        toolbar.onSave = { [weak session] in session?.save() }
        toolbar.onCopy = { [weak session] in session?.copy() }
        sizeLabel.isHidden = true
        sizeLabel.onToggleLock = { [weak session] in session?.toggleRatioLock() }
        magnifier.isHidden = true
        addSubview(sizeLabel)
        addSubview(toolbar)
        addSubview(magnifier)
        // The session is still being built; it calls refresh() on first input.
        dim.path = CGPath(rect: bounds, transform: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func local(_ rect: CGRect) -> CGRect {
        SelectionGeometry.viewLocal(rect, screenFrame: screenFrame)
    }

    func refresh() {
        let state = session.state
        let selected = state.display == display ? state.rect.map(local) : nil
        let hovered = session.hover.flatMap { $0.display == display ? local($0.rect) : nil }
        let shown = selected ?? hovered

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGMutablePath()
        path.addRect(bounds)
        if let shown { path.addRect(shown) }
        dim.path = path
        border.path = shown.map { CGPath(rect: $0, transform: nil) }
        let dots = CGMutablePath()
        if let selected, !state.isDrawingNew {
            for handle in Handle.all {
                let p = handle.position(on: selected)
                dots.addEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
            }
        }
        handles.path = dots
        CATransaction.commit()

        let inset = session.displays[display].topInset
        let container = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - inset)
        if let selected {
            sizeLabel.update(size: selected.size, locked: state.ratio != nil)
            let origin = SelectionGeometry.toolbarOrigin(
                selection: selected, toolbar: toolbar.frame.size, container: container)
            toolbar.setFrameOrigin(origin)
            sizeLabel.setFrameOrigin(SelectionGeometry.labelOrigin(
                selection: selected, label: sizeLabel.frame.size,
                toolbar: CGRect(origin: origin, size: toolbar.frame.size), container: container))
        }
        toolbar.isHidden = selected == nil || state.isDrawingNew
        sizeLabel.isHidden = selected == nil
        refreshMagnifier(container: container)
    }

    private func refreshMagnifier(container: CGRect) {
        guard let target = session.magnifierTarget, target.display == display,
              let pointer = session.pointer else {
            magnifier.isHidden = true
            return
        }
        // Position as the pointer sees it: points from the display's top-left.
        let shownPoint = CGPoint(x: target.anchor.x - screenFrame.minX,
                                 y: screenFrame.maxY - target.anchor.y)
        magnifier.update(x: target.x, y: target.y, position: shownPoint, copied: session.copiedColor)
        let at = CGPoint(x: pointer.point.x - screenFrame.minX, y: pointer.point.y - screenFrame.minY)
        magnifier.setFrameOrigin(SelectionGeometry.magnifierOrigin(
            pointer: at, size: magnifier.frame.size, container: container))
        magnifier.isHidden = overControls(at) && !session.state.isDragging
    }

    private func overControls(_ point: CGPoint) -> Bool {
        (!toolbar.isHidden && toolbar.frame.contains(point))
            || (!sizeLabel.isHidden && sizeLabel.frame.contains(point))
    }

    /// The magnifier never takes clicks.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit?.isDescendant(of: magnifier) == true ? self : hit
    }

    // MARK: Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited],
            owner: self))
    }

    private func globalPoint(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        return CGPoint(x: local.x + screenFrame.minX, y: local.y + screenFrame.minY)
    }

    private func setCursor(at global: CGPoint) {
        let state = session.state
        let point = CGPoint(x: global.x - screenFrame.minX, y: global.y - screenFrame.minY)
        if state.isMoving {
            NSCursor.closedHand.set()
        } else if state.isResizing, let handle = state.activeHandle {
            Self.cursor(for: handle).set()
        } else if state.isDrawingNew {
            NSCursor.crosshair.set()
        } else if overControls(point) {
            NSCursor.arrow.set()
        } else if let rect = state.rect, state.display == display {
            switch SelectionMath.hit(global, rect: rect) {
            case .handle(let handle): Self.cursor(for: handle).set()
            case .inside: NSCursor.openHand.set()
            case .outside: NSCursor.crosshair.set()
            }
        } else {
            NSCursor.crosshair.set()
        }
    }

    private static func cursor(for handle: Handle) -> NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch (handle.dx, handle.dy) {
            case (-1, 1): position = .topLeft
            case (0, 1): position = .top
            case (1, 1): position = .topRight
            case (1, 0): position = .right
            case (1, -1): position = .bottomRight
            case (0, -1): position = .bottom
            case (-1, -1): position = .bottomLeft
            default: position = .left
            }
            return .frameResize(position: position, directions: .all)
        }
        // Older systems have no public diagonal resize cursor.
        if handle.isCorner { return .crosshair }
        return handle.dx != 0 ? .resizeLeftRight : .resizeUpDown
    }

    override func mouseEntered(with event: NSEvent) {
        session.focus(display: display)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = globalPoint(event)
        session.pointerMoved(to: point, display: display)
        setCursor(at: point)
    }

    override func mouseDown(with event: NSEvent) {
        let point = globalPoint(event)
        session.mouseDown(at: point, display: display)
        setCursor(at: point)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = globalPoint(event)
        session.mouseDragged(to: point)
        setCursor(at: point)
    }

    override func mouseUp(with event: NSEvent) {
        let point = globalPoint(event)
        session.mouseUp(at: point)
        setCursor(at: point)
    }

    override func rightMouseDown(with event: NSEvent) {
        session.secondaryClick(at: globalPoint(event), display: display)
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 53: session.cancel()                    // Esc
        case 36, 76, 49: session.copy()              // Return, Enter, Space
        case 123: session.nudge(dx: -step, dy: 0)
        case 124: session.nudge(dx: step, dy: 0)
        case 125: session.nudge(dx: 0, dy: -step)
        case 126: session.nudge(dx: 0, dy: step)
        default:
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "f": session.selectFullDisplay()
            case "r": session.selectLastRegion()
            case "c": session.copyColor()
            default: break
            }
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "s" {
            session.save()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
