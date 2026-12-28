//
//  Finishing.swift
//  What happens to a capture around its content: window composites, the margin,
//  the shadow and the background.
//

import CoreGraphics

struct FinishOptions: Equatable {
    var margin = false
    var windowShadow = true
    /// Already combined with the format: only png can be transparent.
    var transparent = true
}

/// Distances are in points; `down` moves the shadow towards the bottom.
struct ShadowStyle: Equatable {
    var blur: CGFloat
    var down: CGFloat
    var opacity: CGFloat
    var top: CGFloat, side: CGFloat, bottom: CGFloat

    static let window = ShadowStyle(blur: 36, down: 12, opacity: 0.45, top: 28, side: 40, bottom: 52)
    /// An even 20 pt border around a dragged area.
    static let margin = ShadowStyle(blur: 14, down: 3, opacity: 0.35, top: 20, side: 20, bottom: 20)
}

enum Finishing {
    private static func context(_ width: Int, _ height: Int, _ space: CGColorSpace) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Window images on an otherwise transparent canvas of the display's size.
    /// `windows` are front to back, their rects in pixels from the top left.
    static func composite(_ windows: [(image: CGImage, pixels: CGRect)], width: Int, height: Int,
                          space: CGColorSpace) -> CGImage? {
        guard let canvas = context(width, height, space) else { return nil }
        canvas.interpolationQuality = .none
        for window in windows.reversed() {
            let r = window.pixels
            canvas.draw(window.image, in: CGRect(x: r.minX, y: CGFloat(height) - r.maxY,
                                                 width: r.width, height: r.height))
        }
        return canvas.makeImage()
    }

    /// `content` on a canvas grown by the style's border. The shadow takes its
    /// shape from `shape`'s alpha, so marks never cast one. Without
    /// `transparent` everything is blended onto white.
    static func compose(_ content: CGImage, shape: CGImage, scale: CGFloat,
                        shadow: ShadowStyle?, transparent: Bool) -> CGImage? {
        let left = ((shadow?.side ?? 0) * scale).rounded(), bottom = ((shadow?.bottom ?? 0) * scale).rounded()
        let top = ((shadow?.top ?? 0) * scale).rounded()
        let width = content.width + Int(left) * 2, height = content.height + Int(top + bottom)
        guard let canvas = context(width, height, FrozenImage.colorSpace(of: content)) else { return nil }
        if !transparent {
            canvas.setFillColor(CGColor(gray: 1, alpha: 1))
            canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        let place = CGRect(x: left, y: bottom, width: CGFloat(content.width), height: CGFloat(content.height))
        if let shadow {
            canvas.saveGState()
            canvas.beginTransparencyLayer(auxiliaryInfo: nil)
            // The shape is drawn off the canvas so that only its shadow lands on it.
            let away = CGFloat(width)
            canvas.saveGState()
            canvas.setShadow(offset: CGSize(width: away, height: -shadow.down * scale),
                             blur: shadow.blur * scale,
                             color: CGColor(gray: 0, alpha: shadow.opacity))
            canvas.draw(shape, in: place.offsetBy(dx: -away, dy: 0))
            canvas.restoreGState()
            // As on screen, a window has no shadow underneath itself.
            canvas.setBlendMode(.destinationOut)
            canvas.draw(shape, in: place)
            canvas.endTransparencyLayer()
            canvas.restoreGState()
        }
        canvas.draw(content, in: place)
        return canvas.makeImage()
    }
}
