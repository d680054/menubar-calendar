//
//  Assertion runner for Sources/ScreenshotCore (run with scripts/test.sh).
//

import Foundation
import CoreGraphics
import ImageIO

var checks = 0
var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String, line: Int = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL line \(line): \(name): got \(actual), expected \(expected)")
    }
}

func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

typealias G = SelectionGeometry

// Primary 1440×900, a 1x display to the left (taller) and one above.
let primary = r(0, 0, 1440, 900)
let left = r(-1920, -100, 1920, 1080)
let above = r(100, 900, 1280, 720)

// View-local
expect(G.viewLocal(r(10, 20, 5, 5), screenFrame: primary), r(10, 20, 5, 5), "local primary")
expect(G.viewLocal(r(-1900, -90, 5, 5), screenFrame: left), r(20, 10, 5, 5), "local left")
expect(G.viewLocal(r(110, 910, 5, 5), screenFrame: above), r(10, 10, 5, 5), "local above")

// Top-left CG flip uses the primary height
expect(G.flipped(primary, primaryHeight: 900), primary, "flip primary")
expect(G.flipped(left, primaryHeight: 900), r(-1920, -80, 1920, 1080), "flip left")
expect(G.flipped(above, primaryHeight: 900), r(100, -720, 1280, 720), "flip above")
expect(G.flipped(G.flipped(above, primaryHeight: 900), primaryHeight: 900), above, "flip round trip")
expect(G.flipped(CGPoint(x: -5, y: 950), primaryHeight: 900), CGPoint(x: -5, y: -50), "flip point")

// Pixel crop: 2x primary, 1x left, 2x above
expect(G.pixelScale(imageWidth: 2880, screenWidth: 1440), 2, "scale 2x")
expect(G.pixelScale(imageWidth: 1920, screenWidth: 1920), 1, "scale 1x")
expect(G.pixelCrop(r(10, 20, 100, 50), screenFrame: primary, imageWidth: 2880, imageHeight: 1800),
       r(20, 1660, 200, 100), "crop 2x")
expect(G.pixelCrop(r(-1900, -90, 100, 50), screenFrame: left, imageWidth: 1920, imageHeight: 1080),
       r(20, 1020, 100, 50), "crop 1x left")
expect(G.pixelCrop(r(100, 1570, 40, 50), screenFrame: above, imageWidth: 2560, imageHeight: 1440),
       r(0, 0, 80, 100), "crop above, top edge")
expect(G.pixelCrop(r(10.3, 20.3, 100.2, 50.2), screenFrame: primary, imageWidth: 2880, imageHeight: 1800),
       r(20, 1659, 201, 101), "crop rounds outward")
expect(G.pixelCrop(r(10.25, 20, 100, 50), screenFrame: left.offsetBy(dx: 1920, dy: 100),
                   imageWidth: 1920, imageHeight: 1080),
       r(10, 1010, 101, 50), "crop rounds outward 1x")
expect(G.pixelCrop(r(-50, -50, 2000, 2000), screenFrame: primary, imageWidth: 2880, imageHeight: 1800),
       r(0, 0, 2880, 1800), "crop clamps")
expect(G.pixelCrop(r(5000, 0, 10, 10), screenFrame: primary, imageWidth: 2880, imageHeight: 1800),
       nil, "crop outside")
// Non-integer scale (scaled display mode)
expect(G.pixelCrop(r(0, 0, 1440, 900), screenFrame: primary, imageWidth: 2160, imageHeight: 1350),
       r(0, 0, 2160, 1350), "crop 1.5x full")

// Toolbar placement
let bar = CGSize(width: 132, height: 40)
let bounds = r(0, 0, 1440, 900)
expect(G.toolbarOrigin(selection: r(200, 200, 400, 300), toolbar: bar, container: bounds),
       CGPoint(x: 468, y: 152), "toolbar below")
expect(G.toolbarOrigin(selection: r(0, 10, 50, 300), toolbar: bar, container: bounds),
       CGPoint(x: 0, y: 318), "toolbar above, clamped")
expect(G.toolbarOrigin(selection: r(0, 0, 1440, 900), toolbar: bar, container: bounds),
       CGPoint(x: 1308, y: 8), "toolbar inside")

