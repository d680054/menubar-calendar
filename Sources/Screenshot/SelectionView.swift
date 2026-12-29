//
//  SelectionView.swift
//  Draws the frozen display and the selection; forwards input to the session.
//

import AppKit

final class SelectionView: NSView {
    /// Nil once the capture is over. AppKit, and the share menu, can hold this
    /// view longer than the session lives, and still send it events.
    private weak var session: CaptureSession?
    private let display: Int
    private let screenFrame: CGRect

    // The frozen image is a layer's contents, so it is never redrawn; only
    // these shapes and small subviews change as the pointer moves.
    private let backdrop = NSView()
    private let marks = AnnotationView()
    private let chrome = PassiveView()
    private let markOutline = CAShapeLayer()
    private let markHandles = CAShapeLayer()
    /// Outlines each window of a group.
    private let windowOutlines = CAShapeLayer()
    private var editor: MarkTextView?
    private let popover = StylePopover()
    private let dim = CAShapeLayer()
    private let border = CAShapeLayer()
    private let handles = CAShapeLayer()
    private let toolbar = CaptureToolbar()
    private let pinButton = PinButton()
    private let sizeLabel = SizeLabel()
    private let notice = NSTextField(labelWithString: "")
    private let magnifier: MagnifierView
    let hintView = HintView()
    private var hints = HintTimer<CaptureCommand>()
    private var hintWork: DispatchWorkItem?

