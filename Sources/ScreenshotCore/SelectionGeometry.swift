//
//  SelectionGeometry.swift
//  Every coordinate conversion used by screenshots. Selections are kept in
//  global AppKit points (bottom-left origin at the primary display).
//

import CoreGraphics

enum SelectionGeometry {

    /// Global AppKit rect → view-local points of the overlay covering `screenFrame`.
    static func viewLocal(_ rect: CGRect, screenFrame: CGRect) -> CGRect {
        rect.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
    }

    /// Global AppKit rect (bottom-left origin) ↔ global CoreGraphics rect
    /// (top-left origin). The flip is its own inverse. `primaryHeight` is the
    /// height of the display whose origin is (0, 0), not the focused one.
    static func flipped(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static func flipped(_ point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    /// Pixels per point of a captured display image.
    static func pixelScale(imageWidth: Int, screenWidth: CGFloat) -> CGFloat {
        screenWidth > 0 ? CGFloat(imageWidth) / screenWidth : 1
    }

    /// Crop rectangle in image pixels (top-left origin) for a global selection:
    /// rounded outward to whole pixels and clamped to the image. Nil when the
    /// selection does not overlap the image.
    static func pixelCrop(_ selection: CGRect, screenFrame: CGRect,
                          imageWidth: Int, imageHeight: Int) -> CGRect? {
        let scale = pixelScale(imageWidth: imageWidth, screenWidth: screenFrame.width)
        let local = viewLocal(selection, screenFrame: screenFrame)
        // Tolerance keeps float noise (200.0000001) from adding a pixel.
        let e: CGFloat = 0.001
        let left = max(0, (local.minX * scale + e).rounded(.down))
        let right = min(CGFloat(imageWidth), (local.maxX * scale - e).rounded(.up))
        let top = max(0, ((screenFrame.height - local.maxY) * scale + e).rounded(.down))
        let bottom = min(CGFloat(imageHeight), ((screenFrame.height - local.minY) * scale - e).rounded(.up))
        guard right > left, bottom > top else { return nil }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// What a stream captures for a selection: the display's own rect in
    /// points from its top left, on whole pixels, and its size in pixels, so
    /// nothing is resampled.
    static func streamSource(_ selection: CGRect, screenFrame: CGRect, imageWidth: Int,
                             imageHeight: Int) -> (rect: CGRect, width: Int, height: Int)? {
        guard let crop = pixelCrop(selection, screenFrame: screenFrame,
                                   imageWidth: imageWidth, imageHeight: imageHeight) else { return nil }
        let scale = pixelScale(imageWidth: imageWidth, screenWidth: screenFrame.width)
        return (CGRect(x: crop.minX / scale, y: crop.minY / scale,
                       width: crop.width / scale, height: crop.height / scale),
                Int(crop.width), Int(crop.height))
    }

    /// The scrolling capture's control bar: beside the area where it fits
    /// (right, left, below, above), else inside its top right corner.
    static func barOrigin(area: CGRect, bar: CGSize, container: CGRect, gap: CGFloat = 12) -> CGPoint {
        func clamped(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, container.minX), container.maxX - bar.width),
                    y: min(max(p.y, container.minY), container.maxY - bar.height))
        }
        let top = area.maxY - bar.height
        let outside = [
            CGPoint(x: area.maxX + gap, y: top),
            CGPoint(x: area.minX - gap - bar.width, y: top),
            CGPoint(x: area.maxX - bar.width, y: area.minY - gap - bar.height),
            CGPoint(x: area.maxX - bar.width, y: area.maxY + gap)
        ].map(clamped)
        return outside.first { !CGRect(origin: $0, size: bar).intersects(area) }
            ?? clamped(CGPoint(x: area.maxX - gap - bar.width, y: top - gap))
    }

    /// Toolbar origin in view-local points: below the selection, else above it,
    /// else inside its bottom edge. Right-aligned and kept inside `container`.
    static func toolbarOrigin(selection: CGRect, toolbar: CGSize, container: CGRect,
                              gap: CGFloat = 8) -> CGPoint {
        let maxX = max(container.minX, container.maxX - toolbar.width)
        let x = min(max(selection.maxX - toolbar.width, container.minX), maxX)
        var y = selection.minY - gap - toolbar.height
        if y < container.minY {
            y = selection.maxY + gap
            if y + toolbar.height > container.maxY {
                y = max(selection.minY + gap, container.minY)
            }
        }
        return CGPoint(x: x, y: y)
    }

    /// The image pixel (top-left coordinates) just inside a selection whose
    /// corner is at `point`, found with the same rounding as the crop.
    /// `insideRight`: the point is the selection's right edge. `insideTop`: it
    /// is the top edge (also the convention for a free pointer).
    static func pixel(at point: CGPoint, insideRight: Bool, insideTop: Bool,
                      screen: DisplayGeometry, imageWidth: Int, imageHeight: Int) -> (x: Int, y: Int)? {
        let px = screen.pixel, f = screen.frame
        var x = screen.snapX(point.x) - (insideRight ? px : 0)
        var y = screen.snapY(point.y) - (insideTop ? px : 0)
        x = min(max(x, f.minX), f.maxX - px)
        y = min(max(y, f.minY), f.maxY - px)
        guard let crop = pixelCrop(CGRect(x: x, y: y, width: px, height: px), screenFrame: f,
                                   imageWidth: imageWidth, imageHeight: imageHeight) else { return nil }
        return (Int(crop.minX), Int(crop.minY))
    }