// Window picking
let windows = [
    WindowInfo(frame: r(0, 0, 500, 500), layer: 25, alpha: 1),
    WindowInfo(frame: r(0, 0, 500, 500), layer: 0, alpha: 0),
    WindowInfo(frame: r(40, 40, 10, 10), layer: 0, alpha: 1),
    WindowInfo(frame: r(30, 30, 100, 100), layer: 0, alpha: 1),
    WindowInfo(frame: r(-100, 0, 400, 400), layer: 0, alpha: 1)
]
let cgPrimary = r(0, 0, 1440, 900)
expect(WindowPicking.window(at: CGPoint(x: 45, y: 45), in: windows, display: cgPrimary),
       r(30, 30, 100, 100), "front-most pickable")
expect(WindowPicking.window(at: CGPoint(x: 200, y: 200), in: windows, display: cgPrimary),
       r(0, 0, 300, 400), "clipped to display")
expect(WindowPicking.window(at: CGPoint(x: 800, y: 800), in: windows, display: cgPrimary),
       nil, "no window")

// Shortcut
expect(Shortcut.standard.displayString, "⌃⌘A", "default shortcut")
expect(Shortcut.standard.isAllowed, true, "default allowed")
expect(Shortcut(keyCode: 0, modifiers: Shortcut.option | Shortcut.shift, key: "A").isAllowed,
       false, "option+shift rejected")
expect(Shortcut(keyCode: 0, modifiers: 0, key: "A").isAllowed, false, "bare key rejected")
expect(Shortcut(keyCode: 96, modifiers: 0, key: "F5").isAllowed, true, "function key")

// Settings
let suite = "screenshot-tests-\(ProcessInfo.processInfo.processIdentifier)"
let defaults = UserDefaults(suiteName: suite)!
let settings = ScreenshotSettings(defaults: defaults)
expect(settings.shortcut, .standard, "shortcut default")
expect(settings.format, .jpg, "format default")
expect(settings.saveFolder, nil, "folder default")
settings.shortcut = nil
expect(settings.shortcut, nil, "cleared shortcut stays cleared")
let custom = Shortcut(keyCode: 1, modifiers: Shortcut.command, key: "S")
settings.shortcut = custom
settings.format = .png
settings.saveFolder = URL(fileURLWithPath: "/tmp/shots", isDirectory: true)
expect(settings.shortcut, custom, "shortcut stored")
expect(settings.format, .png, "format stored")
expect(settings.saveFolder?.path, "/tmp/shots", "folder stored")
settings.saveFolder = nil
expect(settings.saveFolder, nil, "folder cleared")
defaults.removePersistentDomain(forName: suite)

// File names
expect(FileNameRule.baseName(for: Date(timeIntervalSince1970: 0), timeZone: TimeZone(identifier: "UTC")!),
       "Screenshot_1970-01-01_00-00-00", "base name")
let taken: Set<String> = ["a.png", "a-2.png"]
expect(FileNameRule.unusedURL(in: URL(fileURLWithPath: "/x"), baseName: "a", ext: "png",
                              exists: { taken.contains($0.lastPathComponent) }).lastPathComponent,
       "a-3.png", "no overwrite")

// Export keeps pixels and carries DPI
let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
context.fill(r(0, 0, 200, 100))
let image = context.makeImage()!
for format in ImageFormat.allCases {
    for scale in [CGFloat(1), 2] {
        let data = ImageExport.data(image, format: format, scale: scale)!
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
        let tag = "\(format.rawValue) \(scale)x"
        expect(info[kCGImagePropertyPixelWidth] as! Int, 200, "\(tag) width")
        expect(info[kCGImagePropertyPixelHeight] as! Int, 100, "\(tag) height")
        expect((info[kCGImagePropertyDPIWidth] as! Double).rounded(), Double(72 * scale), "\(tag) dpi")
    }
}

// ---- Selection state ----

let hd = DisplayGeometry(frame: primary, pixel: 0.5)          // 2x
let one = DisplayGeometry(frame: left, pixel: 1)              // 1x, left of primary
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func dv(_ x: CGFloat, _ y: CGFloat) -> CGVector { CGVector(dx: x, dy: y) }

