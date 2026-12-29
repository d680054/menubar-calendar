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
    var onShare: (() -> Void)?
    private var scroll: NSButton!

    private static let step: CGFloat = 34
    private var tools: [(MarkTool, NSButton)] = []
    private var buttons: [(CaptureCommand, NSButton)] = []
    private var undo: NSButton!

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 40))
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerRadius = 20

        var x: CGFloat = 10
        func add(_ command: CaptureCommand, _ symbol: String, _ action: Selector) -> NSButton {
            let button = ToolbarButton(frame: CGRect(x: x, y: 3, width: Self.step, height: 34))
            let name = command.name(chinese: screenshotText("zh", "en") == "zh")
            button.image = symbol.isEmpty ? Self.textIcon(name)
                : NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .regular))
            button.imagePosition = .imageOnly
            button.isBordered = false
            button.contentTintColor = .black
            button.setAccessibilityLabel(name)
            button.refusesFirstResponder = true
            button.target = self
            button.action = action
            addSubview(button)
            buttons.append((command, button))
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

        let items: [(MarkTool, String)] = [
            (.rectangle, "rectangle"), (.ellipse, "circle"), (.line, "line.diagonal"),
            (.arrow, "arrow.up.right"), (.pencil, "pencil"), (.pixelate, "squareshape.split.3x3"),
            (.cover, "rectangle.fill"),
            // Drawn as a word: see `textIcon`.
            (.text, ""), (.number, "1.circle"), (.highlight, "highlighter")
        ]
        for item in items {
            tools.append((item.0, add(.tool(item.0), item.1, #selector(toolPressed(_:)))))
        }
        divider()
        undo = add(.undo, "arrow.uturn.backward", #selector(undoPressed))
        divider()
        add(.cancel, "xmark", #selector(cancelPressed)).contentTintColor = .systemRed
        _ = add(.recognize, "text.viewfinder", #selector(recognizePressed))
        // Not a `translate` symbol: those are localised and draw Chinese.
        _ = add(.translate, "globe", #selector(translatePressed))
        _ = add(.preview, "macwindow", #selector(previewPressed))
        scroll = add(.scroll, "arrow.up.and.down.square", #selector(scrollPressed))
        _ = add(.share, "square.and.arrow.up", #selector(sharePressed))
        _ = add(.save, "square.and.arrow.down", #selector(savePressed))
        _ = add(.copy, "doc.on.doc", #selector(copyPressed))
        setFrameSize(CGSize(width: x + 10, height: 40))
    }

    /// The button at `point` (toolbar coordinates), disabled ones included.
    func button(at point: CGPoint) -> (command: CaptureCommand, frame: CGRect, enabled: Bool)? {
        buttons.first { $0.1.frame.contains(point) }.map { ($0.0, $0.1.frame, $0.1.isEnabled) }
    }

    func view(of command: CaptureCommand) -> NSButton? {
        buttons.first { $0.0 == command }?.1
    }

    func frame(of command: CaptureCommand) -> CGRect? {
        view(of: command)?.frame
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
    @objc private func sharePressed() { onShare?() }
}

/// The round button by the selection's top right corner.
final class PinButton: NSButton {
    var onPress: (() -> Void)?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerRadius = 17
        let name = CaptureCommand.pin.name(chinese: screenshotText("zh", "en") == "zh")
        image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: name)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .regular))
        imagePosition = .imageOnly
        isBordered = false
        contentTintColor = .black
        setAccessibilityLabel(name)
        refusesFirstResponder = true
        target = self
        action = #selector(pressed)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func pressed() { onPress?() }
}
