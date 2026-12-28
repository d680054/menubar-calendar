//
//  PinController.swift
//  Images pinned on top of other windows. They live until closed or the app
//  quits.
//

import AppKit

/// Takes the keyboard when clicked (for Esc) without activating the app.
final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Where it was captured, even under the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class PinView: NSView {
    let image: CGImage
    let scale: CGFloat
    /// The size at 100%: exactly what was captured.
    let base: CGSize
    private(set) var zoom: CGFloat = 1

    var onClose: (() -> Void)?
    var onCloseAll: (() -> Void)?
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?

    private let close = NSButton()
    private var dragStart: (mouse: CGPoint, origin: CGPoint)?

    init(image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = scale
        base = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        super.init(frame: CGRect(origin: .zero, size: base))
        wantsLayer = true
        layer?.contents = image
        layer?.contentsGravity = .resize
        layer?.contentsScale = scale

        close.image = NSImage(systemSymbolName: "xmark.circle.fill",
                              accessibilityDescription: screenshotText("关闭", "Close"))?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.white, .darkGray]))
        close.toolTip = screenshotText("关闭 (⌘W)", "Close (⌘W)")
        close.isBordered = false
        close.imagePosition = .imageOnly
        close.refusesFirstResponder = true
        close.target = self
        close.action = #selector(closePressed)
        close.isHidden = true
        close.frame = CGRect(x: 4, y: base.height - 24, width: 20, height: 20)
        close.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(close)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { close.isHidden = false }
    override func mouseExited(with event: NSEvent) { close.isHidden = true }

    // MARK: Move and zoom

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onClose?()
            return
        }
        guard let window else { return }
        dragStart = (NSEvent.mouseLocation, window.frame.origin)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let mouse = NSEvent.mouseLocation
        move(to: CGPoint(x: dragStart.origin.x + mouse.x - dragStart.mouse.x,
                         y: dragStart.origin.y + mouse.y - dragStart.mouse.y))
    }

    override func mouseUp(with event: NSEvent) { dragStart = nil }

    func move(to origin: CGPoint) {
        guard let window else { return }
        apply(CGRect(origin: origin, size: window.frame.size))
    }

    override func scrollWheel(with event: NSEvent) {
        // Trackpads report points, wheels report notches.
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 0.005 : 0.1
        guard event.scrollingDeltaY != 0 else { return }
        zoom(by: exp(event.scrollingDeltaY * step), around: NSEvent.mouseLocation)
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, around: NSEvent.mouseLocation)
    }

    func zoom(by factor: CGFloat, around anchor: CGPoint) {
        setZoom(PinGeometry.zoom(zoom, by: factor), around: anchor)
    }

    func setZoom(_ new: CGFloat, around anchor: CGPoint) {
        guard let window else { return }
        zoom = min(max(new, PinGeometry.zoomRange.lowerBound), PinGeometry.zoomRange.upperBound)
        apply(PinGeometry.frame(window.frame, base: base, zoom: zoom, anchor: anchor))
    }

    /// Moves the window there, keeping part of it on a display.
    func apply(_ frame: CGRect) {
        window?.setFrame(PinGeometry.reachable(frame, screens: NSScreen.screens.map(\.visibleFrame)),
                         display: true)
    }

    // MARK: Commands

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onClose?() } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.isKeyWindow == true,
              event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
        else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "w": onClose?()
        case "c": onCopy?()
        case "s": onSave?()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ zh: String, _ en: String, _ action: Selector, tag: Int = 0) {
            let item = NSMenuItem(title: screenshotText(zh, en), action: action, keyEquivalent: "")
            item.target = self
            item.tag = tag
            menu.addItem(item)
        }
        add("复制", "Copy", #selector(copyPressed))
        add("保存…", "Save…", #selector(savePressed))
        menu.addItem(.separator())
        add("50%", "50%", #selector(zoomPressed(_:)), tag: 50)
        add("实际大小", "Actual size", #selector(zoomPressed(_:)), tag: 100)
        add("150%", "150%", #selector(zoomPressed(_:)), tag: 150)
        menu.addItem(.separator())
        add("关闭", "Close", #selector(closePressed))
        add("全部关闭", "Close all", #selector(closeAllPressed))
        return menu
    }

    @objc private func zoomPressed(_ sender: NSMenuItem) {
        guard let frame = window?.frame else { return }
        setZoom(CGFloat(sender.tag) / 100, around: CGPoint(x: frame.midX, y: frame.midY))
    }
    @objc private func closePressed() { onClose?() }
    @objc private func closeAllPressed() { onCloseAll?() }
    @objc private func copyPressed() { onCopy?() }
    @objc private func savePressed() { onSave?() }
}

@MainActor
final class PinController {
    static let shared = PinController()

    private(set) var panels: [PinPanel] = []
    var onCopy: ((Screenshot) -> Void)?
    var onSave: ((Screenshot) -> Void)?

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepReachable() }
        }
    }

    var hasPins: Bool { !panels.isEmpty }

    /// A panel showing `shot` where it was captured. `show` is false in tests.
    @discardableResult
    func pin(_ shot: Screenshot, show: Bool = true) -> PinPanel {
        let view = PinView(image: shot.image, scale: shot.scale)
        let panel = PinPanel(contentRect: shot.rect, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        // Above normal windows, below the capture overlay.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.contentView = view
        panel.setFrame(shot.rect, display: false)
        panel.initialFirstResponder = view

        view.onClose = { [weak self, weak panel] in if let panel { self?.close(panel) } }
        view.onCloseAll = { [weak self] in self?.closeAll() }
        view.onCopy = { [weak self, weak view] in
            if let view { self?.onCopy?(PinController.shot(of: view)) }
        }
        view.onSave = { [weak self, weak view] in
            if let view { self?.onSave?(PinController.shot(of: view)) }
        }
        panels.append(panel)
        if show {
            panel.orderFrontRegardless()
            panel.makeFirstResponder(view)
        }
        return panel
    }

    private static func shot(of view: PinView) -> Screenshot {
        Screenshot(image: view.image, scale: view.scale, rect: view.window?.frame ?? .zero)
    }

    /// Drops the panel and, with it, the image.
    func close(_ panel: PinPanel) {
        panel.orderOut(nil)
        panel.contentView = nil
        panels.removeAll { $0 === panel }
    }

    func closeAll() { panels.forEach(close) }

    func keepReachable() {
        for panel in panels { (panel.contentView as? PinView)?.apply(panel.frame) }
    }
}