// Hit testing
let box = r(100, 100, 200, 100)
expect(SelectionMath.hit(pt(95, 205), rect: box), .handle(.topLeft), "corner outside")
expect(SelectionMath.hit(pt(105, 105), rect: box), .handle(.bottomLeft), "corner wins over edges")
expect(SelectionMath.hit(pt(200, 205), rect: box), .handle(.top), "edge")
expect(SelectionMath.hit(pt(304, 150), rect: box), .handle(.right), "edge outside")
expect(SelectionMath.hit(pt(200, 150), rect: box), .inside, "interior")
expect(SelectionMath.hit(pt(310, 150), rect: box), .outside, "outside")
expect(SelectionMath.hit(pt(105, 105), rect: r(100, 100, 10, 10)), .inside, "tiny selection movable")
expect(SelectionMath.hit(pt(100.5, 100.5), rect: r(100, 100, 1, 1)), .inside, "1pt selection movable")
expect(SelectionMath.hit(pt(95, 95), rect: r(100, 100, 1, 1)), .handle(.bottomLeft), "1pt handle outside")

// Move and nudge
expect(SelectionMath.move(box, by: dv(-500, 5000), on: hd), r(0, 800, 200, 100), "move clamps, keeps size")
expect(SelectionMath.move(box, by: dv(0.3, 0.3), on: hd), r(100.5, 100.5, 200, 100), "move snaps to pixel")

// Free resize
func resize(_ start: CGRect, _ h: Handle, _ d: CGVector, ratio: CGFloat? = nil,
            on screen: DisplayGeometry = hd) -> (CGRect, Handle) {
    SelectionMath.resize(start, handle: h, by: d, ratio: ratio, on: screen)
}
expect(resize(box, .right, dv(50, 999)).0, r(100, 100, 250, 100), "edge ignores other axis")
expect(resize(box, .topRight, dv(50, 20)).0, r(100, 100, 250, 120), "corner")
expect(resize(box, .right, dv(10.3, 0)).0, r(100, 100, 210.5, 100), "snaps to pixel")
expect(resize(r(-500, 100, 200, 100), .right, dv(10.3, 0), on: one).0.width, 210, "snaps to 1x pixel")
expect(resize(box, .right, dv(-250, 0)).0, r(50, 100, 50, 100), "flip rect")
expect(resize(box, .right, dv(-250, 0)).1, .left, "flip handle")
expect(resize(box, .topLeft, dv(300, -300)).1, .bottomRight, "corner flips both")
expect(resize(box, .right, dv(-200, 0)).0, r(100, 100, 0.5, 100), "minimum one pixel")
expect(resize(box, .left, dv(200, 0)).0, r(299.5, 100, 0.5, 100), "minimum one pixel left")
expect(resize(box, .right, dv(9999, 0)).0, r(100, 100, 1340, 100), "clamps to display")
expect(resize(r(0, 0, 100, 100), .left, dv(-50, 0)).0, r(0, 0, 100, 100), "already at edge")
expect(resize(r(1439.5, 0, 0.5, 100), .left, dv(0.5, 0)).0.width, 0.5, "minimum at edge stays on display")

// Locked ratio 2:1
expect(resize(box, .topRight, dv(100, 0), ratio: 2).0, r(100, 100, 300, 150), "corner keeps opposite corner")
expect(resize(box, .bottomLeft, dv(0, -50), ratio: 2).0, r(0, 50, 300, 150), "bottom left corner")
expect(resize(box, .right, dv(100, 0), ratio: 2).0, r(100, 75, 300, 150), "edge keeps opposite middle")
expect(resize(box, .top, dv(0, 50), ratio: 2).0, r(50, 100, 300, 150), "top edge")
expect(resize(box, .topRight, dv(9999, 9999), ratio: 2).0, r(100, 100, 1340, 670), "corner hits edge, ratio holds")
expect(resize(box, .right, dv(9999, 0), ratio: 2).0, r(100, 0, 600, 300), "edge limited by centred height")
expect(resize(box, .topRight, dv(-300, -150), ratio: 2).0, r(0, 50, 100, 50), "locked flip")
expect(resize(box, .topRight, dv(-300, -150), ratio: 2).1, .bottomLeft, "locked flip handle")
let tiny = resize(box, .topRight, dv(-200, -100), ratio: 2).0
expect(tiny.size, CGSize(width: 1, height: 0.5), "locked minimum")

