//
//  TranslationPane.swift
//  What the text window adds for translation: the direction control and the
//  translation with its state. It translates by itself; there is no button
//  for that.
//

import AppKit

/// "Copy", which says so for a moment after a press.
final class CopyButton: NSButton {
    private var presses = 0
    var confirmation: TimeInterval = 1.2

    func retitle() {
        presses += 1
        title = screenshotText("复制", "Copy")
    }

    func confirm() {
        retitle()
        title = screenshotText("已复制", "Copied")
        let press = presses
        DispatchQueue.main.asyncAfter(deadline: .now() + confirmation) { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.presses == press { self.retitle() }
            }
        }
    }
}

@MainActor
final class TranslationPane: NSObject {
    let direction = NSSegmentedControl()
    let heading = NSTextField(labelWithString: "")
    let copyButton = CopyButton()
    let scroll = NSTextView.scrollableTextView()
    var textView: NSTextView { scroll.documentView as! NSTextView }
    let status = NSTextField(wrappingLabelWithString: "")
    /// Download, or Try again, depending on the state.
    let actionButton = NSButton()
    let flow: TranslationFlow
    /// Where Copy writes: the text window's clipboard.
    var pasteboard: () -> NSPasteboard = { .general }
    /// The text to translate, as it is now.
    var source: () -> [TextParagraph] = { [] }
    /// An input method has text that is not committed yet.
    var composing: () -> Bool = { false }
    /// How long after the last edit a translation starts.
    var delay: TimeInterval = 0.8
    /// The status, a button or the text's frame may need to move.
    var onLayout: (() -> Void)?

    /// Set once the direction has been picked by hand for this text.
    private var picked: TranslationDirection?
    /// What was last asked for, so that nothing is asked twice.
    private var asked: [String]?
    /// The last complete translation, shown dimmed while the next one runs.
    private var shown = ""
    private var edit: DispatchWorkItem?

    var views: [NSView] { [direction, heading, copyButton, scroll, status, actionButton] }

    init(backend: TranslationBackend?) {
        flow = TranslationFlow(backend: backend)
        super.init()
        direction.segmentCount = 2
        direction.trackingMode = .selectOne
        direction.target = self
        direction.action = #selector(directionPicked)
        for button in [actionButton, copyButton] {
            button.bezelStyle = .rounded
            button.target = self
        }
        actionButton.action = #selector(actionPressed)
        copyButton.action = #selector(copyPressed)
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        scroll.borderType = .bezelBorder
        textView.isRichText = false
        textView.isEditable = false
        textView.font = .systemFont(ofSize: 14)
        textView.textColor = .textColor
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.alignment = .center
        status.maximumNumberOfLines = 3
        flow.onChange = { [weak self] in self?.update() }
    }

    func retitle() {
        direction.setLabel(screenshotText("译成英文", "To English"), forSegment: 0)
        direction.setLabel(screenshotText("译成中文", "To Chinese"), forSegment: 1)
        heading.stringValue = screenshotText("译文", "Translation")
        copyButton.retitle()
    }

    /// For a new capture: nothing shown and the direction automatic again.
    func reset() {
        stop()
        picked = nil
        asked = nil
        shown = ""
        flow.reset()
        direction.selectedSegment = -1
        update()
    }

    /// Drops a pending edit and whatever is running.
    func stop() {
        edit?.cancel()
        edit = nil
        flow.cancel()
    }

    /// While the text is still being recognised.
    func setWaiting(_ waiting: Bool) {
        direction.isEnabled = !waiting
    }

    /// Translates the text as it is now.
    func start() {
        edit?.cancel()
        edit = nil
        setWaiting(false)
        let paragraphs = source()
        asked = Self.essence(paragraphs)
        flow.start(paragraphs, direction: picked)
        if !paragraphs.isEmpty { direction.selectedSegment = flow.direction == .toEnglish ? 0 : 1 }
    }