    /// Size label origin in view-local points: above the selection's left edge,
    /// else inside its top; never off the display or over another control.
    static func labelOrigin(selection: CGRect, label: CGSize, obstacles: [CGRect],
                            container: CGRect, gap: CGFloat = 8) -> CGPoint {
        func clamped(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, container.minX), container.maxX - label.width),
                    y: min(max(p.y, container.minY), container.maxY - label.height))
        }
        let above = selection.maxY + gap
        var candidates = [
            above + label.height <= container.maxY
                ? CGPoint(x: selection.minX, y: above)
                : CGPoint(x: selection.minX + gap, y: selection.maxY - gap - label.height),
            CGPoint(x: selection.minX + gap, y: selection.maxY - gap - label.height),
            CGPoint(x: selection.minX, y: selection.minY - gap - label.height)
        ]
        for obstacle in obstacles {
            candidates.append(CGPoint(x: selection.minX, y: obstacle.maxY + gap))
            candidates.append(CGPoint(x: selection.minX, y: obstacle.minY - gap - label.height))
        }
        let placed = candidates.map(clamped)
        return placed.first { origin in
            !obstacles.contains { CGRect(origin: origin, size: label).intersects($0) }
        } ?? placed[0]
    }

    /// The pin button's origin: just right of the selection's top corner, else
    /// inside that corner, else the nearest free place; on the display and
    /// clear of the other controls.
    static func pinOrigin(selection: CGRect, button: CGSize, obstacles: [CGRect],
                          container: CGRect, gap: CGFloat = 8) -> CGPoint {
        func clamped(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, container.minX), container.maxX - button.width),
                    y: min(max(p.y, container.minY), container.maxY - button.height))
        }
        let top = selection.maxY - button.height
        var candidates = [CGPoint]()
        if selection.maxX + gap + button.width <= container.maxX {
            candidates.append(CGPoint(x: selection.maxX + gap, y: top))
        }
        candidates += [
            CGPoint(x: selection.maxX - gap - button.width, y: top - gap),
            CGPoint(x: selection.minX - gap - button.width, y: top),
            CGPoint(x: selection.maxX - button.width, y: selection.maxY + gap),
            CGPoint(x: selection.maxX - button.width, y: selection.minY - gap - button.height)
        ]
        for o in obstacles {
            candidates += [CGPoint(x: o.maxX + gap, y: o.minY), CGPoint(x: o.minX - gap - button.width, y: o.minY),
                           CGPoint(x: o.minX, y: o.maxY + gap), CGPoint(x: o.minX, y: o.minY - gap - button.height)]
        }
        let placed = candidates.map(clamped)
        return placed.first { origin in
            !obstacles.contains { CGRect(origin: origin, size: button).intersects($0) }
        } ?? placed[0]
    }

    /// Style popover origin: beside the toolbar on the side away from the
    /// selection when there is room, centred on the tool's button.
    static func popoverOrigin(toolbar: CGRect, popover: CGSize, anchorX: CGFloat,
                              selection: CGRect, container: CGRect, gap: CGFloat = 6) -> CGPoint {
        let x = min(max(anchorX - popover.width / 2, container.minX), container.maxX - popover.width)
        let below = toolbar.minY - gap - popover.height
        let above = toolbar.maxY + gap
        let fitsBelow = below >= container.minY
        let fitsAbove = above + popover.height <= container.maxY
        let preferAbove = toolbar.minY >= selection.maxY || !fitsBelow
        return CGPoint(x: x, y: preferAbove && fitsAbove ? above : fitsBelow ? below : above)
    }

    /// Where the hint for `button` goes, `bar` being the control it is part
    /// of: below the bar, else above it, else the nearest free place; on the
    /// display and clear of the button and the other controls.
    static func hintOrigin(button: CGRect, bar: CGRect, hint: CGSize, obstacles: [CGRect],
                           container: CGRect, gap: CGFloat = 6) -> CGPoint {
        func clampedX(_ x: CGFloat) -> CGFloat { min(max(x, container.minX), container.maxX - hint.width) }
        func clampedY(_ y: CGFloat) -> CGFloat { min(max(y, container.minY), container.maxY - hint.height) }
        let x = clampedX(button.midX - hint.width / 2), y = clampedY(button.midY - hint.height / 2)
        let blocks = [button, bar] + obstacles
        var candidates: [CGPoint] = []
        for block in [bar] + obstacles {
            candidates.append(CGPoint(x: x, y: block.minY - gap - hint.height))
            candidates.append(CGPoint(x: x, y: block.maxY + gap))
        }
        for block in [bar] + obstacles {
            candidates.append(CGPoint(x: block.minX - gap - hint.width, y: y))
            candidates.append(CGPoint(x: block.maxX + gap, y: y))
        }
        func free(_ origin: CGPoint, of blocks: [CGRect]) -> Bool {
            let frame = CGRect(origin: origin, size: hint)
            return container.contains(frame) && !blocks.contains { frame.intersects($0) }
        }
        return candidates.first { free($0, of: blocks) }
            ?? candidates.first { free($0, of: [button]) }
            ?? CGPoint(x: x, y: clampedY(bar.minY - gap - hint.height))
    }

    /// Magnifier origin: below and right of the pointer, flipped at edges.
    static func magnifierOrigin(pointer: CGPoint, size: CGSize, container: CGRect,
                                offset: CGFloat = 20) -> CGPoint {
        var x = pointer.x + offset
        if x + size.width > container.maxX { x = pointer.x - offset - size.width }
        var y = pointer.y - offset - size.height
        if y < container.minY { y = pointer.y + offset }
        return CGPoint(x: x, y: y)
    }
}
