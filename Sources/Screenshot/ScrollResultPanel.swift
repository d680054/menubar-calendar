//
//  ScrollResultPanel.swift
//  The small panel after a scrolling capture: a thumbnail, the size, and Copy,
//  Save, Preview, Text, Discard. It takes focus; closing it gives focus back.
//

import AppKit

/// Keys reach it only while it has focus. It does not activate the app.
final class ResultWindow: NSPanel {
    var onKey: ((ResultKey) -> Void)?
    /// True if the click only put the share menu away.
    var swallowsClick: (() -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, swallowsClick?() == true { return }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { true }

    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard !event.isARepeat, let key = ResultKey.from(
                characters: event.charactersIgnoringModifiers ?? "", keyCode: event.keyCode,
                command: flags.contains(.command), otherModifiers: !flags.subtracting(.command).isEmpty)
        else { return false }
        onKey?(key)
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handle(event) || super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !handle(event) { super.keyDown(with: event) }
    }

    /// Esc is handled above; this stops the panel closing itself.
    override func cancelOperation(_ sender: Any?) {}
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Icon above label, the pair centred in the button. AppKit's own "image
/// above" puts the icon against the top edge at this size.
private final class StackedButtonCell: NSButtonCell {
    /// The same for every icon, so the labels line up.
    private static let iconHeight: CGFloat = 18
    /// The icon box and the text line carry their own space between them.
    private static let gap: CGFloat = 0
    private static let labelHeight: CGFloat = 14

    private func top(in bounds: CGRect) -> CGFloat {
        ((bounds.height - Self.iconHeight - Self.gap - Self.labelHeight) / 2).rounded()
    }

    override func drawImage(_ image: NSImage, withFrame frame: NSRect, in view: NSView) {
        let size = image.size
        super.drawImage(image, withFrame: CGRect(
            x: (view.bounds.width - size.width) / 2,
            y: top(in: view.bounds) + (Self.iconHeight - size.height) / 2,
            width: size.width, height: size.height), in: view)
    }

    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in view: NSView) -> NSRect {
        super.drawTitle(title, withFrame: CGRect(
            x: 0, y: top(in: view.bounds) + Self.iconHeight + Self.gap,
            width: view.bounds.width, height: Self.labelHeight), in: view)
    }
}

private final class StackedButton: NSButton {
    override class var cellClass: AnyClass? {
        get { StackedButtonCell.self }
        set {}
    }
}

@MainActor
final class ScrollResultPanel: NSObject, NSWindowDelegate, ResultEffects {
    static let size = CGSize(width: 340, height: 508)
    private static let thumbWidth: CGFloat = 301

    var onDelivered: ((URL?) -> Void)?
    var onSignal: (() -> Void)?
    var onRemember: (() -> Void)?
    var onClose: (() -> Void)?

    private(set) var flow: ResultFlow!
    private(set) var asking = false

    private let shot: Screenshot
    private let note: String?
    private let output: OutputService
    private let previous: NSRunningApplication?
    let window: ResultWindow
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let sizeLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private let scroll = NSScrollView(frame: CGRect(x: 12, y: 70, width: 316, height: 360))
    private var buttons: [(ResultButton, NSButton)] = []
    private(set) var sharing: ShareSheet?

