//
//  TextWindow.swift
//  The one window that shows recognised text: progress, then the text, editable.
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
final class TextWindow: NSObject, NSWindowDelegate {
    static let shared = TextWindow()

    private(set) var window: TextPanelWindow?
    private(set) var textView = NSTextView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let copyButton = NSButton()
    private let saveButton = NSButton()
    /// Where Copy all writes (replaced in tests).
    var pasteboard = NSPasteboard.general

    private var request: VNRecognizeTextRequest?
    private var tiled: TextCancel?
    private let stopButton = NSButton()
    private var generation = 0
    private var onSave: (() -> Void)?

    /// Shows the window and reads `image`, replacing any earlier recognition.
    /// `save` keeps the capture reachable if this fails. A `tall` image is read
    /// in tiles, with progress.
    func recognize(_ image: CGImage, tall: Bool = false, save: @escaping () -> Void, show: Bool = true) {
        cancel()
        let window = window ?? make()
        self.window = window
        window.title = screenshotText("文字识别", "Text recognition")
        copyButton.title = screenshotText("全部复制", "Copy all")
        saveButton.title = screenshotText("保存图片…", "Save image…")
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
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try TextRecognizer.text(in: image, using: request) }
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
                try TextRecognizer.tallText(in: image, cancel: token) { done, total in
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

    private func finish(_ result: Result<String, Error>, generation: Int) {
        guard generation == self.generation else { return }
        request = nil
        tiled = nil
        stopButton.isHidden = true
        spinner.stopAnimation(nil)
        switch result {
        case .success(let text) where !text.isEmpty:
            status.stringValue = ""
            textView.string = text
            textView.isEditable = true
            copyButton.isEnabled = true
            window?.makeFirstResponder(textView)
        case .success:
            status.stringValue = screenshotText("未找到文字。", "No text found.")
            saveButton.isHidden = false
        case .failure(let error):
            status.stringValue = screenshotText("识别失败：", "Recognition failed: ")
                + (error is TextRecognizer.Failure
                   ? screenshotText("此系统不支持中文或英文识别。", "This macOS cannot read Chinese or English.")
                   : error.localizedDescription)
            status.textColor = .systemRed
            saveButton.isHidden = false
        }
    }

    var statusText: String { status.stringValue }

    private func cancel() {
        generation += 1
        request?.cancel()
        request = nil
        tiled?.cancel()
        tiled = nil
    }

    func windowWillClose(_ notification: Notification) {
        cancel()
        spinner.stopAnimation(nil)
        textView.string = ""
        onSave = nil
    }

    private func make() -> TextPanelWindow {
        let window = TextPanelWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 300),
                                     styleMask: [.titled, .closable, .resizable],
                                     backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = CGSize(width: 320, height: 200)
        let content = window.contentView!

        let scroll = NSTextView.scrollableTextView()
        scroll.frame = CGRect(x: 12, y: 48, width: 396, height: 240)
        scroll.autoresizingMask = [.width, .height]
        scroll.borderType = .bezelBorder
        textView = scroll.documentView as! NSTextView
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .systemFont(ofSize: 14)
        content.addSubview(scroll)

        status.frame = CGRect(x: 44, y: 130, width: 332, height: 60)
        status.alignment = .center
        status.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        content.addSubview(status)
        spinner.style = .spinning
        spinner.isDisplayedWhenStopped = false
        spinner.frame = CGRect(x: 200, y: 196, width: 20, height: 20)
        spinner.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        content.addSubview(spinner)

        for button in [copyButton, saveButton] {
            button.bezelStyle = .rounded
            button.target = self
            content.addSubview(button)
        }
        copyButton.action = #selector(copyAll)
        copyButton.frame = CGRect(x: 296, y: 9, width: 116, height: 32)
        copyButton.autoresizingMask = [.minXMargin]
        saveButton.action = #selector(saveImage)
        saveButton.frame = CGRect(x: 8, y: 9, width: 140, height: 32)
        stopButton.bezelStyle = .rounded
        stopButton.target = self
        stopButton.action = #selector(stopPressed)
        stopButton.frame = saveButton.frame
        content.addSubview(stopButton)
        window.center()
        return window
    }

    @objc func copyAll() {
        pasteboard.clearContents()
        pasteboard.setString(textView.string, forType: .string)
    }

    /// Closing the window is what cancels.
    @objc private func stopPressed() { window?.performClose(nil) }

    @objc private func saveImage() { onSave?() }
}
