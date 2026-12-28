//
//  ScrollControls.swift
//  What is on screen during a scrolling capture: a border that ignores the
//  mouse, and a small bar that never takes focus.
//

import AppKit

private final class ScrollPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    convenience init(frame: CGRect) {
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                  backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        animationBehavior = .none
        setFrame(frame, display: false)
    }
}

private final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class ScrollControls: NSObject {
    nonisolated static let barSize = CGSize(width: 196, height: 440)
    nonisolated static let previewSize = CGSize(width: 172, height: 280)

    var onDone: (() -> Void)?
    var onCancel: (() -> Void)?

    let border: NSPanel
    let bar: NSPanel
    private let preview = NSView()
    private let heightLabel = NSTextField(labelWithString: "")
    private let status = NSTextField(wrappingLabelWithString: "")
    private let keysNote = NSTextField(wrappingLabelWithString: "")

    init(rect: CGRect, screenFrame: CGRect, visibleFrame: CGRect) {
        let outline = rect.insetBy(dx: -3, dy: -3).intersection(screenFrame)
        border = ScrollPanel(frame: outline)
        bar = ScrollPanel(frame: CGRect(
            origin: SelectionGeometry.barOrigin(area: rect, bar: Self.barSize, container: visibleFrame),
            size: Self.barSize))
        super.init()

        border.ignoresMouseEvents = true
        border.hasShadow = false
        let line = NSView(frame: CGRect(origin: .zero, size: outline.size))
        line.wantsLayer = true
        line.layer?.borderWidth = 2
        line.layer?.borderColor = NSColor.systemBlue.cgColor
        border.contentView = line

        bar.hasShadow = true
        bar.isMovableByWindowBackground = true
        bar.appearance = NSAppearance(named: .aqua)
        let content = NSView(frame: CGRect(origin: .zero, size: Self.barSize))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        content.layer?.cornerRadius = 10
        bar.contentView = content

        preview.frame = CGRect(x: 12, y: 148, width: Self.previewSize.width, height: Self.previewSize.height)
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.06).cgColor
        preview.layer?.contentsGravity = .bottom
        heightLabel.frame = CGRect(x: 12, y: 126, width: 172, height: 17)
        heightLabel.alignment = .center
        status.frame = CGRect(x: 12, y: 70, width: 172, height: 52)
        status.alignment = .center
        status.font = .systemFont(ofSize: 11)
        keysNote.frame = CGRect(x: 12, y: 42, width: 172, height: 28)
        keysNote.alignment = .center
        keysNote.font = .systemFont(ofSize: 10)
        keysNote.textColor = .systemOrange
        [preview, heightLabel, status, keysNote].forEach { content.addSubview($0) }

        for (title, action, x) in [(screenshotText("取消", "Cancel"), #selector(cancelPressed), CGFloat(8)),
                                   (screenshotText("完成", "Done"), #selector(donePressed), CGFloat(100))] {
            let button = FirstClickButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            button.refusesFirstResponder = true
            button.frame = CGRect(x: x, y: 8, width: 88, height: 30)
            content.addSubview(button)
        }
        show(status: screenshotText("请慢慢向下滚动。", "Scroll down slowly."), warning: false)
    }

    func present() {
        border.orderFrontRegardless()
        bar.orderFrontRegardless()
    }

    func close() {
        border.orderOut(nil)
        bar.orderOut(nil)
    }

    func show(status text: String, warning: Bool) {
        status.stringValue = text
        status.textColor = warning ? .systemRed : .secondaryLabelColor
    }

    func showKeysUnavailable() {
        keysNote.stringValue = screenshotText("无法占用 Esc/回车，请用按钮。", "Esc/Return are unavailable. Use the buttons.")
    }

    func show(height: Int, preview image: CGImage?) {
        heightLabel.stringValue = "\(height) px"
        guard let image else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.layer?.contents = image
        preview.layer?.contentsScale = CGFloat(image.width) / Self.previewSize.width
        CATransaction.commit()
    }

    @objc private func donePressed() { onDone?() }
    @objc private func cancelPressed() { onCancel?() }
}
