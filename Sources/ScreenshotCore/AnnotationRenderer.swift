//
//  AnnotationRenderer.swift
//  The one place marks are drawn, for the screen and for the exported image.
//  The context is in display-local points with a bottom-left origin.
//

import AppKit

enum AnnotationRenderer {
    static func font(size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .semibold) }

    static func textAttributes(_ style: MarkStyle) -> [NSAttributedString.Key: Any] {
        [.font: font(size: style.size),
         .foregroundColor: NSColor(cgColor: style.color.cgColor) ?? .red]
    }

    /// The same TextKit setup as the inline editor, so nothing moves when
    /// editing ends.
    private static func layout(_ string: String, attributes: [NSAttributedString.Key: Any])
        -> (NSTextStorage, NSLayoutManager, NSTextContainer) {
        let storage = NSTextStorage(string: string, attributes: attributes)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 100_000, height: 100_000))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        return (storage, manager, container)
    }

    static func textSize(_ string: String, fontSize: CGFloat) -> CGSize {
        let (storage, manager, container) = layout(string, attributes: [.font: font(size: fontSize)])
        return withExtendedLifetime(storage) {
            var size = manager.usedRect(for: container).size
            // A trailing newline still occupies a line.
            size.height = max(size.height, manager.extraLineFragmentRect.maxY,
                              manager.defaultLineHeight(for: font(size: fontSize)))
            return CGSize(width: ceil(size.width), height: ceil(size.height))
        }
    }

    static func draw(_ marks: [Annotation], in context: CGContext) {
        for mark in marks { draw(mark, in: context) }
    }

    private static func draw(_ mark: Annotation, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let color = mark.style.color.cgColor, width = mark.style.size
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch mark.shape {
        case .rectangle(let rect):
            context.setLineJoin(.miter)
            context.stroke(rect)
        case .ellipse(let rect):
            context.strokeEllipse(in: rect)
        case .line(let a, let b):
            context.strokeLineSegments(between: [a, b])
        case .arrow(let a, let b):
            let head = AnnotationGeometry.arrowHead(from: a, to: b, size: width)
            // The shaft stops at the head's base so nothing passes the tip.
            let base = CGPoint(x: (head[1].x + head[2].x) / 2, y: (head[1].y + head[2].y) / 2)
            context.setLineCap(.butt)
            context.strokeLineSegments(between: [a, base])
            context.fillEllipse(in: CGRect(x: a.x - width / 2, y: a.y - width / 2, width: width, height: width))
            context.addLines(between: head)
            context.closePath()
            context.fillPath()
        case .freehand(let points):
            guard let first = points.first else { return }
            if points.count == 1 {
                context.fillEllipse(in: CGRect(x: first.x - width / 2, y: first.y - width / 2,
                                               width: width, height: width))
                return
            }
            // Curves through the midpoints; both endpoints stay exact.
            context.move(to: first)
            for i in 1..<max(1, points.count - 1) {
                let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2,
                                  y: (points[i].y + points[i + 1].y) / 2)
                context.addQuadCurve(to: mid, control: points[i])
            }
            context.addLine(to: points[points.count - 1])
            context.strokePath()
        case .text(let origin, let string):
            let (storage, manager, container) = layout(string, attributes: textAttributes(mark.style))
            // TextKit lays out downwards from the top-left corner.
            context.translateBy(x: origin.x, y: origin.y)
            context.scaleBy(x: 1, y: -1)
            let previous = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            withExtendedLifetime(storage) {
                manager.drawGlyphs(forGlyphRange: manager.glyphRange(for: container), at: .zero)
            }
            NSGraphicsContext.current = previous
        }
    }

    /// The cropped image with the marks on top, at exactly the crop's pixel
    /// size. `crop` is in image pixels (top-left origin); `scale` is pixels
    /// per point.
    static func export(cropped: CGImage, crop: CGRect, imageHeight: Int, scale: CGFloat,
                       marks: [Annotation]) -> CGImage? {
        let space = cropped.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: cropped.width, height: cropped.height, bitsPerComponent: 8,
            bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
        context.interpolationQuality = .default
        context.translateBy(x: -crop.minX, y: -(CGFloat(imageHeight) - crop.maxY))
        context.scaleBy(x: scale, y: scale)
        draw(marks, in: context)
        return context.makeImage()
    }
}