// State machine
var state = SelectionState(displays: [hd, one])
expect(state.mode, .idle, "starts idle")
state.press(at: pt(100, 100), display: 0)
state.drag(to: pt(101, 101))
expect(state.rect, nil, "below threshold")
state.drag(to: pt(300.2, 200.2))
expect(state.isDrawingNew, true, "dragging new")
expect(state.rect, r(100, 100, 200, 100), "new rect snapped")
state.release(at: pt(300.2, 200.2), window: r(0, 0, 9, 9))
expect(state.mode, .adjusted, "adjusted")
expect(state.rect, r(100, 100, 200, 100), "drag ignores window")

state.press(at: pt(200, 150), display: 0)
for step in 1...200 { state.drag(to: pt(200 + CGFloat(step) * 0.37, 150)) }
state.drag(to: pt(210, 160))
expect(state.rect, r(110, 110, 200, 100), "move from mouse-down, no drift")
state.release(at: pt(210, 160), window: nil)

state.press(at: pt(310, 160), display: 0)
for step in 1...300 { state.drag(to: pt(310 - CGFloat(step), 160)) }
state.drag(to: pt(310, 160))
expect(state.rect, r(110, 110, 200, 100), "resize back after flip, no drift")
state.release(at: pt(310, 160), window: nil)

state.press(at: pt(900, 500), display: 0)
state.release(at: pt(900, 500), window: nil)
expect(state.rect, r(110, 110, 200, 100), "click on empty keeps selection")

state.nudge(dv(-1, 10))
expect(state.rect, r(109, 120, 200, 100), "nudge")
state.nudge(dv(-500, 0))
expect(state.rect, r(0, 120, 200, 100), "nudge clamps")

state.toggleRatioLock()
expect(state.ratio, 2, "lock")
state.press(at: pt(200, 220), display: 0)
state.drag(to: pt(300, 270))
expect(state.ratio, 2, "lock survives resize")
state.release(at: pt(300, 270), window: nil)
state.press(at: pt(-500, 100), display: 1)
expect(state.ratio, 2, "press alone keeps lock")
state.drag(to: pt(300, 200))
expect(state.ratio, nil, "new selection unlocks")
expect(state.display, 1, "other display")
expect(state.rect, r(-500, 100, 500, 100), "stays on the display it began on")
state.release(at: pt(300, 200), window: nil)

state.press(at: pt(900, 500), display: 0)
state.release(at: pt(900, 500), window: r(800, 400, 200, 200))
expect(state.rect, r(800, 400, 200, 200), "click selects window")
state.select(primary, display: 0)
expect(state.rect, primary, "full display")
state.clear()
expect(state.mode, .idle, "clear")
expect(state.hasSomethingToClear, false, "nothing left")
state.press(at: pt(5, 5), display: 0)
expect(state.hasSomethingToClear, true, "a press counts")

// Pixel under a point matches the crop
func pixel(_ p: CGPoint, _ right: Bool, _ top: Bool) -> String {
    let v = G.pixel(at: p, insideRight: right, insideTop: top, screen: hd, imageWidth: 2880, imageHeight: 1800)!
    return "\(v.x),\(v.y)"
}
let chosen = r(10, 20, 100, 50)
let crop = G.pixelCrop(chosen, screenFrame: primary, imageWidth: 2880, imageHeight: 1800)!
expect(pixel(pt(10, 70), false, true), "\(Int(crop.minX)),\(Int(crop.minY))", "top left pixel")
expect(pixel(pt(110, 20), true, false), "\(Int(crop.maxX) - 1),\(Int(crop.maxY) - 1)", "bottom right pixel")
expect(pixel(pt(1440, 0), false, true), "2879,1799", "clamped at far corner")
expect(pixel(pt(0, 900), false, true), "0,0", "origin")

// Label and toolbar never overlap or leave the display
let label = CGSize(width: 110, height: 24)
func place(_ sel: CGRect) -> (CGRect, CGRect) {
    let tool = CGRect(origin: G.toolbarOrigin(selection: sel, toolbar: bar, container: bounds), size: bar)
    let origin = G.labelOrigin(selection: sel, label: label, obstacles: [tool], container: bounds)
    return (CGRect(origin: origin, size: label), tool)
}
expect(place(r(200, 200, 400, 300)).0.origin, pt(200, 508), "label above")
expect(place(primary).0.origin, pt(8, 868), "label inside for full display")
var bad = 0
for x in stride(from: CGFloat(0), through: 1400, by: 50) {
    for y in stride(from: CGFloat(0), through: 860, by: 20) {
        for w in [CGFloat(1), 40, 120, 500, 1440] {
            for h in [CGFloat(1), 30, 60, 400, 900] {
                let (l, t) = place(r(x, y, min(w, 1440 - x), min(h, 900 - y)))
                if l.intersects(t) || !bounds.contains(l) || !bounds.contains(t) { bad += 1 }
            }
        }
    }
}
expect(bad, 0, "label/toolbar overlap or off screen")

