//
//  CaptureToolbar.swift
//  Drawing tools, undo, cancel, save and copy, shown under a selection.
//

import AppKit

private final class ToolbarButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class CaptureToolbar: NSView {
    var onTool: ((MarkTool) -> Void)?
    var onUndo: (() -> Void)?
    var onCancel: (() -> Void)?
    var onSave: (() -> Void)?
    var onCopy: (() -> Void)?
    var onRecognize: (() -> Void)?
    var onTranslate: (() -> Void)?
    var onPreview: (() -> Void)?
    var onScroll: (() -> Void)?
    private var scroll: NSButton!

    private static let step: CGFloat = 34
    private var tools: [(MarkTool, NSButton)] = []
    private var undo: NSButton!

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 40))
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerRadius = 20

        var x: CGFloat = 10
        func add(_ symbol: String, _ zh: String, _ en: String, _ action: Selector) -> NSButton {
            let button = ToolbarButton(frame: CGRect(x: x, y: 3, width: Self.step, height: 34))
            let name = screenshotText(zh, en)
            button.image = symbol.isEmpty ? Self.textIcon(name)
                : NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .regular))
            button.imagePosition = .imageOnly
            button.isBordered = false
            button.contentTintColor = .black
            button.toolTip = name
            button.refusesFirstResponder = true
            button.target = self
            button.action = action
            addSubview(button)
            x += Self.step
            return button
        }
        func divider() {
            let line = NSView(frame: CGRect(x: x + 4, y: 11, width: 1, height: 18))
            line.wantsLayer = true
            line.layer?.backgroundColor = NSColor.lightGray.cgColor
            addSubview(line)
            x += 9
        }

        let items: [(MarkTool, String, String, String)] = [
            (.rectangle, "rectangle", "矩形 (1)", "Rectangle (1)"),
            (.ellipse, "circle", "椭圆 (2)", "Ellipse (2)"),
            (.line, "line.diagonal", "直线 (3)", "Line (3)"),
            (.arrow, "arrow.up.right", "箭头 (4)", "Arrow (4)"),
            (.pencil, "pencil", "画笔 (5)", "Pencil (5)"),
            (.pixelate, "squareshape.split.3x3", "马赛克 (6)", "Pixelate (6)"),
            (.cover, "rectangle.fill", "实心遮盖 (0)", "Solid cover (0)"),
            // Drawn as a word: see `textIcon`. The name is English in both languages.
            (.text, "", "Text", "Text"),
            (.number, "1.circle", "序号 (8)", "Numbered marker (8)"),
            (.highlight, "rectangle.inset.filled", "高亮 (9)", "Highlight (9)")
        ]
        for item in items {
            tools.append((item.0, add(item.1, item.2, item.3, #selector(toolPressed(_:)))))
        }
        divider()
        undo = add("arrow.uturn.backward", "撤销 (⌘Z)", "Undo (⌘Z)", #selector(undoPressed))
        divider()
        add("xmark", "取消", "Cancel", #selector(cancelPressed)).contentTintColor = .systemRed
        _ = add("text.viewfinder", "识别文字 (O)", "Recognise text (O)", #selector(recognizePressed))
        // Not a `translate` symbol: those are localised and draw Chinese.
        _ = add("globe", "翻译 (L)", "Translate (L)", #selector(translatePressed))
        _ = add("macwindow", "用预览打开 (P)", "Open in Preview (P)", #selector(previewPressed))
        scroll = add("arrow.up.and.down.square", "滚动截图 (S)", "Scrolling capture (S)", #selector(scrollPressed))
        _ = add("square.and.arrow.down", "保存 (⌘S)", "Save (⌘S)", #selector(savePressed))
        _ = add("doc.on.doc", "复制 (回车)", "Copy (Return)", #selector(copyPressed))
        setFrameSize(CGSize(width: x + 10, height: 40))
    }

    /// The word "Text" as a template image, so it tints like the symbols. The
    /// `textformat` symbols are localised: the bundle is zh_CN, so they draw 格式.
    private static func textIcon(_ name: String) -> NSImage {
        let word = NSAttributedString(string: "Text", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.black
        ])
        let size = word.size()
        let image = NSImage(size: CGSize(width: ceil(size.width), height: ceil(size.height)),
                            flipped: false) { rect in
            word.draw(at: rect.origin)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = name
        return image
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(active: MarkTool, canUndo: Bool, canScroll: Bool = true) {
        scroll.isEnabled = canScroll
        scroll.toolTip = canScroll ? screenshotText("滚动截图 (S)", "Scrolling capture (S)")
            : screenshotText("已有标注时不能滚动截图", "Scrolling capture is not available once you have drawn")
        for (tool, button) in tools {
            button.contentTintColor = tool == active ? .systemBlue : .black
        }
        undo.isEnabled = canUndo
    }

    /// Horizontal centre of a tool's button, in toolbar coordinates.
    func buttonMidX(_ tool: MarkTool) -> CGFloat {
        tools.first { $0.0 == tool }?.1.frame.midX ?? bounds.midX
    }

    // Clicks between the buttons must not start a new selection underneath.
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    @objc private func toolPressed(_ sender: NSButton) {
        if let item = tools.first(where: { $0.1 === sender }) { onTool?(item.0) }
    }
    @objc private func undoPressed() { onUndo?() }
    @objc private func cancelPressed() { onCancel?() }
    @objc private func savePressed() { onSave?() }
    @objc private func copyPressed() { onCopy?() }
    @objc private func recognizePressed() { onRecognize?() }
    @objc private func translatePressed() { onTranslate?() }
    @objc private func previewPressed() { onPreview?() }
    @objc private func scrollPressed() { onScroll?() }
}

/// The round button by the selection's top right corner.
final class PinButton: NSButton {
    var onPress: (() -> Void)?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerRadius = 17
        let name = screenshotText("钉在屏幕上 (T)", "Pin to screen (T)")
        image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: name)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .regular))
        imagePosition = .imageOnly
        isBordered = false
        contentTintColor = .black
        toolTip = name
        refusesFirstResponder = true
        target = self
        action = #selector(pressed)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func pressed() { onPress?() }
}
