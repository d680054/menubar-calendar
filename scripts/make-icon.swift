#!/usr/bin/env swift
//
//  make-icon.swift — Render the MenubarCalendar app icon at every size of an
//  .iconset folder, then call `iconutil` to produce Resources/AppIcon.icns.
//
//  Usage:
//    swift scripts/make-icon.swift /tmp/AppIcon.iconset
//    iconutil -c icns /tmp/AppIcon.iconset -o Resources/AppIcon.icns
//
import AppKit
import CoreGraphics
import Foundation

let outDir = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Resources/AppIcon.iconset"

// Size table for a macOS .iconset: (file name, pixel size)
let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

func render(pixelSize: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(pixelSize) / 1024.0, y: CGFloat(pixelSize) / 1024.0)
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high

    // MARK: Squircle background (Apple icon grid: 824 pt tile in a 1024 canvas)
    let tile = NSBezierPath(
        roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
        xRadius: 186, yRadius: 186
    )
    NSGradient(colors: [color(0x4FA8FF), color(0x1677F6), color(0x0B57CF)])!
        .draw(in: tile, angle: -90)

    // Subtle top sheen inside the tile.
    cg.saveGState()
    tile.addClip()
    let sheen = NSBezierPath(ovalIn: NSRect(x: -120, y: 560, width: 1264, height: 560))
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.24),
                        NSColor.white.withAlphaComponent(0.0)])!
        .draw(in: sheen, angle: -90)
    cg.restoreGState()

    // MARK: Calendar card with soft shadow
    let cardRect = NSRect(x: 222, y: 190, width: 580, height: 644)
    let card = NSBezierPath(roundedRect: cardRect, xRadius: 74, yRadius: 74)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 34
    shadow.shadowOffset = NSSize(width: 0, height: -16)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    color(0xFFFFFF).setFill()
    card.fill()
    NSGraphicsContext.restoreGraphicsState()

    // MARK: Red header strip (top of the card, clipped to the card shape)
    cg.saveGState()
    card.addClip()
    let headerRect = NSRect(x: 222, y: 700, width: 580, height: 134)
    let header = NSBezierPath(rect: headerRect)
    NSGradient(colors: [color(0xFF6A5C), color(0xE9473E)])!
        .draw(in: header, angle: -90)

    // Two small binding rings on the header edge.
    for ringX in [380.0, 644.0] {
        let ring = NSBezierPath(roundedRect: NSRect(x: ringX - 18, y: 792, width: 36, height: 70),
                                xRadius: 16, yRadius: 16)
        color(0xFFFFFF, alpha: 0.92).setFill()
        ring.fill()
    }
    cg.restoreGState()

    // Month label in the header.
    let monthStyle = NSMutableParagraphStyle()
    monthStyle.alignment = .center
    let monthAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 62, weight: .heavy),
        .foregroundColor: NSColor.white,
        .paragraphStyle: monthStyle,
        .kern: 10,
    ]
    NSAttributedString(string: "DEC", attributes: monthAttrs)
        .draw(in: NSRect(x: 222, y: 722, width: 580, height: 86))

    // Big day number in the card body.
    let dayStyle = NSMutableParagraphStyle()
    dayStyle.alignment = .center
    let dayFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 372, weight: .bold)
        if let rounded = base.fontDescriptor.withDesign(.rounded),
           let font = NSFont(descriptor: rounded, size: 372) {
            return font
        }
        return base
    }()
    let dayAttrs: [NSAttributedString.Key: Any] = [
        .font: dayFont,
        .foregroundColor: color(0x1B2430),
        .paragraphStyle: dayStyle,
    ]
    NSAttributedString(string: "15", attributes: dayAttrs)
        .draw(in: NSRect(x: 222, y: 300, width: 580, height: 420))

    // Row of source-coloured dots (school holidays orange / public holiday blue / China red).
    let dotColors: [NSColor] = [color(0xFF9500), color(0x1E88F8), color(0xF2564B)]
    let dotSize: CGFloat = 46
    let spacing: CGFloat = 92
    let totalWidth = spacing * CGFloat(dotColors.count - 1)
    var dotX = 512 - totalWidth / 2
    for dotColor in dotColors {
        let dot = NSBezierPath(ovalIn: NSRect(x: dotX - dotSize / 2, y: 232,
                                              width: dotSize, height: dotSize))
        dotColor.setFill()
        dot.fill()
        dotX += spacing
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
try fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)
for (name, size) in specs {
    let data = render(pixelSize: size)
    try data.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
}
print("Wrote \(specs.count) icon PNGs to \(outDir)")