    /// The original was typed in; translate once it has been left alone.
    func originalChanged() {
        edit?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.composing() { return self.originalChanged() }
                self.edit = nil
                if Self.essence(self.source()) != self.asked { self.start() }
            }
        }
        edit = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// The words, without regard to spacing.
    private static func essence(_ paragraphs: [TextParagraph]) -> [String] {
        paragraphs.map { $0.text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    }

    @objc func directionPicked() {
        let choice: TranslationDirection = direction.selectedSegment == 0 ? .toEnglish : .toChinese
        picked = choice
        // The same button again with nothing new is not a request.
        let over = flow.state == .failed || flow.state == .cancelled
        if choice == flow.direction, !over, Self.essence(source()) == asked { return }
        start()
    }

    @objc func actionPressed() {
        switch flow.state {
        case .needsDownload, .downloadFailed: flow.download()
        default: start()
        }
    }

    @objc func copyPressed() {
        guard !textView.string.isEmpty else { return }
        let board = pasteboard()
        board.clearContents()
        board.setString(textView.string, forType: .string)
        copyButton.confirm()
    }

    static func message(_ state: TranslationState) -> String {
        switch state {
        case .idle: return ""
        case .noText: return screenshotText("没有可翻译的文字。", "There is no text to translate.")
        case .checking: return screenshotText("正在准备翻译…", "Getting ready to translate…")
        case .needsDownload:
            return screenshotText("尚未安装翻译语言。点“下载语言”后，系统会询问是否下载。",
                                  "The translation languages are not installed. Press Download and macOS will ask first.")
        case .downloading: return screenshotText("正在等待语言下载…", "Waiting for the language download…")
        case .downloadFailed:
            return screenshotText("语言未下载（已拒绝、下载失败或尚未完成）。",
                                  "Languages not downloaded (declined, failed or not finished).")
        case .unsupportedSystem:
            return screenshotText("翻译需要 macOS 15 或更高版本。其他功能不受影响。",
                                  "Translation needs macOS 15 or later. Everything else still works.")
        case .unsupportedMac:
            return screenshotText("这台 Mac 不支持中英文本机翻译。其他功能不受影响。",
                                  "This Mac cannot translate Chinese and English on device. Everything else still works.")
        case .tooLong: return screenshotText("文字太长，请删减原文。", "The text is too long. Please shorten the original.")
        case .translating(let done, let total):
            return screenshotText("正在翻译…", "Translating…") + " \(done)/\(total)"
        case .finished(let failed):
            return failed == 0 ? "" : screenshotText("有 \(failed) 段未能翻译，已用 ⚠︎ 标出。",
                                                     "Paragraphs not translated: \(failed). They are marked ⚠︎.")
        case .failed: return screenshotText("翻译失败。这台 Mac 可能不支持本机翻译。",
                                            "Translation failed. This Mac may not support on-device translation.")
        case .cancelled: return screenshotText("已取消翻译。", "Translation cancelled.")
        }
    }

    static func message(_ note: TranslationNote, _ direction: TranslationDirection) -> String {
        switch (note, direction) {
        case (.nothingToTranslate, _):
            return screenshotText("只有链接、数字或代码，不需要翻译。",
                                  "Only links, numbers or code: nothing to translate.")
        case (.alreadyTarget, .toEnglish):
            return screenshotText("原文已经是英文。要译成中文，请点上方的“译成中文”。",
                                  "This is already English. For Chinese, click “To Chinese” above.")
        case (.alreadyTarget, .toChinese):
            return screenshotText("原文已经是中文。要译成英文，请点上方的“译成英文”。",
                                  "This is already Chinese. For English, click “To English” above.")
        }
    }

    private func update() {
        let state = flow.state
        var text = flow.output(mark: screenshotText("[未翻译]", "[Not translated]"))
        let stale = state.isBusy && !shown.isEmpty
        if stale {
            text = shown
        } else if !state.isBusy {
            shown = text
        }
        if textView.string != text { textView.string = text }
        textView.textColor = stale ? .tertiaryLabelColor : .textColor

        status.stringValue = flow.note.map { Self.message($0, flow.direction) } ?? Self.message(state)
        switch state {
        case .failed, .downloadFailed, .unsupportedMac, .unsupportedSystem: status.textColor = .systemRed
        default: status.textColor = .secondaryLabelColor
        }
        var button: String?
        switch state {
        case .needsDownload: button = screenshotText("下载语言…", "Download…")
        case .failed, .downloadFailed: button = screenshotText("重试", "Try again")
        case .finished(let failed) where failed > 0: button = screenshotText("重试", "Try again")
        default: break
        }
        actionButton.title = button ?? ""
        actionButton.isHidden = button == nil
        copyButton.isEnabled = !state.isBusy && !text.isEmpty
        onLayout?()
    }
}
