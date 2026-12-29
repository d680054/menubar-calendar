//
//  StylePopover.swift
//  Size slider and, where the tool has them, its colours.
//

import AppKit

private final class SizeSlider: NSSlider {
    var onRelease: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // NSSlider tracks inside mouseDown, so returning means it was released.
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        onRelease?()
    }
}

private final class Swatch: NSButton {
    var color = MarkColor.red
    var chosen = false { didSet { needsDisplay = true } }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 3, dy: 3))
        (NSColor(cgColor: color.cgColor) ?? .red).setFill()
        circle.fill()
        if color == .white || MarkColor.markers.contains(color) {
            NSColor.lightGray.setStroke()
            circle.stroke()
        }
        if chosen {
            NSColor.darkGray.setStroke()
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 1.5
            ring.stroke()
        }
    }
}

final class StylePopover: NSView {
    var onColor: ((MarkColor) -> Void)?
    /// The second value is true once the slider is released.
    var onSize: ((CGFloat, Bool) -> Void)?

    private let slider = SizeSlider()
    private let value = NSTextField(labelWithString: "")
    private var swatches: [Swatch] = []

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 250, height: 52))
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerRadius = 12
        appearance = NSAppearance(named: .aqua)

        slider.frame = CGRect(x: 10, y: 16, width: 100, height: 20)
        slider.controlSize = .small
        slider.isContinuous = true
        slider.refusesFirstResponder = true
        slider.target = self
        slider.action = #selector(sliderMoved)
        slider.onRelease = { [weak self] in self?.report(finished: true) }
        addSubview(slider)
        value.frame = CGRect(x: 112, y: 17, width: 24, height: 16)
        value.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        value.textColor = .darkGray
        addSubview(value)

        for color in MarkColor.allCases {
            let swatch = Swatch(frame: CGRect(x: 0, y: 0, width: 22, height: 22))
            swatch.color = color
            swatch.title = ""
            swatch.isBordered = false
            swatch.refusesFirstResponder = true
            swatch.setAccessibilityLabel(color.rawValue)
            swatch.target = self
            swatch.action = #selector(swatchPressed(_:))
            swatches.append(swatch)
            addSubview(swatch)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(tool: MarkTool, style: MarkStyle) {
        // Two rows: the eight pens, or the six markers.
        let colors = !tool.hasColor ? [] : tool == .highlight ? MarkColor.markers : MarkColor.pens
        let columns = (colors.count + 1) / 2
        // Without a size the colours stand alone.
        let left = tool.hasSize ? 140 : 10
        setFrameSize(CGSize(width: !tool.hasColor ? 140 : CGFloat(left + columns * 26 + 6), height: 52))
        for swatch in swatches {
            let index = colors.firstIndex(of: swatch.color)
            swatch.isHidden = index == nil
            if let index {
                swatch.setFrameOrigin(CGPoint(x: left + (index % columns) * 26, y: index < columns ? 27 : 3))
            }
        }
        slider.isHidden = !tool.hasSize
        value.isHidden = !tool.hasSize
        slider.minValue = Double(tool.sizeRange.lowerBound)
        slider.maxValue = Double(tool.sizeRange.upperBound)
        slider.doubleValue = Double(style.size)
        value.stringValue = "\(Int(style.size.rounded()))"
        swatches.forEach { $0.chosen = $0.color == style.color }
    }

    // Clicks on the background must not start a drawing underneath.
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    @objc private func sliderMoved() { report(finished: false) }

    private func report(finished: Bool) {
        onSize?(CGFloat(slider.doubleValue.rounded()), finished)
    }

    @objc private func swatchPressed(_ sender: NSButton) {
        if let swatch = sender as? Swatch { onColor?(swatch.color) }
    }
}