    init(session: CaptureSession, display: Int) {
        self.session = session
        self.display = display
        let capture = session.displays[display]
        screenFrame = capture.frame
        magnifier = MagnifierView(image: capture.image)
        super.init(frame: CGRect(origin: .zero, size: capture.frame.size))
        // Every subview must be layer-backed, or the frozen image covers it.
        wantsLayer = true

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
        // A separate child hosts the drawing layers so the controls stay on top.
        backdrop.layer = root
        backdrop.wantsLayer = true
        backdrop.frame = bounds
        addSubview(backdrop)
        marks.frame = bounds
        addSubview(marks)
        // Outlines and handles sit above the marks.
        let chromeRoot = CALayer()
        markOutline.fillColor = nil
        markOutline.strokeColor = NSColor.controlAccentColor.cgColor
        markOutline.lineDashPattern = [4, 3]
        markHandles.fillColor = NSColor.white.cgColor
        markHandles.strokeColor = NSColor.controlAccentColor.cgColor
        markHandles.lineWidth = 1.5
        windowOutlines.fillColor = nil
        windowOutlines.strokeColor = NSColor.controlAccentColor.cgColor
        windowOutlines.lineWidth = 2
        for layer in [windowOutlines, border, handles, markOutline, markHandles] { chromeRoot.addSublayer(layer) }
        chrome.layer = chromeRoot
        chrome.wantsLayer = true
        chrome.frame = bounds
        addSubview(chrome)

        toolbar.onTool = { [weak session] in session?.choose($0) }
        toolbar.onUndo = { [weak session] in session?.undo() }
        popover.onColor = { [weak session] in session?.setColor($0) }
        popover.onSize = { [weak session] in session?.setSize($0, finished: $1) }
        popover.isHidden = true
        toolbar.isHidden = true
        toolbar.onCancel = { [weak session] in session?.cancel() }
        toolbar.onSave = { [weak session] in session?.save(option: NSEvent.modifierFlags.contains(.option)) }
        toolbar.onCopy = { [weak session] in session?.copy(option: NSEvent.modifierFlags.contains(.option)) }
        toolbar.onRecognize = { [weak session] in
            session?.recognizeText(option: NSEvent.modifierFlags.contains(.option))
        }
        toolbar.onTranslate = { [weak session] in
            session?.translate(option: NSEvent.modifierFlags.contains(.option))
        }
        toolbar.onPreview = { [weak session] in
            session?.openInPreview(option: NSEvent.modifierFlags.contains(.option))
        }
        toolbar.onScroll = { [weak session] in session?.startScrolling() }
        toolbar.onShare = { [weak session] in
            session?.share(option: NSEvent.modifierFlags.contains(.option))
        }
        notice.isHidden = true
        notice.alignment = .center
        notice.textColor = .white
        notice.drawsBackground = true
        notice.backgroundColor = NSColor.black.withAlphaComponent(0.8)
        pinButton.onPress = { [weak session] in session?.pin() }
        pinButton.isHidden = true
        sizeLabel.isHidden = true
        sizeLabel.onToggleLock = { [weak session] in session?.toggleRatioLock() }
        magnifier.isHidden = true
        addSubview(sizeLabel)
        addSubview(toolbar)
        addSubview(popover)
        addSubview(pinButton)
        addSubview(magnifier)
        addSubview(notice)
        addSubview(hintView)
        // The session is still being built; it calls refresh() on first input.
        dim.path = CGPath(rect: bounds, transform: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func local(_ rect: CGRect) -> CGRect {
        SelectionGeometry.viewLocal(rect, screenFrame: screenFrame)
    }

    func refresh() {
        guard let session else { return }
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
        let group = CGMutablePath()
        if selected != nil, let windows = session.windowSelection, windows.windows.count > 1 {
            for window in windows.windows {
                group.addRect(local(session.visibleRect(of: window, display: display)))
            }
        }
        windowOutlines.path = group
        CATransaction.commit()

        refreshMarks(selected: selected)
        refreshEditor()

        let inset = session.displays[display].topInset
        let container = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - inset)
        let target = selected == nil ? nil : session.styleTarget
        if let selected {
            sizeLabel.update(size: selected.size, locked: state.ratio != nil)
            toolbar.update(active: session.editing != nil ? .text : session.drawing.tool,
                           canUndo: session.drawing.document.canUndo,
                           canScroll: !session.drawing.hasMarks)
            let origin = SelectionGeometry.toolbarOrigin(
                selection: selected, toolbar: toolbar.frame.size, container: container)
            toolbar.setFrameOrigin(origin)
            var obstacles = [CGRect(origin: origin, size: toolbar.frame.size)]
            if let target {
                popover.update(tool: target.tool, style: target.style)
                popover.setFrameOrigin(SelectionGeometry.popoverOrigin(
                    toolbar: obstacles[0], popover: popover.frame.size,
                    anchorX: origin.x + toolbar.buttonMidX(target.tool),
                    selection: selected, container: container))
                obstacles.append(popover.frame)
            }
            pinButton.setFrameOrigin(SelectionGeometry.pinOrigin(
                selection: selected, button: pinButton.frame.size,
                obstacles: obstacles, container: container))
            obstacles.append(pinButton.frame)
            sizeLabel.setFrameOrigin(SelectionGeometry.labelOrigin(
                selection: selected, label: sizeLabel.frame.size,
                obstacles: obstacles, container: container))
        }
        toolbar.isHidden = selected == nil || state.isDrawingNew
        popover.isHidden = toolbar.isHidden || target == nil
        pinButton.isHidden = toolbar.isHidden
        sizeLabel.isHidden = selected == nil
        if let text = session.notice, let selected {
            notice.stringValue = " \(text) "
            notice.sizeToFit()
            notice.setFrameOrigin(CGPoint(
                x: min(max(selected.midX - notice.frame.width / 2, 0), bounds.width - notice.frame.width),
                y: min(max(selected.midY, 0), container.maxY - notice.frame.height)))
            notice.isHidden = false
        } else {
            notice.isHidden = true
        }
        refreshMagnifier(container: container)
        refreshHint()
    }

    /// The capture is over: nothing more comes in, and the frozen screen is let
    /// go at once. The buttons stay, for the share menu opened from one.
    func end() {
        session = nil
        discardEditor()
        dismissHint()
        trackingAreas.forEach(removeTrackingArea)
        window?.ignoresMouseEvents = true
        window?.acceptsMouseMovedEvents = false
        window?.makeFirstResponder(nil)
        backdrop.layer?.contents = nil
        marks.clear()
        magnifier.image = nil
        magnifier.isHidden = true
    }

    // MARK: Button hints

    /// The visible button at `point` (view coordinates).
    private func hintTarget(at point: CGPoint) -> CaptureCommand? {
        if !pinButton.isHidden, pinButton.frame.contains(point) { return .pin }
        if !sizeLabel.isHidden, sizeLabel.lockFrame.offsetBy(dx: sizeLabel.frame.minX,
                                                             dy: sizeLabel.frame.minY).contains(point) {
            return .ratioLock
        }
        if !popover.isHidden, popover.frame.contains(point) { return nil }
        if !toolbar.isHidden, toolbar.frame.contains(point) {
            return toolbar.button(at: CGPoint(x: point.x - toolbar.frame.minX,
                                              y: point.y - toolbar.frame.minY))?.command
        }
        return nil
    }

    /// The pointer is at `point`, or has left (nil).
    func hover(at point: CGPoint?) {
        guard session != nil else { return }
        hints.pointer(over: point.flatMap(hintTarget(at:)), at: ProcessInfo.processInfo.systemUptime)
        refreshHint()
        hintWork?.cancel()
        hintWork = nil
        guard let deadline = hints.deadline else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hints.tick(at: ProcessInfo.processInfo.systemUptime)
                self.refreshHint()
            }
        }
        hintWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(deadline - ProcessInfo.processInfo.systemUptime, 0),
                                      execute: work)
    }

    func dismissHint() {
        hintWork?.cancel()
        hintWork = nil
        hints.dismiss()
        hintView.isHidden = true
    }

    /// What the share menu opens from.
    var shareButton: NSView? { toolbar.isHidden ? nil : toolbar.view(of: .share) }

    /// A visible button and the control it is part of, in view coordinates.
    func buttonFrame(_ command: CaptureCommand) -> (button: CGRect, bar: CGRect)? {
        switch command {
        case .pin:
            return pinButton.isHidden ? nil : (pinButton.frame, pinButton.frame)
        case .ratioLock:
            let lock = sizeLabel.lockFrame.offsetBy(dx: sizeLabel.frame.minX, dy: sizeLabel.frame.minY)
            return sizeLabel.isHidden ? nil : (lock, sizeLabel.frame)
        default:
            guard !toolbar.isHidden, let frame = toolbar.frame(of: command) else { return nil }
            return (frame.offsetBy(dx: toolbar.frame.minX, dy: toolbar.frame.minY), toolbar.frame)
        }
    }

    /// Shows or moves the hint to match the controls as they are now.
    private func refreshHint() {
        guard let session, let command = hints.shown else {
            hintView.isHidden = true
            return
        }
        guard let (button, bar) = buttonFrame(command) else { return dismissHint() }
        let disabled = toolbar.button(at: CGPoint(x: button.midX - toolbar.frame.minX,
                                                  y: button.midY - toolbar.frame.minY))?.enabled == false
        hintView.text = command.hint(chinese: screenshotText("zh", "en") == "zh",
                                     locked: sizeLabel.locked, disabled: disabled)
        let obstacles = [toolbar, popover, pinButton, sizeLabel]
            .filter { !$0.isHidden && $0.frame != bar }.map(\.frame)
        let container = CGRect(x: 0, y: 0, width: bounds.width,
                               height: bounds.height - session.displays[display].topInset)
        hintView.setFrameOrigin(SelectionGeometry.hintOrigin(
            button: button, bar: bar, hint: hintView.frame.size, obstacles: obstacles, container: container))
        hintView.isHidden = false
    }

    private func refreshMarks(selected: CGRect?) {
        guard let session else { return }
        let drawing = session.drawing
        var visible = selected == nil ? [] : drawing.visibleMarks
        // The text being typed is shown by the editor instead.
        if let id = session.editing?.id { visible.removeAll { $0.id == id } }
        let windows = session.windowSelection
        marks.show(visible, clip: selected ?? .zero, source: session.baseImage(display: display),
                   windowed: selected != nil && windows?.base != nil,
                   transparent: session.options.transparent)

        let outline = CGMutablePath(), dots = CGMutablePath()
        if selected != nil, session.editing == nil, let mark = drawing.selected {
            let points = AnnotationGeometry.handles(mark)
            if points.isEmpty {
                outline.addRect(AnnotationGeometry.frame(mark).insetBy(dx: -3, dy: -3))
            } else if mark.tool == .highlight {
                // It has no stroke of its own to show where it is.
                outline.addRect(AnnotationGeometry.frame(mark))
            }
            for (_, p) in points {
                dots.addRect(CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        markOutline.path = outline
        markHandles.path = dots
        CATransaction.commit()
    }

    // MARK: Text editing

    var editorString: String? { editor?.string }

    func discardEditor() {
        guard let editor else { return }
        self.editor = nil
        if window?.firstResponder === editor { window?.makeFirstResponder(self) }
        editor.removeFromSuperview()
    }

    private func refreshEditor() {
        guard let session, let edit = session.editing, session.state.display == display else {
            discardEditor()
            return
        }
        if let editor {
            editor.apply(edit.style)
            return
        }
        let view = MarkTextView(topLeft: edit.origin, string: edit.string, style: edit.style)
        view.onFinish = { [weak session] in session?.finishEditing() }
        editor = view
        addSubview(view, positioned: .above, relativeTo: chrome)
        window?.makeFirstResponder(view)
    }

    private func refreshMagnifier(container: CGRect) {
        guard let session, let target = session.magnifierTarget, target.display == display,
              let pointer = session.pointer else {
            magnifier.isHidden = true
            return
        }
        // Position as the pointer sees it: points from the display's top-left.
        let shownPoint = CGPoint(x: target.anchor.x - screenFrame.minX,
                                 y: screenFrame.maxY - target.anchor.y)
        magnifier.image = session.baseImage(display: display).image
        magnifier.update(x: target.x, y: target.y, position: shownPoint, copied: session.copiedColor)
        let at = CGPoint(x: pointer.point.x - screenFrame.minX, y: pointer.point.y - screenFrame.minY)
        magnifier.setFrameOrigin(SelectionGeometry.magnifierOrigin(
            pointer: at, size: magnifier.frame.size, container: container))
        magnifier.isHidden = overControls(at) && !session.state.isDragging
    }

    private func overControls(_ point: CGPoint) -> Bool {
        (!toolbar.isHidden && toolbar.frame.contains(point))
            || (!popover.isHidden && popover.frame.contains(point))
            || (!pinButton.isHidden && pinButton.frame.contains(point))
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
        guard session != nil else { return }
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
        guard let session else { return }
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
        } else if let editor, editor.frame.contains(point) {
            NSCursor.iBeam.set()
        } else if let rect = state.rect, state.display == display {
            setSelectionCursor(global: global, local: point, rect: rect)
        } else {
            NSCursor.crosshair.set()
        }
    }

    private func setSelectionCursor(global: CGPoint, local: CGPoint, rect: CGRect) {
        guard let session else { return }
        let drawing = session.drawing
        if let mark = drawing.selected, let handle = AnnotationGeometry.handle(at: local, of: mark) {
            if case .box(let box) = handle { Self.cursor(for: box).set() }
            else { NSCursor.openHand.set() }
            return
        }
        switch SelectionMath.hit(global, rect: rect) {
        case .handle(let handle):
            Self.cursor(for: handle).set()
        case .inside where drawing.tool == .text:
            NSCursor.iBeam.set()
        case .inside where drawing.tool != .select:
            NSCursor.crosshair.set()
        case .inside:
            NSCursor.openHand.set()
        case .outside:
            if drawing.hasMarks { NSCursor.arrow.set() } else { NSCursor.crosshair.set() }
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
        guard let session else { return }
        session.focus(display: display)
    }

    override func mouseMoved(with event: NSEvent) {
        guard let session else { return }
        let point = globalPoint(event)
        session.pointerMoved(to: point, display: display)
        setCursor(at: point)
        hover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hover(at: nil)
    }

    override func mouseDown(with event: NSEvent) {
        guard let session else { return }
        let point = globalPoint(event)
        session.mouseDown(at: point, display: display, clicks: event.clickCount,
                          shift: event.modifierFlags.contains(.shift))
        setCursor(at: point)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let session else { return }
        let point = globalPoint(event)
        session.mouseDragged(to: point, shift: event.modifierFlags.contains(.shift))
        setCursor(at: point)
    }

    override func mouseUp(with event: NSEvent) {
        guard let session else { return }
        let point = globalPoint(event)
        session.mouseUp(at: point, shift: event.modifierFlags.contains(.shift),
                        option: event.modifierFlags.contains(.option))
        setCursor(at: point)
    }

    override func flagsChanged(with event: NSEvent) {
        session?.shiftChanged(event.modifierFlags.contains(.shift))
    }

    override func rightMouseDown(with event: NSEvent) {
        session?.secondaryClick(at: globalPoint(event), display: display)
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { session != nil }

    override func keyDown(with event: NSEvent) {
        dismissHint()
        // While typing, every key belongs to the text view.
        guard let session, session.editing == nil else { return }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        let repeating = event.isARepeat
        switch event.keyCode {
        case 53: session.escape()                    // Esc
        case 36, 76, 49:                             // Return, Enter, Space
            session.copy(option: event.modifierFlags.contains(.option))
        case 51, 117: session.deleteSelected()       // Delete, forward delete
        case 123: session.nudge(dx: -step, dy: 0, repeating: repeating)
        case 124: session.nudge(dx: step, dy: 0, repeating: repeating)
        case 125: session.nudge(dx: 0, dy: -step, repeating: repeating)
        case 126: session.nudge(dx: 0, dy: step, repeating: repeating)
        default:
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "f": session.selectFullDisplay()
            case "r": session.selectLastRegion()
            case "c": session.copyColor()
            case let key?: CaptureCommand.plain(key).map(run)
            case nil: break
            }
        }
    }

    /// The commands that have a key of their own.
    private func run(_ command: CaptureCommand) {
        guard let session else { return }
        switch command {
        case .tool(.select): if session.drawing.tool != .select { session.choose(.select) }
        case .tool(let tool): session.choose(tool)
        case .pin: session.pin()
        case .recognize: session.recognizeText()
        case .translate: session.translate()
        case .preview: session.openInPreview()
        case .scroll: session.startScrolling()
        case .undo, .cancel, .share, .save, .copy, .ratioLock: break
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let session else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        dismissHint()
        if modifiers.subtracting(.option) == .command, CaptureCommand.save.key == .command(key) {
            session.save(option: modifiers.contains(.option))
            return true
        }
        if session.editing != nil {
            // We are not the active app, so the Edit menu does not get these.
            if let editor, editor.handleCommand(key: key, modifiers: modifiers) { return true }
        } else if CaptureCommand.undo.key == .command(key), modifiers == .command {
            session.undo()
            return true
        } else if key == "z", modifiers == [.command, .shift] {
            session.redo()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
