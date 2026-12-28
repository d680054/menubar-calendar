//
//  Thumbnail.swift
//  A reduced copy of a tall image, in slices short enough to draw.
//

import CoreGraphics

enum Thumbnail {
    static let sliceRows = 2000
    /// The reduced copy has about this many pixels at most.
    static let maxPixels = 16_000_000

    /// Never wider than the image, and smaller again for a very long one.
    static func size(width: Int, height: Int, wanted: Int) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (0, 0) }
        var w = min(wanted, width)
        let pixels = Double(w) * Double(w) * Double(height) / Double(width)
        if pixels > Double(maxPixels) { w = max(1, Int(Double(w) * (Double(maxPixels) / pixels).squareRoot())) }
        return (w, max(1, height * w / width))
    }

    /// Top slice first. Call off the main thread.
    static func slices(_ image: CGImage, wanted: Int) -> [CGImage] {
        let size = size(width: image.width, height: image.height, wanted: wanted)
        guard size.width > 0, let space = image.colorSpace else { return [] }
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let factor = Double(image.height) / Double(size.height)
        return stride(from: 0, to: size.height, by: sliceRows).compactMap { top in
            let rows = min(sliceRows, size.height - top)
            let from = Int(Double(top) * factor)
            let to = min(image.height, Int((Double(top + rows) * factor).rounded()))
            guard let part = image.cropping(to: CGRect(x: 0, y: from, width: image.width, height: to - from)),
                  let context = CGContext(data: nil, width: size.width, height: rows, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
            context.interpolationQuality = .high
            context.draw(part, in: CGRect(x: 0, y: 0, width: size.width, height: rows))
            return context.makeImage()
        }
    }
}
