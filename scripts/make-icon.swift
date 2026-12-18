#!/usr/bin/env swift
//
//  make-icon.swift — Render the MenubarCalendar app icon at every size of an
//  .iconset folder, then call `iconutil` to produce Resources/AppIcon.icns.
//
//  Usage:
//    swift scripts/make-icon.swift /tmp/AppIcon.iconset [card|white|blue]
//    iconutil -c icns /tmp/AppIcon.iconset -o Resources/AppIcon.icns
//
//  Styles:
//    card  — transparent background, just the calendar card floating (default/current)
//    white — white squircle with red header band (like the system Calendar icon)
//    blue  — blue squircle background with floating white calendar card (previous)
//
import AppKit
import CoreGraphics
import Foundation

let outDir = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Resources/AppIcon.iconset"
let styleName = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "card"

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

func drawMonth(_ rect: NSRect, fontSize: CGFloat) {
    let monthStyle = NSMutableParagraphStyle()
    monthStyle.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: fontSize, weight: .heavy),
        .foregroundColor: NSColor.white,
        .paragraphStyle: monthStyle,
        .kern: fontSize * 0.16,
    ]
    NSAttributedString(string: "DEC", attributes: attrs).draw(in: rect)
}

func drawDay(_ rect: NSRect, fontSize: CGFloat) {
    let dayStyle = NSMutableParagraphStyle()
    dayStyle.alignment = .center
    let font: NSFont = {
        let base = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        if let rounded = base.fontDescriptor.withDesign(.rounded),
           let roundedFont = NSFont(descriptor: rounded, size: fontSize) {
            return roundedFont
        }
        return base
    }()
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color(0x1B2430),
        .paragraphStyle: dayStyle,
    ]
    NSAttributedString(string: "15", attributes: attrs).draw(in: rect)
}

func drawDots(centerY: CGFloat, dotSize: CGFloat, spacing: CGFloat) {
    let dotColors: [NSColor] = [color(0xFF9500), color(0x1E88F8), color(0xF2564B)]
    let totalWidth = spacing * CGFloat(dotColors.count - 1)
    var dotX = 512 - totalWidth / 2
    for dotColor in dotColors {
        let dot = NSBezierPath(ovalIn: NSRect(x: dotX - dotSize / 2, y: centerY - dotSize / 2,
                                              width: dotSize, height: dotSize))
        dotColor.setFill()
        dot.fill()
        dotX += spacing
    }
}

func drawRings(xs: [CGFloat], y: CGFloat, width: CGFloat, height: CGFloat) {
    for ringX in xs {
        let ring = NSBezierPath(roundedRect: NSRect(x: ringX - width / 2, y: y, width: width, height: height),
                                xRadius: width * 0.45, yRadius: width * 0.45)
        color(0xFFFFFF, alpha: 0.92).setFill()
        ring.fill()
    }
}

func render(pixelSize: Int, style: String) -> Data {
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

    switch style {
    case "white":
        // White squircle (system-Calendar-like): red header band clipped to tile.
        let tile = NSBezierPath(
            roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
            xRadius: 186, yRadius: 186
        )
        let tileShadow = NSShadow()
        tileShadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
        tileShadow.shadowBlurRadius = 24
        tileShadow.shadowOffset = NSSize(width: 0, height: -10)
        NSGraphicsContext.saveGraphicsState()
        tileShadow.set()
        color(0xFFFFFF).setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()

        cg.saveGState()
        tile.addClip()
        // Very subtle cool tint in the body so the white tile reads on white backgrounds.
        NSGradient(colors: [color(0xFFFFFF), color(0xF2F6FB)])!
            .draw(in: NSBezierPath(rect: NSRect(x: 100, y: 100, width: 824, height: 824)), angle: -90)

        let headerRect = NSRect(x: 100, y: 734, width: 824, height: 190)
        NSGradient(colors: [color(0xFF6A5C), color(0xE9473E)])!
            .draw(in: NSBezierPath(rect: headerRect), angle: -90)
        drawRings(xs: [352, 672], y: 822, width: 44, height: 88)
        drawMonth(NSRect(x: 100, y: 752, width: 824, height: 112), fontSize: 82)
        drawDay(NSRect(x: 100, y: 300, width: 824, height: 430), fontSize: 400)
        drawDots(centerY: 222, dotSize: 52, spacing: 104)
        cg.restoreGState()

        // Hairline edge for definition against white backgrounds.
        color(0x1B2430, alpha: 0.10).setStroke()
        tile.lineWidth = 6
        tile.stroke()

    case "card":
        // Transparent background: only the calendar card with a soft shadow.
        let cardRect = NSRect(x: 192, y: 140, width: 640, height: 744)
        let card = NSBezierPath(roundedRect: cardRect, xRadius: 92, yRadius: 92)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
        shadow.shadowBlurRadius = 40
        shadow.shadowOffset = NSSize(width: 0, height: -18)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        color(0xFFFFFF).setFill()
        card.fill()
        NSGraphicsContext.restoreGraphicsState()

        cg.saveGState()
        card.addClip()
        let headerRect = NSRect(x: 192, y: 734, width: 640, height: 150)
        NSGradient(colors: [color(0xFF6A5C), color(0xE9473E)])!
            .draw(in: NSBezierPath(rect: headerRect), angle: -90)
        drawRings(xs: [382, 642], y: 806, width: 40, height: 80)
        drawMonth(NSRect(x: 192, y: 758, width: 640, height: 96), fontSize: 72)
        drawDay(NSRect(x: 192, y: 300, width: 640, height: 420), fontSize: 380)
        drawDots(centerY: 222, dotSize: 48, spacing: 96)
        cg.restoreGState()

    default:
        // "blue": blue squircle background with floating white calendar card.
        let tile = NSBezierPath(
            roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
            xRadius: 186, yRadius: 186
        )
        NSGradient(colors: [color(0x4FA8FF), color(0x1677F6), color(0x0B57CF)])!
            .draw(in: tile, angle: -90)

        cg.saveGState()
        tile.addClip()
        let sheen = NSBezierPath(ovalIn: NSRect(x: -120, y: 560, width: 1264, height: 560))
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.24),
                            NSColor.white.withAlphaComponent(0.0)])!
            .draw(in: sheen, angle: -90)
        cg.restoreGState()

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

        cg.saveGState()
        card.addClip()
        let headerRect = NSRect(x: 222, y: 700, width: 580, height: 134)
        NSGradient(colors: [color(0xFF6A5C), color(0xE9473E)])!
            .draw(in: NSBezierPath(rect: headerRect), angle: -90)
        drawRings(xs: [380, 644], y: 792, width: 36, height: 70)
        drawMonth(NSRect(x: 222, y: 722, width: 580, height: 86), fontSize: 62)
        drawDay(NSRect(x: 222, y: 300, width: 580, height: 420), fontSize: 372)
        drawDots(centerY: 255, dotSize: 46, spacing: 92)
        cg.restoreGState()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
try fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)
for (name, size) in specs {
    let data = render(pixelSize: size, style: styleName)
    try data.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
}
print("Wrote \(specs.count) icon PNGs (\(styleName)) to \(outDir)")
