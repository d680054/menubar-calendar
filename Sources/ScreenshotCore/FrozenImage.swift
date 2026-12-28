//
//  FrozenImage.swift
//  One display's captured image and its pixelated versions. The block grid is
//  anchored to the image's top-left pixel, never to a mark.
//

import CoreGraphics
import Foundation

final class FrozenImage {
    /// Pixelated copies kept at once (each is as large as the display).
    private static let cacheLimit = 4

    let image: CGImage
    /// Pixels per point.
    let scale: CGFloat
    private var source: [UInt8]?
    private var cache: [(block: Int, image: CGImage)] = []

    init(image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = scale
    }

    static func colorSpace(of image: CGImage) -> CGColorSpace {
        image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
    }

    /// The whole pixels (top-left origin) touched by a display-local rect.
    func pixelRect(_ rect: CGRect) -> CGRect {
        // Tolerance keeps float noise from adding a pixel.
        let e: CGFloat = 0.001, height = CGFloat(image.height)
        let left = max(0, (rect.minX * scale + e).rounded(.down))
        let right = min(CGFloat(image.width), (rect.maxX * scale - e).rounded(.up))
        let top = max(0, (height - rect.maxY * scale + e).rounded(.down))
        let bottom = min(height, (height - rect.minY * scale - e).rounded(.up))
        guard right > left, bottom > top else { return .null }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// Image pixels (top-left origin) back to display-local points.
    func pointRect(_ pixels: CGRect) -> CGRect {
        CGRect(x: pixels.minX / scale, y: (CGFloat(image.height) - pixels.maxY) / scale,
               width: pixels.width / scale, height: pixels.height / scale)
    }

    /// Where each block starts, plus the end. A leftover strip at the far edge
    /// joins the last block: averaging a pixel or two would barely hide them.
    static func edges(length: Int, block: Int) -> [Int] {
        let count = max(1, length / max(1, block))
        return (0..<count).map { $0 * block } + [length]
    }

    /// The whole image with every block replaced by the average of its pixels.
    func pixelated(block: Int) -> CGImage? {
        if let index = cache.firstIndex(where: { $0.block == block }) {
            let entry = cache.remove(at: index)
            cache.append(entry)
            return entry.image
        }
        let width = image.width, height = image.height, rowBytes = width * 4
        let space = Self.colorSpace(of: image)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        if source == nil {
            var bytes = [UInt8](repeating: 0, count: rowBytes * height)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: rowBytes, space: space, bitmapInfo: info) else { return false }
                context.interpolationQuality = .none
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drawn else { return nil }
            source = bytes
        }
        guard let source else { return nil }

        let columns = Self.edges(length: width, block: block)
        let rows = Self.edges(length: height, block: block)
        var output = Data(count: rowBytes * height)
        output.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            let out = raw.bindMemory(to: UInt8.self)
            source.withUnsafeBufferPointer { input in
                for (y0, y1) in zip(rows, rows.dropFirst()) {
                    for (x0, x1) in zip(columns, columns.dropFirst()) {
                        var red = 0, green = 0, blue = 0
                        for y in y0..<y1 {
                            var i = y * rowBytes + x0 * 4
                            for _ in x0..<x1 {
                                red += Int(input[i])
                                green += Int(input[i + 1])
                                blue += Int(input[i + 2])
                                i += 4
                            }
                        }
                        let count = (x1 - x0) * (y1 - y0), half = count / 2
                        var i = y0 * rowBytes + x0 * 4
                        for _ in x0..<x1 {
                            out[i] = UInt8((red + half) / count)
                            out[i + 1] = UInt8((green + half) / count)
                            out[i + 2] = UInt8((blue + half) / count)
                            out[i + 3] = 255
                            i += 4
                        }
                    }
                    let first = y0 * rowBytes
                    for y in (y0 + 1)..<y1 {
                        (out.baseAddress! + y * rowBytes).update(from: out.baseAddress! + first, count: rowBytes)
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: output as CFData),
              let result = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: rowBytes, space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
                provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent)
        else { return nil }
        cache.append((block, result))
        if cache.count > Self.cacheLimit { cache.removeFirst() }
        return result
    }
}