// Magnifier placement
let glass = CGSize(width: 120, height: 124)
expect(G.magnifierOrigin(pointer: pt(500, 500), size: glass, container: bounds), pt(520, 356), "magnifier")
expect(G.magnifierOrigin(pointer: pt(1430, 10), size: glass, container: bounds), pt(1290, 30), "magnifier flips")

// Last region
let region = LastRegion(displayUUID: "A", selection: r(100, 700, 200, 100), screenFrame: primary)
expect(region.rect(in: primary), r(100, 700, 200, 100), "restores")
expect(region.rect(in: left), r(-1820, 780, 200, 100), "relative to the display's top left")
expect(region.rect(in: r(0, 0, 250, 80)), r(50, 0, 200, 80), "clamped to smaller display")
let store = UserDefaults(suiteName: suite)!
let remembered = ScreenshotSettings(defaults: store)
expect(remembered.lastRegion, nil, "no region yet")
remembered.lastRegion = region
expect(remembered.lastRegion, region, "region stored")
store.removePersistentDomain(forName: suite)

// Colour is reported in sRGB
func solid(_ space: CFString, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
    let c = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: space)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(colorSpace: CGColorSpace(name: space)!, components: [red, green, blue, 1])!)
    c.fill(r(0, 0, 4, 4))
    return c.makeImage()!
}
expect(PixelColor.hex(of: solid(CGColorSpace.sRGB, 1, 0.5019608, 0), x: 1, y: 1), "#FF8000", "sRGB hex")
let p3 = PixelColor.hex(of: solid(CGColorSpace.displayP3, 0.5, 0.25, 0.25), x: 0, y: 0)
expect(p3 != "#804040" && p3 != nil, true, "P3 converted to sRGB (\(p3 ?? "nil"))")

// ---- Marks ----

let red4 = MarkStyle(color: .red, size: 4)
func mark(_ shape: MarkShape, _ id: Int = 1, _ style: MarkStyle = red4) -> Annotation {
    Annotation(id: id, shape: shape, style: style)
}
let sel = r(0, 0, 400, 300)

// Hit testing: stroke only, topmost wins, text by box
let square = mark(.rectangle(r(100, 100, 100, 100)))
expect(AnnotationGeometry.hit(pt(100, 150), square), true, "rect edge")
expect(AnnotationGeometry.hit(pt(107, 150), square), true, "rect within tolerance")
expect(AnnotationGeometry.hit(pt(150, 150), square), false, "rect middle is empty")
let oval = mark(.ellipse(r(100, 100, 100, 60)))
expect(AnnotationGeometry.hit(pt(200, 130), oval), true, "ellipse edge")
expect(AnnotationGeometry.hit(pt(150, 130), oval), false, "ellipse middle")
expect(AnnotationGeometry.hit(pt(102, 102), oval), false, "ellipse box corner")
let line = mark(.line(pt(0, 0), pt(100, 100)))
expect(AnnotationGeometry.hit(pt(50, 55), line), true, "line near")
expect(AnnotationGeometry.hit(pt(50, 80), line), false, "line far")
let words = mark(.text(origin: pt(50, 200), string: "Hello"), 3, MarkStyle(color: .red, size: 20))
expect(AnnotationGeometry.hit(pt(60, 190), words), true, "text box")
expect(AnnotationGeometry.hit(pt(60, 210), words), false, "above text")
expect(AnnotationGeometry.topmost(at: pt(100, 100), in: [square, mark(.line(pt(0, 100), pt(200, 100)), 2)]), 2, "topmost")
expect(AnnotationGeometry.handle(at: pt(201, 199), of: square), .box(.topRight), "corner handle")
expect(AnnotationGeometry.handle(at: pt(100, 100), of: line), .end, "line end handle")
expect(AnnotationGeometry.handles(line).count, 2, "two line handles")

