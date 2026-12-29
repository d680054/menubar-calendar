//
//  TextWindow.swift
//  The one window that shows recognised text: progress, then the text, editable.
//  For translation it grows a second half (TranslationPane). Both look alike:
//  a control at the top, then a heading with Copy above each text.
//

import AppKit
@preconcurrency import Vision

/// ⌘W, ⌘C and ⌘A work even though the app has no Dock icon or menu bar.
final class TextPanelWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "w": performClose(nil); return true
            case "c": if let text = firstResponder as? NSText { text.copy(nil); return true }
            case "a": if let text = firstResponder as? NSText { text.selectAll(nil); return true }
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class TextWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {
    static let shared = TextWindow()

    private(set) var window: TextPanelWindow?
    private(set) var textView = NSTextView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let heading = NSTextField(labelWithString: "")
    private(set) var copyButton = CopyButton()
    private let saveButton = NSButton()
    /// Where Copy writes (replaced in tests).
    var pasteboard = NSPasteboard.general

    private var request: VNRecognizeTextRequest?
    private var tiled: TextCancel?
    private let stopButton = NSButton()
    private var generation = 0
    private var onSave: (() -> Void)?
    /// Where the recognised lines were, for joining them into paragraphs.
    private var lines: [TextLine] = []
    private(set) var translating = false
    private(set) var translateButton = NSButton()
    private var scroll = NSScrollView()
    /// Reads one screenshot (replaced in tests).
    var read: @Sendable (CGImage, VNRecognizeTextRequest) throws -> [TextLine] = {
        try TextRecognizer.lines(in: $0, using: $1)
    }
    /// Replaced in tests with a fake.
    var makeBackend: (@escaping () -> NSView?) -> TranslationBackend? = SystemTranslation.backend
    private(set) lazy var pane: TranslationPane = {
        let pane = TranslationPane(backend: makeBackend { [weak self] in self?.window?.contentView })
        pane.pasteboard = { [weak self] in self?.pasteboard ?? .general }
        pane.source = { [weak self] in
            guard let self else { return [] }
            return ParagraphJoiner.paragraphs(of: self.textView.string, layout: self.lines)
        }
        pane.composing = { [weak self] in self?.textView.hasMarkedText() ?? false }
        pane.onLayout = { [weak self] in self?.layout() }
        return pane
    }()

    /// Shows the window and reads `image`, replacing any earlier recognition.
    /// `save` keeps the capture reachable if this fails. A `tall` image is read
    /// in tiles, with progress.
    func recognize(_ image: CGImage, tall: Bool = false, translate: Bool = false,
                   save: @escaping () -> Void, show: Bool = true) {
        cancel()
        let window = window ?? make()
        self.window = window
        lines = []
        setTranslating(translate)
        if translate {
            pane.reset()
            pane.setWaiting(true)
        }
        translateButton.title = screenshotText("翻译", "Translate")
        translateButton.isHidden = true
        saveButton.title = screenshotText("保存图片…", "Save image…")
        heading.stringValue = screenshotText("原文", "Original")
        copyButton.retitle()
        onSave = save
        textView.string = ""
        textView.isEditable = false
        copyButton.isEnabled = false
        saveButton.isHidden = true
        stopButton.title = screenshotText("取消识别", "Cancel")
        stopButton.isHidden = !tall
        status.stringValue = screenshotText("正在识别…", "Recognising…")
        status.textColor = .secondaryLabelColor
        spinner.startAnimation(nil)
        layout()
        if show {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }

        let current = generation
        if tall { return recognizeTall(image, generation: current) }
        let request: VNRecognizeTextRequest
        do { request = try TextRecognizer.request() }
        catch {
            finish(.failure(error), generation: current)
            return
        }
        self.request = request
        let read = read
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try read(image, request) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finish(result, generation: current) }
            }
        }
    }

    private func recognizeTall(_ image: CGImage, generation current: Int) {
        let token = TextCancel()
        tiled = token
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result {
                try TextRecognizer.tallLines(in: image, cancel: token) { done, total in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.show(done: done, of: total, generation: current) }
                    }
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finish(result, generation: current) }
            }
        }
    }

    private func show(done: Int, of total: Int, generation: Int) {
        guard generation == self.generation, tiled != nil else { return }
        status.stringValue = screenshotText("正在识别…", "Recognising…") + " \(done * 100 / max(total, 1))%"
    }

    private func finish(_ result: Result<[TextLine], Error>, generation: Int) {
        guard generation == self.generation else { return }
        request = nil
        tiled = nil
        stopButton.isHidden = true
        spinner.stopAnimation(nil)
        switch result {
        case .success(let found) where !found.isEmpty:
            lines = found
            status.stringValue = ""
            textView.string = TextLayout.text(found)
            textView.isEditable = true
            copyButton.isEnabled = true
            window?.makeFirstResponder(textView)
            if translating { pane.start() } else { translateButton.isHidden = false }
        case .success:
            status.stringValue = screenshotText("未找到文字。", "No text found.")
            saveButton.isHidden = false
            if translating { pane.start() }
        case .failure(let error):
            status.stringValue = screenshotText("识别失败：", "Recognition failed: ")
                + (error is TextRecognizer.Failure
                   ? screenshotText("此系统不支持中文或英文识别。", "This macOS cannot read Chinese or English.")
                   : error.localizedDescription)
            status.textColor = .systemRed
            saveButton.isHidden = false
        }
        layout()
    }

    var statusText: String { status.stringValue }

    private func cancel() {
        generation += 1
        request?.cancel()
        request = nil
        tiled?.cancel()
        tiled = nil
        if translating { pane.stop() }
    }

    func windowWillClose(_ notification: Notification) {
        cancel()
        spinner.stopAnimation(nil)
        textView.string = ""
        onSave = nil
        lines = []
        if translating { pane.reset() }
    }

    private func make() -> TextPanelWindow {
        let window = TextPanelWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 300),
                                     styleMask: [.titled, .closable, .resizable],
                                     backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = CGSize(width: 320, height: 200)
        let content = window.contentView!

        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .bezelBorder
        textView = scroll.documentView as! NSTextView
        self.scroll = scroll
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .systemFont(ofSize: 14)
        textView.textColor = .textColor
        textView.delegate = self
        content.addSubview(scroll)

        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        content.addSubview(heading)
        status.alignment = .center
        content.addSubview(status)
        spinner.style = .spinning
        spinner.isDisplayedWhenStopped = false
        content.addSubview(spinner)

        for button in [copyButton, saveButton, stopButton, translateButton] {
            button.bezelStyle = .rounded
            button.target = self
            content.addSubview(button)
        }
        copyButton.action = #selector(copyAll)
        saveButton.action = #selector(saveImage)
        stopButton.action = #selector(stopPressed)
        translateButton.action = #selector(translatePressed)
        content.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(contentResized),
                                               name: NSView.frameDidChangeNotification, object: content)
        window.center()
        return window
    }

    /// Text only, or the original above its translation.
    private func setTranslating(_ on: Bool) {
        guard let window, let content = window.contentView else { return }
        window.title = on ? screenshotText("翻译", "Translation") : screenshotText("文字识别", "Text recognition")
        if on {
            pane.retitle()
            pane.views.forEach { if $0.superview == nil { content.addSubview($0) } }
        }
        guard on != translating else { return }
        translating = on
        if !on { pane.views.forEach { $0.removeFromSuperview() } }
        window.contentMinSize = on ? CGSize(width: 360, height: 380) : CGSize(width: 320, height: 200)
        let size = on ? CGSize(width: 480, height: 540) : CGSize(width: 420, height: 300)
        // The top left corner stays put.
        let old = window.frame
        var frame = window.frameRect(forContentRect: CGRect(origin: .zero, size: size))
        frame.origin = CGPoint(x: old.minX, y: old.maxY - frame.height)
        window.setFrame(frame, display: true)
        layout()
    }

    @objc private func contentResized() { layout() }

    /// From the top: the control, then heading and Copy over each text. The
    /// two texts of a translation get the same height.
    private func layout() {
        guard let size = window?.contentView?.bounds.size else { return }
        let width = size.width, height = size.height
        // Buttons and boxes share their visible edges: 12 from either side.
        func place(_ view: NSView, _ visible: CGRect) { view.frame = view.frame(forAlignmentRect: visible) }
        func copyFrame(_ y: CGFloat) -> CGRect { CGRect(x: width - 96, y: y, width: 84, height: 30) }

        translateButton.frame = CGRect(x: (width - 120) / 2, y: height - 39, width: 120, height: 30)
        let row = height - 72
        place(heading, CGRect(x: 12, y: row + 6, width: width - 120, height: 18))
        place(copyButton, copyFrame(row))
        let each = translating ? ((height - 128) / 2).rounded(.down) : height - 88
        let box = CGRect(x: 12, y: row - 4 - each, width: width - 24, height: each)
        scroll.frame = box
        status.frame = CGRect(x: 24, y: box.midY - 22, width: width - 48, height: 40)
        spinner.frame = CGRect(x: width / 2 - 10, y: box.midY + 22, width: 20, height: 20)
        saveButton.frame = CGRect(x: width / 2 - 80, y: box.midY - 56, width: 160, height: 30)
        stopButton.frame = saveButton.frame
        guard translating else { return }

        pane.direction.frame = CGRect(x: (width - 240) / 2, y: height - 36, width: 240, height: 24)
        let second = box.minY - 36
        place(pane.heading, CGRect(x: 12, y: second + 6, width: width - 120, height: 18))
        place(pane.copyButton, copyFrame(second))
        // Progress and errors live inside the translation's area.
        let area = CGRect(x: 12, y: second - 4 - each, width: width - 24, height: each)
        let button = !pane.actionButton.isHidden, message = !pane.status.stringValue.isEmpty
        if pane.textView.string.isEmpty {
            pane.scroll.frame = area
            pane.status.frame = CGRect(x: area.minX + 12, y: area.midY - 24, width: area.width - 24, height: 48)
            place(pane.actionButton, CGRect(x: area.midX - 60, y: area.midY - 58, width: 120, height: 30))
        } else {
            let strip: CGFloat = button || message ? 36 : 0
            pane.scroll.frame = CGRect(x: area.minX, y: area.minY + strip,
                                       width: area.width, height: area.height - strip)
            pane.status.frame = CGRect(x: area.minX, y: area.minY,
                                       width: area.width - (button ? 124 : 0), height: 30)
            place(pane.actionButton, CGRect(x: area.maxX - 120, y: area.minY, width: 120, height: 30))
        }
    }

    func textDidChange(_ notification: Notification) {
        copyButton.isEnabled = !textView.string.isEmpty
        if translating { pane.originalChanged() }
    }

    /// The Translate button under recognised text.
    @objc func translatePressed() {
        guard window != nil, !translating else { return }
        setTranslating(true)
        translateButton.isHidden = true
        pane.reset()
        pane.start()
    }

    @objc func copyAll() {
        guard !textView.string.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.setString(textView.string, forType: .string)
        copyButton.confirm()
    }

    /// Closing the window is what cancels.
    @objc private func stopPressed() { window?.performClose(nil) }

    @objc private func saveImage() { onSave?() }
}
