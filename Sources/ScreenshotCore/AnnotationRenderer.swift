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

    /// Draws in a fixed order: pixelated areas of the frozen image, highlights
    /// in the order they were made, then the other marks. `dirty` skips marks
    /// that cannot touch it. False if a pixelated area or a highlight could not
    /// be made from `frozen`; a pixelated area is then filled black so nothing
    /// shows through. `base` is drawn first, in a layer of its own, for window
    /// images.
    @discardableResult
    static func draw(_ marks: [Annotation], in context: CGContext, area: CGRect,
                     frozen: FrozenImage?, dirty: CGRect? = nil, base: Bool = false) -> Bool {
        // Numbers count every marker, including ones that are not redrawn.
        let numbers = AnnotationGeometry.numbers(marks)
        let shown = marks.filter { mark in
            dirty.map { AnnotationGeometry.paintedBounds(mark).intersects($0) } ?? true
        }
        var complete = true
        if base, let frozen {
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            let pixels = frozen.pixelRect(area)
            if !pixels.isNull, let part = frozen.image.cropping(to: pixels) {
                context.saveGState()
                context.interpolationQuality = .none
                context.draw(part, in: frozen.pointRect(pixels))
                context.restoreGState()
            }
        }
        for mark in shown {
            guard case .pixelate(let rect) = mark.shape else { continue }
            if !pixelate(rect, size: mark.style.size, frozen: frozen, in: context) { complete = false }
        }
        for mark in shown {
            guard case .highlight(let rect) = mark.shape, !AnnotationGeometry.isDegenerate(mark) else { continue }
            // The pixelated areas are part of what it tints.
            if !highlight(rect, color: mark.style.color, over: marks, frozen: frozen, in: context) { complete = false }
        }
        if base, frozen != nil { context.endTransparencyLayer() }
        for mark in shown where AnnotationGeometry.layer(mark) == 2 {
            draw(mark, number: numbers[mark.id], in: context)
        }
        return complete
    }

    private static func pixelate(_ rect: CGRect, size: CGFloat, frozen: FrozenImage?,
                                 in context: CGContext) -> Bool {
        context.saveGState()
        defer { context.restoreGState() }
        // Hard, fully opaque edges: nothing underneath may blend through.
        context.setShouldAntialias(false)
        context.interpolationQuality = .none
        // Each block is opaque wherever the image is not clear, so the normal
        // blend replaces the original completely.
        guard let frozen else {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(rect)
            return false
        }
        let pixels = frozen.pixelRect(rect)
        guard !pixels.isNull else { return true }
        let block = max(Int((max(size, MarkTool.pixelate.sizeRange.lowerBound) * frozen.scale).rounded()), 1)
        guard let part = frozen.pixelated(block: block)?.cropping(to: pixels) else {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(frozen.pointRect(pixels))
            return false
        }
        context.draw(part, in: frozen.pointRect(pixels))
        return true
    }

    /// The smallest area, in points each way, that says whether a highlight is
    /// on light or dark content; a thin strip is judged with its surroundings.
    static let highlightSample: CGFloat = 24
    /// Content with a median brightness under this is dark.
    static let darkContent = 0.45

    /// Tints one rectangle of the image like a marker pen. The patch is made
    /// from the image and its pixelated areas and replaces what is there, so
    /// the screen and the export match, overlaps never build up (the later
    /// highlight wins) and clear pixels stay clear. On light content the colour
    /// is multiplied in (white takes the colour, black stays). On dark content
    /// that would be invisible, so each channel is raised to a deep tone.
    private static func highlight(_ rect: CGRect, color: MarkColor, over marks: [Annotation],
                                  frozen: FrozenImage?, in context: CGContext) -> Bool {
        guard let frozen else { return false }
        let pixels = frozen.pixelRect(rect)
        guard !pixels.isNull else { return true }
        let tinted = frozen.pointRect(pixels)
        let sample = frozen.pixelRect(tinted.insetBy(
            dx: min(0, (tinted.width - highlightSample) / 2), dy: min(0, (tinted.height - highlightSample) / 2)))
        let area = frozen.pointRect(sample)
        guard let part = frozen.image.cropping(to: sample),
              let patch = CGContext(data: nil, width: Int(sample.width), height: Int(sample.height),
                                    bitsPerComponent: 8, bytesPerRow: 0,
                                    space: FrozenImage.colorSpace(of: frozen.image),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        patch.scaleBy(x: frozen.scale, y: frozen.scale)
        patch.translateBy(x: -area.minX, y: -area.minY)
        patch.interpolationQuality = .none
        patch.setShouldAntialias(false)
        patch.draw(part, in: area)
        for mark in marks {
            guard case .pixelate(let hidden) = mark.shape, hidden.intersects(area) else { continue }
            if !pixelate(hidden, size: mark.style.size, frozen: frozen, in: patch) { return false }
        }
        guard let under = patch.makeImage() else { return false }
        let dark = medianBrightness(patch).map { $0 < darkContent } ?? false
        patch.clip(to: tinted)
        patch.setBlendMode(dark ? .lighten : .multiply)
        patch.setFillColor(dark ? color.darkTone : color.cgColor)
        patch.fill(tinted)
        // The fill also painted clear pixels: give every pixel its alpha back.
        patch.setBlendMode(.destinationIn)
        patch.draw(under, in: area)
        guard let result = patch.makeImage()?.cropping(to: pixels.offsetBy(dx: -sample.minX, dy: -sample.minY))
        else { return false }
        context.saveGState()
        context.setShouldAntialias(false)
        context.interpolationQuality = .none
        context.setBlendMode(.copy)
        context.draw(result, in: tinted)
        context.restoreGState()
        return true
    }

    /// Median brightness, 0 to 1, of a premultiplied RGBA bitmap's visible
    /// pixels, from an even sample of them.
    private static func medianBrightness(_ bitmap: CGContext) -> Double? {
        guard let data = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let width = bitmap.width, height = bitmap.height
        let step = max(1, Int((Double(width * height) / 20_000).squareRoot()))
        var counts = [Int](repeating: 0, count: 256), total = 0
        for y in stride(from: step / 2, to: height, by: step) {
            for x in stride(from: step / 2, to: width, by: step) {
                let pixel = data + y * bitmap.bytesPerRow + x * 4
                let alpha = Double(pixel[3])
                guard alpha > 127 else { continue }
                let luma = 0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])
                counts[min(255, Int(luma * 255 / alpha))] += 1
                total += 1
            }
        }
        var seen = 0
        for (value, count) in counts.enumerated() {
            seen += count
            if total > 0, seen * 2 >= total { return Double(value) / 255 }
        }
        return nil
    }

    /// Black or white, whichever contrasts more with the fill.
    static func digitColor(on color: MarkColor) -> CGColor {
        let c = color.cgColor.components ?? [0, 0, 0]
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2])
        let white = 1.05 / (luminance + 0.05), black = (luminance + 0.05) / 0.05
        return CGColor(gray: white >= black ? 1 : 0, alpha: 1)
    }

    private static func drawNumber(_ number: Int, at center: CGPoint, diameter: CGFloat,
                                   color: MarkColor, in context: CGContext) {
        context.fillEllipse(in: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2,
                                       width: diameter, height: diameter))
        let size = diameter * (number < 100 ? 0.55 : 0.4)
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\(number)", attributes: [
            .font: font,
            .foregroundColor: NSColor(cgColor: digitColor(on: color)) ?? .white
        ]))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: center.x - width / 2, y: center.y - font.capHeight / 2)
        CTLineDraw(line, context)
    }

    private static func draw(_ mark: Annotation, number: Int?, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let color = mark.style.color.cgColor, width = mark.style.size
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch mark.shape {
        case .pixelate, .highlight:
            break // Drawn in their own layers.
        case .cover(let rect):
            // Grown to whole pixels of the context, so no edge pixel is only
            // partly covered, and without antialiasing.
            let pixels = context.convertToDeviceSpace(rect)
            context.setShouldAntialias(false)
            context.setBlendMode(.normal)
            context.setAlpha(1)
            let e: CGFloat = 0.001
            let left = (pixels.minX + e).rounded(.down), bottom = (pixels.minY + e).rounded(.down)
            let whole = CGRect(x: left, y: bottom, width: (pixels.maxX - e).rounded(.up) - left,
                               height: (pixels.maxY - e).rounded(.up) - bottom)
            context.fill(context.convertToUserSpace(whole))
        case .number(let center):
            drawNumber(number ?? 1, at: center, diameter: width, color: mark.style.color, in: context)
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
                       marks: [Annotation], frozen: FrozenImage? = nil) -> CGImage? {
        let space = FrozenImage.colorSpace(of: cropped)
        guard let context = CGContext(
            data: nil, width: cropped.width, height: cropped.height, bitsPerComponent: 8,
            bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
        context.interpolationQuality = .default
        context.translateBy(x: -crop.minX, y: -(CGFloat(imageHeight) - crop.maxY))
        context.scaleBy(x: scale, y: scale)
        let area = CGRect(x: crop.minX / scale, y: (CGFloat(imageHeight) - crop.maxY) / scale,
                          width: crop.width / scale, height: crop.height / scale)
        // Never hand out an image with a pixelated area missing.
        guard draw(marks, in: context, area: area, frozen: frozen) else { return nil }
        return context.makeImage()
    }
}