// Move, resize, constraints
expect(AnnotationGeometry.moved(line, by: dv(5, -5)).shape, .line(pt(5, -5), pt(105, 95)), "move line")
expect(AnnotationGeometry.resized(square, handle: .box(.right), by: dv(50, 9), constrain: false).shape,
       .rectangle(r(100, 100, 150, 100)), "resize rect")
expect(AnnotationGeometry.resized(square, handle: .box(.right), by: dv(-150, 0), constrain: false).shape,
       .rectangle(r(50, 100, 50, 100)), "resize flips")
expect(AnnotationGeometry.resized(line, handle: .start, by: dv(10, 0), constrain: false).shape,
       .line(pt(10, 0), pt(100, 100)), "drag line start")
expect(AnnotationGeometry.resized(mark(.freehand([pt(0, 0), pt(5, 10), pt(10, 0)])), handle: .box(.right),
                                  by: dv(10, 0), constrain: false).shape,
       .freehand([pt(0, 0), pt(10, 10), pt(20, 0)]), "scale stroke")
let area = r(0, 0, 200, 100)
expect(AnnotationGeometry.drawingEnd(from: pt(10, 10), to: pt(60, 30), tool: .rectangle, constrain: true, bounds: area),
       pt(60, 60), "square")
expect(AnnotationGeometry.drawingEnd(from: pt(10, 10), to: pt(190, 30), tool: .ellipse, constrain: true, bounds: area),
       pt(100, 100), "circle fits the selection")
expect(AnnotationGeometry.drawingEnd(from: pt(0, 0), to: pt(100, 8), tool: .line, constrain: true, bounds: area),
       pt(100, 0), "horizontal")
let diagonal = AnnotationGeometry.drawingEnd(from: pt(0, 0), to: pt(180, 150), tool: .arrow, constrain: true, bounds: area)
expect([diagonal.x.rounded(), diagonal.y.rounded()], [100, 100], "45 degrees, kept inside")
expect(AnnotationGeometry.drawingEnd(from: pt(10, 10), to: pt(999, -5), tool: .rectangle, constrain: false, bounds: area),
       pt(200, 0), "clamped to selection")

// Arrow head
let head = AnnotationGeometry.arrowHead(from: pt(0, 0), to: pt(100, 0), size: 4)
expect(head[0], pt(100, 0), "tip is the end point")
expect(head[1].x, 80, "head length grows with size")
expect(AnnotationGeometry.arrowHead(from: pt(0, 0), to: pt(10, 0), size: 4)[1].x, 4, "short arrow, short head")

// Gestures and undo/redo
var draw = DrawingState()
func gesture(_ from: CGPoint, _ to: CGPoint, constrain: Bool = false) {
    draw.beginDraw(at: from)
    for i in 1...20 {
        let t = CGFloat(i) / 20
        draw.drag(to: pt(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t), constrain: constrain, bounds: sel)
    }
    draw.endGesture(at: to, constrain: constrain, bounds: sel)
}
draw.choose(.rectangle)
gesture(pt(10, 10), pt(11, 11))
expect(draw.marks.count, 0, "tiny drag leaves nothing")
expect(draw.document.canUndo, false, "and no step")
gesture(pt(10, 10), pt(110, 60))
expect(draw.marks.count, 1, "rectangle drawn")
expect(draw.selectedID, draw.marks[0].id, "new mark selected")
expect(draw.tool, .rectangle, "tool stays")
draw.undo()
expect(draw.marks.count, 0, "one step per gesture")
expect(draw.selectedID, nil, "selection dropped with the mark")
draw.redo()
expect(draw.marks.count, 1, "redo")
let id = draw.marks[0].id
draw.beginMove(id, at: pt(10, 10))
draw.drag(to: pt(30, 30), constrain: false, bounds: sel)
draw.drag(to: pt(10, 10), constrain: false, bounds: sel)
draw.endGesture(at: pt(10, 10), constrain: false, bounds: sel)
draw.undo()
expect(draw.marks.count, 0, "a move that changes nothing adds no step")
draw.redo()
draw.beginMove(id, at: pt(10, 10))
for i in 1...50 { draw.drag(to: pt(10 + CGFloat(i), 10), constrain: false, bounds: sel) }
draw.endGesture(at: pt(60, 10), constrain: false, bounds: sel)
expect(draw.marks[0].shape, .rectangle(r(60, 10, 100, 50)), "moved")
draw.undo()
expect(draw.marks[0].shape, .rectangle(r(10, 10, 100, 50)), "move is one step")
expect(draw.document.canRedo, true, "can redo")
draw.select(draw.marks[0].id)
draw.setColor(.blue)
expect(draw.document.canRedo, false, "new edit clears redo")
expect(draw.marks[0].style.color, .blue, "recoloured")
for v in 5...12 { draw.setSize(CGFloat(v), finished: false) }
draw.setSize(12, finished: true)
draw.undo()
expect(draw.marks[0].style.size, 4, "slider drag is one step")
expect(draw.marks[0].style.color, .blue, "colour step is separate")
expect(draw.sizes[.rectangle], 12, "size remembered per tool")
expect(draw.style(for: .ellipse).size, 4, "other tool unaffected")
draw.select(draw.marks[0].id)
draw.nudge(dv(1, 0), repeating: false)
draw.nudge(dv(1, 0), repeating: true)
draw.nudge(dv(1, 0), repeating: true)
draw.undo()
expect(draw.marks[0].shape, .rectangle(r(10, 10, 100, 50)), "held arrow key is one step")
draw.select(draw.marks[0].id)
draw.deleteSelected()
expect(draw.marks.count, 0, "delete")
draw.undo()
expect(draw.marks.count, 1, "undo delete")
draw.beginDraw(at: pt(5, 5))
draw.drag(to: pt(90, 90), constrain: false, bounds: sel)
expect(draw.visibleMarks.count, 2, "preview while drawing")
draw.abortGesture()
expect(draw.visibleMarks.count, 1, "abort")
draw.choose(.rectangle)
expect(draw.tool, .select, "same tool again returns to selection")

