//
//  ImageExport.swift
//  PNG/JPEG encoding at full pixel size, tagged with the matching DPI so a
//  Retina capture opens at its on-screen size.
//

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum ImageExport {
    static func data(_ image: CGImage, format: ImageFormat, scale: CGFloat) -> Data? {
        let type = format == .png ? UTType.png : UTType.jpeg
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, type.identifier as CFString, 1, nil) else { return nil }
        var properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 72 * scale,
            kCGImagePropertyDPIHeight: 72 * scale
        ]
        if format == .jpg {
            properties[kCGImageDestinationLossyCompressionQuality] = 0.9
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
