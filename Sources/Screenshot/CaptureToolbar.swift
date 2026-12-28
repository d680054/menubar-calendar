//
//  CaptureToolbar.swift
//  Cancel / save / copy buttons shown under a selection.
//

import AppKit

private final class ToolbarButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class CaptureToolbar: NSView {
    var onCancel: (() -> Void)?
    var onSave: (() -> Void)?
    var onCopy: (() -> Void)?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 132, height: 40))
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerRadius = 20

        let items: [(String, String, NSColor, Selector)] = [
            ("xmark", screenshotText("取消 (Esc)", "Cancel (Esc)"), .systemRed, #selector(cancelPressed)),
            ("square.and.arrow.down", screenshotText("保存 (⌘S)", "Save (⌘S)"), .black, #selector(savePressed)),
            ("doc.on.doc", screenshotText("复制 (回车)", "Copy (Return)"), .black, #selector(copyPressed))
        ]
        for (index, item) in items.enumerated() {
            let button = ToolbarButton(frame: CGRect(x: 10 + index * 38, y: 3, width: 36, height: 34))
            let symbol = NSImage.SymbolConfiguration(pointSize: 17, weight: .regular)
            button.image = NSImage(systemSymbolName: item.0, accessibilityDescription: item.1)?
                .withSymbolConfiguration(symbol)
            button.imagePosition = .imageOnly
            button.isBordered = false
            button.contentTintColor = item.2
            button.toolTip = item.1
            button.refusesFirstResponder = true
            button.target = self
            button.action = item.3
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // Clicks between the buttons must not start a new selection underneath.
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    @objc private func cancelPressed() { onCancel?() }
    @objc private func savePressed() { onSave?() }
    @objc private func copyPressed() { onCopy?() }
}