draw.choose(.pencil)
gesture(pt(20, 20), pt(20, 20))
if case .freehand(let points) = draw.marks.last!.shape { expect(points.count, 1, "click makes a dot") }
draw.dropDot(at: pt(20, 20))
expect(draw.marks.count, 1, "double-click removes the dot")
draw.beginDraw(at: pt(0, 0))
for i in 1...100 { draw.drag(to: pt(CGFloat(i) * 0.1, 0), constrain: false, bounds: sel) }
draw.endGesture(at: pt(10.05, 0), constrain: false, bounds: sel)
if case .freehand(let points) = draw.marks.last!.shape {
    expect(points.count < 12, true, "dense points thinned")
    expect([points.first!, points.last!], [pt(0, 0), pt(10.05, 0)], "endpoints exact")
}

let textStyle = MarkStyle(color: .red, size: 20)
let before = draw.marks.count
draw.commitText(id: nil, origin: pt(50, 50), string: "  \n", style: textStyle)
expect(draw.marks.count, before, "blank text not added")
draw.commitText(id: nil, origin: pt(50, 50), string: "hi", style: textStyle)
let textID = draw.marks.last!.id
draw.commitText(id: textID, origin: pt(50, 50), string: "hello", style: textStyle)
draw.undo()
expect(draw.marks.last!.shape, .text(origin: pt(50, 50), string: "hi"), "one step per text edit")
draw.commitText(id: textID, origin: pt(50, 50), string: "", style: textStyle)
expect(draw.marks.count, before, "emptied text removed")
expect(AnnotationRenderer.textSize("a\nb", fontSize: 20).height > AnnotationRenderer.textSize("a", fontSize: 20).height * 1.8,
       true, "two lines")

// Style memory
let memory = UserDefaults(suiteName: suite)!
let styles = ScreenshotSettings(defaults: memory)
expect(styles.markColor, .red, "default colour")
styles.markColor = .pink
styles.markSizes = [.text: 33]
expect(styles.markColor, .pink, "colour stored")
expect(styles.markSizes[.text], 33, "size stored")
memory.removePersistentDomain(forName: suite)

// ---- Rendered export at 1x and 2x ----

/// Gray image of a 200×100 pt display.
func screen(_ scale: Int) -> CGImage {
    let c = CGContext(data: nil, width: 200 * scale, height: 100 * scale, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [0.5, 0.5, 0.5, 1])!)
    c.fill(r(0, 0, CGFloat(200 * scale), CGFloat(100 * scale)))
    return c.makeImage()!
}

