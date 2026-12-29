//
//  SizeLabel.swift
//  "730 [lock] 258 pt" above the selection. The lock keeps the aspect ratio.
//

import AppKit

private final class LockButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class SizeLabel: NSView {
    var onToggleLock: (() -> Void)?
    private(set) var locked = false
    var lockFrame: CGRect { lock.frame }

    private let widthText = NSTextField(labelWithString: "")
    private let heightText = NSTextField(labelWithString: "")
    private let lock = LockButton()

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 110, height: 24))
        wantsLayer = true
        layer?.backgroundColor = NSColor.systemBlue.cgColor
        layer?.cornerRadius = 4
        for text in [widthText, heightText] {
            text.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            text.textColor = .white
            addSubview(text)
        }
        lock.isBordered = false
        lock.imagePosition = .imageOnly
        lock.contentTintColor = .white
        lock.refusesFirstResponder = true
        lock.target = self
        lock.action = #selector(lockPressed)
        addSubview(lock)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(size: CGSize, locked: Bool) {
        widthText.stringValue = "\(Int(size.width.rounded()))"
        heightText.stringValue = "\(Int(size.height.rounded())) pt"
        self.locked = locked
        let name = CaptureCommand.ratioLock.name(chinese: screenshotText("zh", "en") == "zh", locked: locked)
        lock.image = NSImage(systemSymbolName: locked ? "lock.fill" : "lock.open",
                             accessibilityDescription: name)
        lock.setAccessibilityLabel(name)
        lock.alphaValue = locked ? 1 : 0.7

        widthText.sizeToFit()
        heightText.sizeToFit()
        widthText.setFrameOrigin(CGPoint(x: 8, y: 4))
        lock.frame = CGRect(x: widthText.frame.maxX + 2, y: 2, width: 22, height: 20)
        heightText.setFrameOrigin(CGPoint(x: lock.frame.maxX + 2, y: 4))
        setFrameSize(CGSize(width: heightText.frame.maxX + 8, height: 24))
    }

    // Clicks on the label must not start a selection underneath.
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    @objc private func lockPressed() { onToggleLock?() }
}
