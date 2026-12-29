//
//  MagnifierView.swift
//  Enlarged pixels around one point of the frozen image, with its position and
//  colour. A view on the overlay only, so it is never part of the output.
//

import AppKit

final class MagnifierView: NSView {
    private static let columns = 15, rows = 11
    private static let cell: CGFloat = 8
    private static let footer: CGFloat = 36

    /// Follows the selection's base image. Nil once the capture is over.
    var image: CGImage? {
        didSet { if image !== oldValue { hex = "" } }
    }
    private var x = 0, y = 0
    private var position = CGPoint.zero
    private var hex = ""
    private var copied = false

    init(image: CGImage) {
        self.image = image
        super.init(frame: CGRect(x: 0, y: 0, width: CGFloat(Self.columns) * Self.cell,
                                 height: CGFloat(Self.rows) * Self.cell + Self.footer))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(x: Int, y: Int, position: CGPoint, copied: String?) {
        if let image, x != self.x || y != self.y || hex.isEmpty {
            hex = PixelColor.hex(of: image, x: x, y: y) ?? "?"
        }
        self.x = x
        self.y = y
        self.position = position
        self.copied = copied != nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
        let cell = Self.cell
        let grid = CGRect(x: 0, y: Self.footer, width: bounds.width, height: CGFloat(Self.rows) * cell)
        NSColor.black.setFill()
        bounds.fill()

        // Only the part of the sample that lies inside the image is drawn.
        let wanted = CGRect(x: x - Self.columns / 2, y: y - Self.rows / 2,
                            width: Self.columns, height: Self.rows)
        let present = wanted.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if !present.isEmpty, let sample = image.cropping(to: present) {
            context.saveGState()
            context.interpolationQuality = .none
            context.draw(sample, in: CGRect(
                x: (present.minX - wanted.minX) * cell,
                y: grid.maxY - (present.maxY - wanted.minY) * cell,
                width: present.width * cell, height: present.height * cell))
            context.restoreGState()
        }

        NSColor.gray.withAlphaComponent(0.35).setFill()
        for column in 0...Self.columns {
            CGRect(x: CGFloat(column) * cell, y: grid.minY, width: 0.5, height: grid.height).fill(using: .sourceOver)
        }
        for row in 0...Self.rows {
            CGRect(x: 0, y: grid.minY + CGFloat(row) * cell, width: grid.width, height: 0.5).fill(using: .sourceOver)
        }
        let centre = CGRect(x: CGFloat(Self.columns / 2) * cell,
                            y: grid.minY + CGFloat(Self.rows / 2) * cell, width: cell, height: cell)
        NSColor.white.setStroke()
        NSBezierPath(rect: centre.insetBy(dx: -0.5, dy: -0.5)).stroke()
        NSColor.black.setStroke()
        NSBezierPath(rect: centre.insetBy(dx: -1.5, dy: -1.5)).stroke()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.white
        ]
        let place = "(\(Int(position.x.rounded())), \(Int(position.y.rounded())))"
        let colour = copied ? screenshotText("已复制 \(hex)", "Copied \(hex)") : "\(hex)  C"
        place.draw(at: CGPoint(x: 6, y: 19), withAttributes: attributes)
        colour.draw(at: CGPoint(x: 6, y: 4), withAttributes: attributes)
    }
}