/// Red test at a top-left pixel.
struct Pixels {
    let data: [UInt8]
    let width: Int
    init(_ image: CGImage) {
        width = image.width
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let c = CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                          bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: r(0, 0, CGFloat(image.width), CGFloat(image.height)))
        data = bytes
    }
    func isRed(_ x: Int, _ y: Int) -> Bool {
        let i = (y * width + x) * 4
        return data[i] > 170 && data[i + 1] < 90 && data[i + 2] < 90
    }
    func redCount(_ xs: Range<Int>, _ ys: Range<Int>) -> Int {
        ys.reduce(0) { sum, y in sum + xs.filter { isRed($0, y) }.count }
    }
}

for scale in [1, 2] {
    let s = CGFloat(scale)
    let full = screen(scale)
    // Selection (points, bottom-left origin) x 40…160, y 20…80
    let selection = r(40, 20, 120, 60)
    let crop = G.pixelCrop(selection, screenFrame: r(0, 0, 200, 100),
                           imageWidth: full.width, imageHeight: full.height)!
    let cropped = full.cropping(to: crop)!
    func export(_ marks: [Annotation]) -> CGImage {
        AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: full.height, scale: s, marks: marks)!
    }
    // A horizontal line at y = 70 pt is 10 pt below the selection's top.
    let lined = export([mark(.line(pt(60, 70), pt(100, 70)))])
    expect([lined.width, lined.height], [120 * scale, 60 * scale], "\(scale)x size unchanged")
    let px = Pixels(lined)
    expect(px.isRed(40 * scale, 10 * scale), true, "\(scale)x line where expected")
    expect(px.isRed(40 * scale, 50 * scale), false, "\(scale)x not mirrored vertically")
    expect(px.isRed(90 * scale, 10 * scale), false, "\(scale)x ends where expected")
    expect(px.isRed(10 * scale, 10 * scale), false, "\(scale)x starts where expected")

    // Outline rect: left edge at x = 50 pt → 10 pt into the crop.
    let boxed = Pixels(export([mark(.rectangle(r(50, 30, 40, 20)))]))
    expect(boxed.isRed(10 * scale, 40 * scale), true, "\(scale)x rect left edge")
    expect(boxed.isRed(30 * scale, 40 * scale), false, "\(scale)x rect middle untouched")

    // Marks outside the selection are clipped away.
    let outside = Pixels(export([mark(.line(pt(0, 5), pt(200, 5)))]))
    expect(outside.redCount(0..<(120 * scale), 0..<(60 * scale)), 0, "\(scale)x clipped")

    // "L" is upright: ink along the bottom and left, none at top right.
    let style = MarkStyle(color: .red, size: 40)
    let size = AnnotationRenderer.textSize("L", fontSize: 40)
    let letter = Pixels(export([mark(.text(origin: pt(60, 75), string: "L"), 1, style)]))
    let left = 20 * scale, top = 5 * scale
    let w = Int(size.width) * scale, h = Int(size.height) * scale
    let columns = (left..<(left + w)).filter { x in letter.redCount(x..<(x + 1), top..<(top + h)) > 0 }
    let rows = (top..<(top + h)).filter { y in letter.redCount(left..<(left + w), y..<(y + 1)) > 0 }
    expect(columns.isEmpty || rows.isEmpty, false, "\(scale)x text drawn inside its box")
    if let x0 = columns.first, let x1 = columns.last, let y0 = rows.first, let y1 = rows.last {
        let midX = (x0 + x1) / 2, midY = (y0 + y1) / 2
        expect(letter.redCount(x0..<midX, y0..<midY) > 0, true, "\(scale)x L has a stem top left")
        expect(letter.redCount((midX + 1)..<(x1 + 1), y0..<midY), 0, "\(scale)x L empty top right")
        expect(letter.redCount((midX + 1)..<(x1 + 1), midY..<(y1 + 1)) > 0, true, "\(scale)x L foot bottom right")
    }
}

// Display P3 captures stay P3
let p3Screen = solid(CGColorSpace.displayP3, 0.5, 0.5, 0.5)
let p3Out = AnnotationRenderer.export(cropped: p3Screen, crop: r(0, 0, 4, 4), imageHeight: 4, scale: 1, marks: [])!
expect(p3Out.colorSpace?.name as String?, CGColorSpace.displayP3 as String, "colour space kept")

print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
