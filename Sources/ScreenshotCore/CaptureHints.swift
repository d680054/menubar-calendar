//
//  CaptureHints.swift
//  The capture screen's buttons and their keys, in one list, and when the hint
//  for a button is showing. (macOS shows no tooltips for a window of an app
//  that is not active, so the hints are our own.)
//

import Foundation

/// Every button of the capture screen. The keyboard handling and the hints both
/// read the keys from here.
enum CaptureCommand: Equatable {
    case tool(MarkTool)
    case undo, cancel, recognize, translate, preview, scroll, share, save, copy, pin, ratioLock

    enum Key: Equatable {
        /// A key on its own.
        case plain(String)
        case command(String)
        case escape
        /// Return, Enter or Space.
        case enter
    }

    /// In the toolbar's order, then the two buttons outside it.
    static let all: [CaptureCommand] = [
        .tool(.rectangle), .tool(.ellipse), .tool(.line), .tool(.arrow), .tool(.pencil),
        .tool(.pixelate), .tool(.cover), .tool(.text), .tool(.number), .tool(.highlight),
        .undo, .cancel, .recognize, .translate, .preview, .scroll, .share, .save, .copy, .pin, .ratioLock
    ]

    var key: Key? {
        switch self {
        case .tool(.rectangle): return .plain("1")
        case .tool(.ellipse): return .plain("2")
        case .tool(.line): return .plain("3")
        case .tool(.arrow): return .plain("4")
        case .tool(.pencil): return .plain("5")
        case .tool(.pixelate): return .plain("6")
        case .tool(.text): return .plain("7")
        case .tool(.number): return .plain("8")
        case .tool(.highlight): return .plain("9")
        case .tool(.cover): return .plain("0")
        case .tool(.select): return .plain("`")
        case .undo: return .command("z")
        case .cancel: return .escape
        case .recognize: return .plain("o")
        case .translate: return .plain("l")
        case .preview: return .plain("p")
        case .scroll: return .plain("s")
        case .save: return .command("s")
        case .copy: return .enter
        case .pin: return .plain("t")
        case .share, .ratioLock: return nil
        }
    }

    var keyLabel: String? {
        switch key {
        case .plain(let character): return character.uppercased()
        case .command(let character): return "⌘" + character.uppercased()
        case .escape: return "Esc"
        case .enter: return "↩"
        case nil: return nil
        }
    }

    /// The command a key on its own stands for.
    static func plain(_ character: String) -> CaptureCommand? {
        (all + [.tool(.select)]).first { $0.key == .plain(character) }
    }

    /// `locked`: for the ratio lock, whether it is on.
    func name(chinese: Bool, locked: Bool = false) -> String {
        let pair: (String, String)
        switch self {
        case .tool(.select): pair = ("选择", "Select")
        case .tool(.rectangle): pair = ("矩形", "Rectangle")
        case .tool(.ellipse): pair = ("椭圆", "Ellipse")
        case .tool(.line): pair = ("直线", "Line")
        case .tool(.arrow): pair = ("箭头", "Arrow")
        case .tool(.pencil): pair = ("画笔", "Pencil")
        case .tool(.pixelate): pair = ("马赛克", "Pixelate")
        case .tool(.cover): pair = ("实心遮盖", "Solid cover")
        // English in both languages, like the button.
        case .tool(.text): pair = ("Text", "Text")
        case .tool(.number): pair = ("序号", "Numbered marker")
        case .tool(.highlight): pair = ("高亮", "Highlight")
        case .undo: pair = ("撤销", "Undo")
        case .cancel: pair = ("取消", "Cancel")
        case .recognize: pair = ("识别文字", "Recognise text")
        case .translate: pair = ("翻译", "Translate")
        case .preview: pair = ("用预览打开", "Open in Preview")
        case .scroll: pair = ("滚动截图", "Scrolling capture")
        case .share: pair = ("分享", "Share")
        case .save: pair = ("保存", "Save")
        case .copy: pair = ("复制", "Copy")
        case .pin: pair = ("钉在屏幕上", "Pin to screen")
        case .ratioLock: pair = locked ? ("取消锁定比例", "Unlock aspect ratio") : ("锁定比例", "Lock aspect ratio")
        }
        return chinese ? pair.0 : pair.1
    }

    /// The hint: name and key, and why the button does nothing just now.
    func hint(chinese: Bool, locked: Bool = false, disabled: Bool = false) -> String {
        var text = name(chinese: chinese, locked: locked)
        if let keyLabel { text += " (\(keyLabel))" }
        guard disabled, let reason = disabledReason(chinese: chinese) else { return text }
        return text + (chinese ? "：" : ": ") + reason
    }

    private func disabledReason(chinese: Bool) -> String? {
        switch self {
        case .undo: return chinese ? "还没有可撤销的内容" : "nothing to undo yet"
        case .scroll: return chinese ? "已有标注时不可用" : "not available once you have drawn"
        default: return nil
        }
    }
}

/// When a hint shows: after a moment over a button, at once on moving to the
/// next, never again over a button that was just used until the pointer has
/// left it.
struct HintTimer<ID: Equatable> {
    var delay: TimeInterval = 0.3
    /// How soon another button must follow for its hint to show at once.
    var grace: TimeInterval = 0.3

    private(set) var shown: ID?
    /// When `tick` should be called, if a hint is waiting.
    private(set) var deadline: TimeInterval?
    private var hovering: ID?
    private var lastSeen = -TimeInterval.infinity

    mutating func pointer(over id: ID?, at now: TimeInterval) {
        guard id != hovering else { return }
        hovering = id
        if shown != nil { lastSeen = now }
        shown = nil
        deadline = nil
        guard let id else { return }
        if now - lastSeen <= grace { shown = id } else { deadline = now + delay }
    }

    mutating func tick(at now: TimeInterval) {
        guard let due = deadline, now >= due else { return }
        deadline = nil
        shown = hovering
    }

    /// A click, a key or the end of the capture.
    mutating func dismiss() {
        shown = nil
        deadline = nil
        lastSeen = -.infinity
    }
}
