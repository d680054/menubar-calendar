//
//  PixelColor.swift
//  The sRGB hex value of one image pixel (top-left pixel coordinates).
//

import CoreGraphics

enum PixelColor {
    static func hex(of image: CGImage, x: Int, y: Int) -> String? {
        guard let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .none
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: 4)
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }
}