    init(shot: Screenshot, screenFrame: CGRect, note: String?, output: OutputService) {
        self.shot = shot
        self.note = note
        self.output = output
        // Taken before we become active.
        let front = NSWorkspace.shared.frontmostApplication
        previous = front == NSRunningApplication.current ? nil : front
        window = ResultWindow(contentRect: CGRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        super.init()
        flow = ResultFlow(effects: self)
        build()
        place(on: screenFrame)
    }

    private func build() {
        window.title = screenshotText("滚动截图", "Scrolling capture")
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.swallowsClick = { [weak self] in
            guard let sharing = self?.sharing else { return false }
            sharing.close()
            return true
        }
        window.onKey = { [weak self] key in
            // Esc puts the share menu away, not the panel.
            if let sharing = self?.sharing {
                if key == .close { sharing.close() }
                return
            }
            self?.flow.press(key)
        }
        let content = window.contentView!

        messageLabel.frame = CGRect(x: 12, y: 456, width: 316, height: 46)
        messageLabel.alignment = .center
        messageLabel.font = .systemFont(ofSize: 12)
        sizeLabel.frame = CGRect(x: 12, y: 434, width: 316, height: 17)
        sizeLabel.alignment = .center
        sizeLabel.stringValue = "\(shot.image.width) × \(shot.image.height) " + screenshotText("像素", "px")
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.frame = CGRect(x: 308, y: 434, width: 16, height: 16)

        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.documentView = FlippedView(frame: CGRect(x: 0, y: 0, width: Self.thumbWidth, height: 0))
        [messageLabel, sizeLabel, spinner, scroll].forEach { content.addSubview($0) }

        let kinds: [(ResultButton, String, String, String)] = [
            (.copy, "doc.on.doc", "复制", "⌘C"),
            (.save, "square.and.arrow.down", "保存", "⌘S"),
            (.share, "square.and.arrow.up", "分享", ""),
            (.preview, "macwindow", "预览", "P"),
            (.text, "text.viewfinder", "识别文字", "O"),
            (.discard, "trash", "丢弃", "")
        ]
        for (i, (kind, symbol, zh, key)) in kinds.enumerated() {
            let button = StackedButton()
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: zh)
            button.imagePosition = .imageAbove
            button.bezelStyle = .regularSquare
            button.font = .systemFont(ofSize: 11)
            button.refusesFirstResponder = true
            button.target = self
            button.action = #selector(pressed(_:))
            button.tag = i
            button.toolTip = key.isEmpty ? nil : key
            button.frame = CGRect(x: 12 + CGFloat(i) * 53.2, y: 12, width: 50, height: 48)
            content.addSubview(button)
            buttons.append((kind, button))
        }
        refresh()
        loadThumbnail()
    }

    /// At the right of the captured display, clear of the text window.
    private func place(on screenFrame: CGRect) {
        let screen = NSScreen.screens.first { $0.frame == screenFrame } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let size = window.frame.size
        window.setFrameOrigin(CGPoint(x: visible.maxX - size.width - 24,
                                      y: max(visible.minY, visible.midY - size.height / 2)))
    }

