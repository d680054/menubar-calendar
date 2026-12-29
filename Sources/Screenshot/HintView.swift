//
//  HintView.swift
//  The one hint label of a capture overlay. It is drawn over the frozen screen,
//  never into it, and takes neither mouse nor focus.
//

import AppKit

final class HintView: NSView {
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.92).cgColor
        layer?.cornerRadius = 5
        label.font = .systemFont(ofSize: 12)
        label.textColor = .white
        addSubview(label)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var text: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            label.sizeToFit()
            label.setFrameOrigin(CGPoint(x: 8, y: 4))
            setFrameSize(CGSize(width: label.frame.width + 16, height: label.frame.height + 8))
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