    private func loadThumbnail() {
        let image = shot.image
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let slices = Thumbnail.slices(image, wanted: Int(Self.wantedPixels))
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.showThumbnail(slices) }
            }
        }
    }

    private nonisolated static let wantedPixels: CGFloat = 602

    /// Fitted to the width of the scrolling view.
    func showThumbnail(_ slices: [CGImage]) {
        guard let document = scroll.documentView, let first = slices.first else { return }
        let width = scroll.contentSize.width
        let points = width / CGFloat(first.width)
        var y: CGFloat = 0
        for slice in slices {
            let height = CGFloat(slice.height) * points
            let view = NSImageView(frame: CGRect(x: 0, y: y, width: width, height: height))
            view.imageScaling = .scaleAxesIndependently
            view.image = NSImage(cgImage: slice, size: view.frame.size)
            document.addSubview(view)
            y += height
        }
        document.frame = CGRect(x: 0, y: 0, width: width, height: y)
        document.scroll(.zero)
    }

    func show() {
        takeFocus()
    }

    @objc private func pressed(_ sender: NSButton) { flow.press(buttons[sender.tag].0) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        flow.requestClose()
        return false
    }

    // MARK: ResultEffects

    var format: ImageFormat { ScreenshotSettings.shared.format }

    func encode(_ format: ImageFormat, done: @escaping @MainActor (Data?) -> Void) {
        let image = shot.image, scale = shot.scale
        DispatchQueue.global(qos: .userInitiated).async {
            let data = ImageExport.data(image, format: format, scale: scale)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(data) } }
        }
    }

    func copy(_ data: Data) -> Bool { output.put(data) }

    func save(_ data: Data, format: ImageFormat, done: @escaping @MainActor (URL?) -> Void) {
        output.write(data, format: format) { url in
            MainActor.assumeIsolated { done(url) }
        }
    }

    func openInPreview(_ data: Data, format: ImageFormat, done: @escaping @MainActor (Error?) -> Void) {
        output.openInPreview(data, format: format) { error in
            MainActor.assumeIsolated { done(error) }
        }
    }

    func recognizeText() {
        let shot = self.shot, output = self.output
        // "Save image…" after a failure works even once the panel is gone.
        TextWindow.shared.recognize(shot.image, tall: true) {
            let format = ScreenshotSettings.shared.format
            DispatchQueue.global(qos: .userInitiated).async {
                let data = ImageExport.data(shot.image, format: format, scale: shot.scale)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { output.write(data, format: format) { _ in } }
                }
            }
        }
    }

    func share(_ data: Data, format: ImageFormat, chose: @escaping @MainActor (Bool) -> Void,
               done: @escaping @MainActor (ShareResult) -> Void) {
        do {
            let sheet = try output.shareSheet(data, format: format)
            sheet.onChoice = { [weak self] chosen in
                self?.sharing = nil
                chose(chosen)
            }
            sheet.onResult = { result in done(result) }
            sharing = sheet
            sheet.show(at: buttons.first { $0.0 == .share }!.1)
        } catch {
            chose(false)
            done(.failed(error.localizedDescription))
        }
    }

    func confirmDiscard() -> Bool {
        asking = true
        defer { asking = false }
        let front = NSWorkspace.shared.frontmostApplication
        let discard = OutputService.confirmDiscard()
        // The question made us active: hand that back.
        if front != NSRunningApplication.current { front?.activate() }
        if !discard { window.makeKeyAndOrderFront(nil) }
        return discard
    }

    func delivered(file: URL?) { onDelivered?(file) }
    func signal() { onSignal?() }
    func remember() { onRemember?() }

    func close(restoreFocus: Bool) {
        sharing?.close()
        window.orderOut(nil)
        if restoreFocus { previous?.activate() }
        onClose?()
    }

    /// Key without activating the app: macOS may refuse to activate us here,
    /// and the earlier app gets the keys back by itself when the panel goes.
    func takeFocus() {
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func refresh() {
        guard let flow else { return }
        let status: String?
        switch (flow.work, flow.message) {
        case (.copying, _): status = screenshotText("正在复制…", "Copying…")
        case (.saving, _): status = screenshotText("正在保存…", "Saving…")
        case (.sharing, _): status = nil
        case (nil, .shareFailed(let detail)):
            status = screenshotText("分享失败，请用「保存」。", "Could not share. Use Save instead. ") + detail
        case (.opening, _): status = screenshotText("正在打开预览…", "Opening in Preview…")
        case (nil, .copyTooLarge):
            status = screenshotText("图片太大，无法复制。请用「保存」。", "Too large to copy. Use Save instead.")
        case (nil, .copyFailed):
            status = screenshotText("复制失败，请用「保存」。", "Copy failed. Use Save instead.")
        case (nil, .encodeFailed(let failed)):
            let other = failed == .png ? "JPG" : "PNG"
            status = screenshotText("无法生成 \(failed.rawValue.uppercased())，「保存」将改用 \(other)。",
                                    "Could not make a \(failed.rawValue.uppercased()). Save now writes \(other).")
        case (nil, .previewFailed(let detail)):
            status = screenshotText("无法在预览中打开：", "Could not open in Preview: ") + detail
        case (nil, nil): status = nil
        }
        messageLabel.stringValue = status ?? note ?? ""
        messageLabel.textColor = status == nil && note != nil || flow.message != nil ? .systemRed : .labelColor
        flow.work == nil ? spinner.stopAnimation(nil) : spinner.startAnimation(nil)
        for (kind, button) in buttons {
            button.isEnabled = flow.work == nil
            switch kind {
            case .copy: button.title = screenshotText("复制", "Copy")
            case .save:
                let other = flow.saveFormat != ScreenshotSettings.shared.format
                button.title = other ? screenshotText("存 ", "As ") + flow.saveFormat.rawValue.uppercased()
                    : screenshotText("保存", "Save")
            case .share: button.title = screenshotText("分享", "Share")
            case .preview: button.title = screenshotText("预览", "Preview")
            case .text: button.title = screenshotText("识别文字", "Text")
            case .discard: button.title = screenshotText("丢弃", "Discard")
            }
        }
    }
}
