//
//  Assertion runner for Sources/ScreenshotCore (run with scripts/test.sh).
//

import AppKit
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

// MARK: Phase 4

/// RGB of every pixel, read in the image's own colour space.
struct Raw {
    let width: Int, height: Int
    var data: [UInt8]
    init(_ image: CGImage) {
        width = image.width
        height = image.height
        data = [UInt8](repeating: 0, count: width * height * 4)
        let w = width, h = height
        data.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: FrozenImage.colorSpace(of: image),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                .draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }
    subscript(x: Int, y: Int) -> [Int] {
        let i = (y * width + x) * 4
        return [Int(data[i]), Int(data[i + 1]), Int(data[i + 2]), Int(data[i + 3])]
    }
}

/// Every pixel different from its neighbours, so any leak is visible.
func noise(_ width: Int, _ height: Int, space name: CFString) -> CGImage {
    var state: UInt32 = 12345
    var data = [UInt8](repeating: 255, count: width * height * 4)
    for i in 0..<data.count where i % 4 != 3 {
        state = state &* 1103515245 &+ 12345
        data[i] = UInt8(truncatingIfNeeded: state >> 16)
    }
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                   space: CGColorSpace(name: name)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: CGDataProvider(data: Data(data) as CFData)!, decode: nil,
                   shouldInterpolate: false, intent: .defaultIntent)!
}

expect(FrozenImage.edges(length: 100, block: 10).count, 11, "even blocks")
expect(FrozenImage.edges(length: 101, block: 10).suffix(2), [90, 101], "1 px remainder joins the last block")
expect(FrozenImage.edges(length: 5, block: 10), [0, 5], "image smaller than a block")

/// The block average computed independently of FrozenImage.
func average(_ source: Raw, block: Int, x: Int, y: Int) -> [Int] {
    func span(_ v: Int, _ length: Int) -> Range<Int> {
        let index = min(v / block, max(1, length / block) - 1)
        return index * block..<(index == max(1, length / block) - 1 ? length : (index + 1) * block)
    }
    var sum = [0, 0, 0], n = 0
    for j in span(y, source.height) {
        for i in span(x, source.width) {
            let p = source[i, j]
            for c in 0..<3 { sum[c] += p[c] }
            n += 1
        }
    }
    return [(sum[0] + n / 2) / n, (sum[1] + n / 2) / n, (sum[2] + n / 2) / n, 255]
}

for (scale, space) in [(1, CGColorSpace.sRGB), (2, CGColorSpace.displayP3)] {
    let s = CGFloat(scale)
    let bounds = r(0, 0, 200, 100)
    // Widths that leave a remainder for both block sizes.
    let full = noise(200 * scale + 1, 100 * scale + 1, space: space)
    let width = CGFloat(full.width) / s, height = CGFloat(full.height) / s
    let frozen = FrozenImage(image: full, scale: s)
    let source = Raw(full)
    let selection = r(10, 5, width - 10, 80)
    let crop = G.pixelCrop(selection, screenFrame: r(0, 0, width, height),
                           imageWidth: full.width, imageHeight: full.height)!
    let cropped = full.cropping(to: crop)!
    func export(_ marks: [Annotation]) -> Raw {
        Raw(AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: full.height,
                                      scale: s, marks: marks, frozen: frozen)!)
    }
    _ = bounds

    // Fractional rects, one reaching the image's right edge, two overlapping
    // with different block sizes; the later one wins in the overlap.
    let areas: [(CGRect, CGFloat)] = [(r(20.3, 20.6, 60.2, 30.5), 12), (r(70.7, 40.2, 40.1, 25.3), 8),
                                      (r(width - 33.4, 10.5, 33.4, 30), 12)]
    let marks = areas.enumerated().map {
        mark(.pixelate($0.element.0), $0.offset + 1, MarkStyle(color: .red, size: $0.element.1))
    }
    let out = export(marks)
    var wrong = 0, covered = 0, leaked = 0, untouched = 0
    for y in 0..<out.height {
        for x in 0..<out.width {
            let sx = x + Int(crop.minX), sy = y + Int(crop.minY)
            // A pixel is covered when a mark touches any part of it.
            let cell = r(CGFloat(sx) / s, CGFloat(full.height - sy - 1) / s, 1 / s, 1 / s)
            var expected = source[sx, sy]
            var isCovered = false
            for (rect, size) in areas where rect.intersects(cell) {
                expected = average(source, block: Int(size) * scale, x: sx, y: sy)
                isCovered = true
            }
            if isCovered {
                covered += 1
                if out[x, y] == source[sx, sy] { leaked += 1 }
            } else { untouched += 1 }
            if out[x, y] != expected { wrong += 1 }
        }
    }
    expect(wrong, 0, "\(scale)x every pixel is its block average or untouched")
    expect(covered > 1000 && untouched > 1000, true, "\(scale)x both kinds checked")
    expect(leaked, 0, "\(scale)x no original pixel left in a pixelated area")

    // The grid belongs to the image: moving a mark changes no shared pixel.
    let first = export([mark(.pixelate(r(30, 30, 50, 30)), 1, MarkStyle(color: .red, size: 12))])
    let shifted = export([mark(.pixelate(r(33.5, 31, 50, 30)), 1, MarkStyle(color: .red, size: 12))])
    let shared = G.pixelCrop(r(34, 32, 40, 20), screenFrame: r(0, 0, width, height),
                             imageWidth: full.width, imageHeight: full.height)!
    var moved = 0
    for y in Int(shared.minY)..<Int(shared.maxY) {
        for x in Int(shared.minX)..<Int(shared.maxX) {
            let ox = x - Int(crop.minX), oy = y - Int(crop.minY)
            if first[ox, oy] != shifted[ox, oy] { moved += 1 }
        }
    }
    expect(moved, 0, "\(scale)x no shimmer when moved")

    // A block size under the minimum is raised to it.
    expect(export([mark(.pixelate(r(30, 30, 50, 30)), 1, MarkStyle(color: .red, size: 1))]).data,
           export([mark(.pixelate(r(30, 30, 50, 30)), 1, MarkStyle(color: .red, size: 8))]).data,
           "\(scale)x minimum block")

    // Marks draw over pixelation even when drawn first.
    let over = export([mark(.line(pt(20, 45), pt(100, 45))),
                       mark(.pixelate(r(20, 30, 60, 30)), 2, MarkStyle(color: .red, size: 12))])
    let overPixel = over[Int(40 * s) - Int(crop.minX), Int((height - 45) * s) - Int(crop.minY)]
    expect(overPixel[0] > 180 && overPixel[1] < 70, true, "\(scale)x line stays above pixelation (\(overPixel))")

    // Missing source image: no export rather than an unpixelated one.
    expect(AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: full.height, scale: s,
                                     marks: marks) == nil, true, "\(scale)x no export without the source")

    // Highlight: two overlapping holes, darkened once outside their union.
    let holes = [r(30, 20, 50, 40), r(60, 40, 60.4, 30)]
    let lit = export(holes.enumerated().map { mark(.highlight($0.element), $0.offset + 1) })
    var bad = 0, dark = 0, bright = 0
    for y in 0..<lit.height {
        for x in 0..<lit.width {
            let sx = x + Int(crop.minX), sy = y + Int(crop.minY)
            let cell = r(CGFloat(sx) / s, CGFloat(full.height - sy - 1) / s, 1 / s, 1 / s)
            let inside = holes.contains { $0.intersects(cell) }
            let original = source[sx, sy], got = lit[x, y]
            if inside {
                bright += 1
                if got != original { bad += 1 }
            } else {
                dark += 1
                if (0..<3).contains(where: { abs(got[$0] * 2 - original[$0]) > 3 }) || got[3] != 255 { bad += 1 }
            }
        }
    }
    expect(bad, 0, "\(scale)x darkened by half, once, outside the union")
    expect(dark > 1000 && bright > 1000, true, "\(scale)x both kinds checked (highlight)")

    // Order: pixelated, then darkened, then marks at full strength.
    let stacked = export([mark(.line(pt(20, 15), pt(100, 15))), mark(.highlight(r(120, 20, 20, 20)), 2),
                          mark(.pixelate(r(30, 30, 40, 20)), 3, MarkStyle(color: .red, size: 12))])
    let lx = Int(50 * s) - Int(crop.minX), ly = Int((height - 15) * s) - Int(crop.minY)
    expect(stacked[lx, ly][0] > 200, true, "\(scale)x marks are not darkened")
    let px = Int(50 * s), py = Int((height - 40) * s)
    let blockValue = average(source, block: 12 * scale, x: px, y: py)
    let got = stacked[px - Int(crop.minX), py - Int(crop.minY)]
    expect((0..<3).allSatisfy { abs(got[$0] * 2 - blockValue[$0]) <= 3 }, true, "\(scale)x pixelation is darkened")

    // A flat highlight darkens nothing.
    expect(export([mark(.highlight(r(30, 30, 40, 1)))]).data, export([]).data, "\(scale)x tiny highlight ignored")
}

// Text under pixelation: black on white, at a normal UI size.
for scale in [1, 2] {
    let s = CGFloat(scale)
    func render(_ text: String) -> CGImage {
        let context = CGContext(data: nil, width: 240 * scale, height: 48 * scale, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 240 * scale, height: 48 * scale))
        context.scaleBy(x: s, y: s)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13),
                                                      .foregroundColor: NSColor.black])
            .draw(at: CGPoint(x: 8, y: 16))
        NSGraphicsContext.current = nil
        return context.makeImage()!
    }
    let image = render("secret 4921 8837")
    let out = Raw(AnnotationRenderer.export(
        cropped: image, crop: r(0, 0, 240 * s, 48 * s), imageHeight: image.height, scale: s,
        marks: [mark(.pixelate(r(0, 0, 240, 48)), 1, MarkStyle(color: .red, size: 12))],
        frozen: FrozenImage(image: image, scale: s))!)
    let before = Raw(image)
    var inkBefore = 0, darkest = 255
    for y in 0..<out.height {
        for x in 0..<out.width {
            if before[x, y][0] < 80 { inkBefore += 1 }
            darkest = min(darkest, out[x, y][0])
        }
    }
    expect(inkBefore > 50, true, "\(scale)x text was there")
    expect(darkest > 100, true, "\(scale)x no glyph-dark pixel survives (darkest \(darkest))")
    if let folder = ProcessInfo.processInfo.environment["MBC_SHOTS"] {
        let url = URL(fileURLWithPath: folder).appendingPathComponent("text\(scale)x.png")
        let result = AnnotationRenderer.export(
            cropped: image, crop: r(0, 0, 240 * s, 48 * s), imageHeight: image.height, scale: s,
            marks: [mark(.pixelate(r(0, 0, 120, 48)), 1, MarkStyle(color: .red, size: 12))],
            frozen: FrozenImage(image: image, scale: s))!
        let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(target, result, nil)
        _ = CGImageDestinationFinalize(target)
    }
}

// Numbering follows the order of the markers through add, delete, undo, redo.
var steps = DrawingState()
steps.choose(.number)
func place(_ x: CGFloat) {
    steps.beginDraw(at: pt(x, 20))
    steps.endGesture(at: pt(x, 20), constrain: false, bounds: r(0, 0, 200, 100))
}
func order() -> [Int] {
    let numbers = AnnotationGeometry.numbers(steps.visibleMarks)
    return steps.visibleMarks.map { numbers[$0.id]! }
}
place(20); place(60); place(100)
expect(order(), [1, 2, 3], "numbered as added")
let second = steps.marks[1].id, third = steps.marks[2].id
steps.select(second)
steps.deleteSelected()
expect(order(), [1, 2], "no gap after delete")
expect(AnnotationGeometry.numbers(steps.marks)[third], 2, "later marker renumbered")
steps.undo()
expect(AnnotationGeometry.numbers(steps.marks)[third], 3, "undo restores the number")
steps.redo()
expect(order(), [1, 2], "redo")
steps.undo(); steps.undo()
expect(order(), [1, 2], "undo an add")
place(140)
expect(order(), [1, 2, 3], "add after undo")
steps.beginDraw(at: pt(20, 50))
steps.drag(to: pt(500, 70), constrain: false, bounds: r(0, 0, 200, 100))
expect(order(), [1, 2, 3, 4], "marker being placed already numbered")
steps.endGesture(at: pt(80, 70), constrain: false, bounds: r(0, 0, 200, 100))
expect(steps.marks.last!.shape, .number(pt(80, 70)), "drag positions the marker")
expect(AnnotationGeometry.handles(steps.marks.last!).count, 0, "no resize handles")
steps.setSize(40, finished: true)
expect(AnnotationGeometry.frame(steps.selected!).width, 40, "size control is the diameter")

expect(AnnotationRenderer.digitColor(on: .white).components![0], 0, "black on white")
expect(AnnotationRenderer.digitColor(on: .red).components![0], 1, "white on red")
expect(AnnotationRenderer.digitColor(on: .gold).components![0], 0, "black on gold")
expect(AnnotationRenderer.digitColor(on: .black).components![0], 1, "white on black")

// Hit testing follows what is on top, not the order of drawing.
let note = mark(.line(pt(20, 40), pt(100, 40)), 1)
let blur = mark(.pixelate(r(20, 20, 80, 40)), 2, MarkStyle(color: .red, size: 12))
let glow = mark(.highlight(r(40, 30, 40, 20)), 3, MarkStyle(color: .red, size: 1))
let layered = [note, glow, blur]
expect(AnnotationGeometry.topmost(at: pt(60, 40), in: layered), 1, "line above highlight and pixelation")
expect(AnnotationGeometry.topmost(at: pt(60, 30), in: layered), 3, "highlight border above pixelation")
expect(AnnotationGeometry.topmost(at: pt(60, 23), in: layered), 2, "pixelation hit anywhere")
expect(AnnotationGeometry.topmost(at: pt(60, 40), in: [glow]), nil, "highlight inside does not block")

// Tiny areas, flattening resizes, style targets.
var thin = DrawingState()
for tool in [MarkTool.pixelate, .highlight] {
    thin.choose(tool)
    thin.beginDraw(at: pt(10, 10))
    thin.endGesture(at: pt(60, 11), constrain: false, bounds: r(0, 0, 200, 100))
    expect(thin.marks.count, 0, "\(tool) thin drag ignored")
    thin.beginDraw(at: pt(10, 10))
    thin.endGesture(at: pt(60, 40), constrain: true, bounds: r(0, 0, 200, 100))
    expect(AnnotationGeometry.frame(thin.marks[0]), r(10, 10, 50, 50), "\(tool) Shift draws a square")
    thin.beginResize(.box(Handle(dx: 1, dy: 0)), at: pt(60, 35))
    thin.endGesture(at: pt(10, 35), constrain: false, bounds: r(0, 0, 200, 100))
    expect(AnnotationGeometry.frame(thin.marks[0]).width, 50, "\(tool) flattening resize reverted")
    expect(thin.styleTarget?.tool, tool == .pixelate ? MarkTool.pixelate : nil, "\(tool) popover")
    thin.deleteSelected()
    thin.choose(.select)
}
expect(DrawingState(sizes: [.pixelate: 2]).style(for: .pixelate).size, 8, "stored size clamped")
expect(DrawingState().style(for: .pixelate).size, 12, "default block")

// MARK: Phase 5

let nameDate = Date(timeIntervalSince1970: 1_798_476_181) // 2026-12-28 16:43:01 UTC
let utc = TimeZone(identifier: "UTC")!
func named(_ template: String, scale: CGFloat = 1) -> String {
    FileNameRule.baseName(for: nameDate, template: template, scale: scale, timeZone: utc)
}
expect(named(FileNameRule.defaultTemplate), "Screenshot_2026-12-28_16-43-01", "default name")
expect(named("{year}{month}{day} {hour}.{minute}.{second} {weekday}{scale}", scale: 2),
       "20261228 16.43.01 Mon@2x", "every tag")
expect(named("a{scale}"), "a@1x", "1x tag")
expect(named("../../.hidden/a:b*c?d\"e<f>g|h%i\\j\n"), "hiddenabcdefghij", "unsafe characters and leading dots")
expect(named("  . .x "), "x", "leading dots and spaces")
expect(named(""), "Screenshot_2026-12-28_16-43-01", "empty falls back")
expect(named(" /.. "), "Screenshot_2026-12-28_16-43-01", "nothing left falls back")
expect(named("{nope} 截图"), "{nope} 截图", "unknown tags and other scripts kept")
expect(named(String(repeating: "长", count: 300)).utf8.count <= FileNameRule.maximumBytes, true, "length limited")

let oldSuite = "mbc-tests-\(ProcessInfo.processInfo.processIdentifier)"
let oldDefaults = UserDefaults(suiteName: oldSuite)!
oldDefaults.set("jpg", forKey: "screenshot.format")
let fresh = ScreenshotSettings(defaults: oldDefaults)
expect([fresh.margin, fresh.windowShadow, fresh.transparentBackground, fresh.notifies, fresh.playsSound, fresh.haptics],
       [false, true, true, true, true, true], "finishing defaults with older settings")
expect(fresh.fileNameTemplate, FileNameRule.defaultTemplate, "default rule")
expect(fresh.finishOptions.transparent, false, "jpg is never transparent")
fresh.format = .png
expect(fresh.finishOptions.transparent, true, "png follows the setting")
fresh.transparentBackground = false
expect(fresh.finishOptions.transparent, false, "setting off")
oldDefaults.removePersistentDomain(forName: oldSuite)

expect(WindowPicking.info(at: pt(5, 5), in: [WindowInfo(frame: r(0, 0, 50, 50), layer: 0, alpha: 1, id: 7)])?.id, 7,
       "picked window keeps its id")

/// A window-like image: noisy content, clear rounded corners, and translucent
/// stripes whose alpha differs from the background's (as text in a vibrant window).
func windowImage(_ w: Int, _ h: Int, radius: CGFloat) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: radius,
                     cornerHeight: radius, transform: nil))
    c.clip()
    c.draw(noise(w, h, space: CGColorSpace.sRGB), in: CGRect(x: 0, y: 0, width: w, height: h))
    c.setBlendMode(.destinationIn)
    for x in stride(from: 0, to: w, by: 2) {
        c.setFillColor(CGColor(gray: 0, alpha: x % 4 == 0 ? 0.6 : 0.9))
        c.fill(CGRect(x: x, y: 0, width: 2, height: h))
    }
    return c.makeImage()!
}

for scale in [1, 2] {
    let s = CGFloat(scale)
    let displayW = 300 * scale, displayH = 200 * scale
    let front = windowImage(100 * scale, 80 * scale, radius: 12 * s)
    let back = solid(CGColorSpace.sRGB, 0, 0, 1)
    let frontPixels = r(40 * s, 30 * s, 100 * s, 80 * s), backPixels = r(100 * s, 90 * s, 120 * s, 70 * s)
    let composite = Finishing.composite([(front, frontPixels), (back, backPixels)], width: displayW,
                                        height: displayH, space: CGColorSpace(name: CGColorSpace.sRGB)!)!
    let raw = Raw(composite)
    expect(raw[Int(10 * s), Int(10 * s)][3], 0, "\(scale)x outside the windows is clear")
    expect(raw[Int(40 * s), Int(30 * s)][3], 0, "\(scale)x corner is clear")
    expect(raw[Int(200 * s), Int(150 * s)], [0, 0, 255, 255], "\(scale)x back window placed from the top left")
    expect(raw[Int(120 * s), Int(100 * s)] == [0, 0, 255, 255], false, "\(scale)x front window is on top")

    // Pixelate the whole front window, then run the real export and finishing.
    let base = FrozenImage(image: composite, scale: s, shapes: [frontPixels, backPixels])
    let selection = r(40, 40, 180, 130) // points, bottom-left origin
    let crop = G.pixelCrop(selection, screenFrame: r(0, 0, 300, 200), imageWidth: displayW, imageHeight: displayH)!
    let cropped = composite.cropping(to: crop)!
    let cover = mark(.pixelate(r(40, 90, 100, 80)), 1, MarkStyle(color: .red, size: 12))
    let marked = AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: displayH, scale: s,
                                           marks: [cover], frozen: base)!
    let out = Raw(marked)
    var originals = Set<[Int]>()
    for y in Int(30 * s)..<Int(110 * s) {
        for x in Int(40 * s)..<Int(140 * s) where raw[x, y][3] > 0 { originals.insert(raw[x, y]) }
    }
    var leaked = 0, soft = 0
    for y in 0..<Int(80 * s) {
        for x in 0..<Int(100 * s) {
            let p = out[x, y]
            if originals.contains(p) { leaked += 1 }
            // Away from the rounded corners everything is fully opaque.
            let corner = min(CGFloat(x), 100 * s - CGFloat(x)) < 32 * s && min(CGFloat(y), 80 * s - CGFloat(y)) < 32 * s
            if !corner && p[3] != 255 { soft += 1 }
        }
    }
    expect(leaked, 0, "\(scale)x no original window pixel in the pixelated area")
    expect(soft, 0, "\(scale)x translucent content cannot show through alpha")
    // A block is one value: the alpha stripes are gone.
    let b = 12 * scale, bx = (Int(40 * s) / b + 3) * b - Int(crop.minX), by = (Int(30 * s) / b + 3) * b - Int(crop.minY)
    expect((0..<b).allSatisfy { dx in (0..<b).allSatisfy { dy in out[bx + dx, by + dy] == out[bx, by] } }, true,
           "\(scale)x block is uniform")

    // The same with opaque content, where an untouched pixel would match, and a
    // control proving the check can fail.
    let opaque = noise(100 * scale, 80 * scale, space: CGColorSpace.sRGB)
    let whole = Finishing.composite([(opaque, frontPixels)], width: displayW, height: displayH,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!)!
    let wholeRaw = Raw(whole)
    var secret = Set<[Int]>()
    for y in Int(30 * s)..<Int(110 * s) { for x in Int(40 * s)..<Int(140 * s) { secret.insert(wholeRaw[x, y]) } }
    let windowArea = r(40, 90, 100, 80)
    let windowCrop = G.pixelCrop(windowArea, screenFrame: r(0, 0, 300, 200), imageWidth: displayW,
                                 imageHeight: displayH)!
    let part = whole.cropping(to: windowCrop)!
    func finished(_ marks: [Annotation], transparent: Bool) -> Int {
        let base = FrozenImage(image: whole, scale: s, shapes: [frontPixels])
        let content = marks.isEmpty ? part : AnnotationRenderer.export(
            cropped: part, crop: windowCrop, imageHeight: displayH, scale: s, marks: marks, frozen: base)!
        let f = Raw(Finishing.compose(content, shape: part, scale: s, shadow: .window, transparent: transparent)!)
        var count = 0
        for y in 0..<f.height { for x in 0..<f.width where secret.contains(f[x, y]) && f[x, y][0] != f[x, y][1] { count += 1 } }
        return count
    }
    let hide = [mark(.pixelate(windowArea), 1, MarkStyle(color: .red, size: 12))]
    for transparent in [true, false] {
        expect(finished(hide, transparent: transparent), 0, "\(scale)x opaque window: nothing original survives")
        expect(finished([], transparent: transparent) > 1000, true, "\(scale)x control: the check sees originals")
    }

    for transparent in [true, false] {
        for style in [ShadowStyle.window, .margin] {
            let final = Finishing.compose(marked, shape: cropped, scale: s, shadow: style, transparent: transparent)!
            let f = Raw(final)
            let left = Int(style.side) * scale, top = Int(style.top) * scale
            expect([final.width, final.height],
                   [marked.width + 2 * left, marked.height + Int(style.top + style.bottom) * scale],
                   "\(scale)x canvas grows for the shadow")
            var found = 0, shifted = 0
            for y in 0..<f.height {
                for x in 0..<f.width where originals.contains(f[x, y]) && f[x, y][0] != f[x, y][1] { found += 1 }
            }
            for y in 4..<Int(70 * s) {
                for x in Int(34 * s)..<Int(60 * s) where f[x + left, y + top] != out[x, y] { shifted += 1 }
            }
            expect(found, 0, "\(scale)x no original pixel anywhere after finishing")
            expect(shifted, 0, "\(scale)x content and marks stay aligned")
            let edge = f[0, f.height / 2]
            expect(edge[3] < 8 || !transparent, true, "\(scale)x shadow fades out before the edge (\(edge))")
            if transparent {
                let below = f[left + Int(50 * s), top + Int(80 * s) + Int(4 * s)]
                expect(below[3] > 10 && below[0] == 0 && below[2] == 0, true, "\(scale)x black shadow under the window (\(below))")
            } else {
                var clear = 0
                for y in 0..<f.height { for x in 0..<f.width where f[x, y][3] != 255 { clear += 1 } }
                expect(clear, 0, "\(scale)x opaque output")
                expect(edge, [255, 255, 255, 255], "\(scale)x white background")
                let below = f[left + Int(50 * s), top + Int(80 * s) + Int(4 * s)]
                expect(below[0] < 250 && below[0] == below[2], true, "\(scale)x grey shadow on white (\(below))")
            }
        }
    }

    // Gaps between windows: clear when transparent, white otherwise, even
    // under a highlight's darkening.
    let lit = AnnotationRenderer.export(cropped: cropped, crop: crop, imageHeight: displayH, scale: s,
                                        marks: [mark(.highlight(r(60, 100, 30, 30)))], frozen: base)!
    let gapX = Int(150 * s) - Int(crop.minX), gapY = Int(40 * s) - Int(crop.minY)
    expect(Raw(lit)[gapX, gapY][3], 0, "\(scale)x darkening leaves clear areas clear")
    let flat = Raw(Finishing.compose(lit, shape: cropped, scale: s, shadow: nil, transparent: false)!)
    expect(flat[gapX, gapY], [255, 255, 255, 255], "\(scale)x gap is white without transparency")
}

// MARK: Phase 6

typealias P = PinGeometry
expect(P.zoom(1, by: 100), 4, "zoom upper limit")
expect(P.zoom(1, by: 0.001), 0.25, "zoom lower limit")
expect(P.zoom(0.9, by: 1.3), 1, "sticks at 100% going up")
expect(P.zoom(1.2, by: 0.5), 1, "sticks at 100% going down")
expect(P.zoom(1, by: 1.5), 1.5, "leaves 100%")
let zoomed = P.frame(r(100, 100, 200, 100), base: CGSize(width: 200, height: 100), zoom: 2,
                     anchor: CGPoint(x: 150, y: 175))
expect(zoomed, r(50, 25, 400, 200), "zoom keeps the point under the pointer and the ratio")
let screens = [r(0, 0, 1440, 900), r(1440, 0, 1920, 1080)]
expect(P.reachable(r(100, 100, 200, 100), screens: screens), r(100, 100, 200, 100), "on screen stays")
expect(P.reachable(r(-190, 100, 200, 100), screens: screens), r(-152, 100, 200, 100), "pulled back from the left")
expect(P.reachable(r(100, 2000, 200, 100), screens: screens).minY <= 1080 - 48, true, "pulled back from above")
let orphan = P.reachable(r(2000, 500, 300, 200), screens: [r(0, 0, 1440, 900)])
expect(orphan, r(1392, 500, 300, 200), "after its display goes away")
expect(P.reachable(r(5, 5, 10, 10), screens: screens), r(5, 5, 10, 10), "tiny pin")

// Toolbar, popover, pin button and size label: on the display, never overlapping.
var clashes = 0, inside = 0, placements = 0
for bounds in [r(0, 0, 1440, 900), r(0, 0, 1512, 950), r(0, 0, 3440, 1440), r(0, 0, 1024, 640)] {
    let xs: [CGFloat] = [0, 3, 40, bounds.width / 2 - 100, bounds.width - 300, bounds.width - 60, bounds.width - 6]
    let ys: [CGFloat] = [0, 3, 30, 60, bounds.height / 2, bounds.height - 90, bounds.height - 40, bounds.height - 6]
    for x in xs {
        for y in ys {
            for size in [CGSize(width: 6, height: 6), CGSize(width: 250, height: 40), CGSize(width: 600, height: 300),
                         CGSize(width: bounds.width, height: bounds.height)] {
                let selection = r(x, y, size.width, size.height).intersection(bounds)
                if selection.isEmpty { continue }
                let barSize = CGSize(width: 548, height: 40)
                let bar = CGRect(origin: G.toolbarOrigin(selection: selection, toolbar: barSize, container: bounds),
                                 size: barSize)
                for anchor in [bar.minX + 27, bar.midX, bar.maxX - 250] {
                    let popoverSize = CGSize(width: 250, height: 52)
                    let popover = CGRect(origin: G.popoverOrigin(toolbar: bar, popover: popoverSize, anchorX: anchor,
                                                                 selection: selection, container: bounds),
                                         size: popoverSize)
                    let pin = CGRect(origin: G.pinOrigin(selection: selection, button: CGSize(width: 34, height: 34),
                                                         obstacles: [bar, popover], container: bounds),
                                     size: CGSize(width: 34, height: 34))
                    let labelSize = CGSize(width: 130, height: 24)
                    let label = CGRect(origin: G.labelOrigin(selection: selection, label: labelSize,
                                                             obstacles: [bar, popover, pin], container: bounds),
                                       size: labelSize)
                    let controls = [bar, popover, pin, label]
                    placements += 1
                    if controls.contains(where: { !bounds.contains($0) }) { inside += 1 }
                    for i in 0..<4 { for j in (i + 1)..<4 where controls[i].intersects(controls[j]) { clashes += 1 } }
                }
            }
        }
    }
}
expect(placements > 2000, true, "many placements (\(placements))")
expect(inside, 0, "every control stays on the display")
expect(clashes, 0, "no two controls overlap")
expect(G.pinOrigin(selection: r(200, 200, 300, 200), button: CGSize(width: 34, height: 34), obstacles: [],
                   container: r(0, 0, 1440, 900)), CGPoint(x: 508, y: 366), "pin outside the top right")
expect(G.pinOrigin(selection: r(0, 0, 1440, 900), button: CGSize(width: 34, height: 34), obstacles: [],
                   container: r(0, 0, 1440, 900)), CGPoint(x: 1398, y: 858), "pin inside for the full display")

// Line order and Chinese spacing.
func piece(_ t: String, _ x: CGFloat, _ y: CGFloat) -> TextPiece { TextPiece(string: t, box: r(x, y, 50, 20)) }
expect(TextLayout.text([piece("world", 80, 101), piece("second", 10, 70), piece("Hello", 10, 100)]),
       "Hello world\nsecond", "reading order")
expect(TextLayout.text([piece("中文", 10, 100), piece("识别", 80, 100)]), "中文识别", "no space between Chinese pieces")
expect(TextLayout.text([piece("版本", 10, 100), piece("2.0", 80, 100)]), "版本 2.0", "space before Latin text")
expect(TextLayout.text([piece("a", 10, 100), piece("b", 10, 20)]), "a\n\nb", "paragraph gap")
expect(TextLayout.tightened("你 好 ， 世 界 hello world 好"), "你好，世界 hello world 好", "spaces inside Chinese")

/// Black text on white at a normal on-screen size, 2 px per point.
func textImage(_ lines: [String]) -> CGImage {
    let width = 420, height = 30 * lines.count + 30
    let c = CGContext(data: nil, width: width * 2, height: height * 2, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: 2, y: 2)
    c.setFillColor(CGColor(gray: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    for (i, line) in lines.enumerated() {
        NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 16),
                                                      .foregroundColor: NSColor.black])
            .draw(at: CGPoint(x: 16, y: height - 34 - i * 30))
    }
    NSGraphicsContext.current = nil
    return c.makeImage()!
}
func read(_ image: CGImage) -> String {
    (try? TextRecognizer.text(in: image, using: TextRecognizer.request())) ?? "<failed>"
}
let languages = (try? TextRecognizer.request().recognitionLanguages) ?? []
expect(languages, ["zh-Hans", "zh-Hant", "en-US"], "languages supported here")
let english = read(textImage(["The quick brown fox jumps over the lazy dog.", "Invoice number 4921, due Friday."]))
expect(english, "The quick brown fox jumps over the lazy dog.\nInvoice number 4921, due Friday.", "English")
let chinese = read(textImage(["今天天气很好，我们去公园散步。", "会议时间改到下午三点。"]))
expect(chinese.filter { !$0.isPunctuation }, "今天天气很好我们去公园散步\n会议时间改到下午三点", "Simplified Chinese (\(chinese))")
let mixed = read(textImage(["请打开 Settings 页面", "版本 2.5 已经发布"]))
expect(mixed.replacingOccurrences(of: " ", with: ""), "请打开Settings页面\n版本2.5已经发布", "mixed (\(mixed))")
expect(read(textImage([])), "", "nothing to find")

// Pixelated text is not returned; the rest is.
do {
    let image = textImage(["password hunter2 secret", "public notice board"])
    let h = CGFloat(image.height) / 2
    let hidden = AnnotationRenderer.export(
        cropped: image, crop: r(0, 0, CGFloat(image.width), CGFloat(image.height)), imageHeight: image.height,
        scale: 2, marks: [mark(.pixelate(r(0, h - 40, 420, 32)), 1, MarkStyle(color: .red, size: 12))],
        frozen: FrozenImage(image: image, scale: 2))!
    let got = read(hidden).lowercased()
    expect(read(image).lowercased().contains("hunter2"), true, "control: readable before")
    expect(["password", "hunter", "secret"].contains { got.contains($0) }, false, "pixelated text not returned (\(got))")
    expect(got.contains("public notice board"), true, "other text still read")
}

// Clean-up removes only our own old files.
do {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("mbc-clean-\(UUID().uuidString)")
    let folder = root.appendingPathComponent("preview")
    let old = Date(timeIntervalSinceNow: -2 * 24 * 3600)
    func age(_ url: URL) { try! files.setAttributes([.modificationDate: old], ofItemAtPath: url.path) }
    func there(_ url: URL) -> Bool { (try? files.attributesOfItem(atPath: url.path)) != nil }
    let mine = try! PreviewFiles.write(Data([1]), baseName: "a", ext: "png", in: folder)
    let again = try! PreviewFiles.write(Data([2]), baseName: "a", ext: "png", in: folder)
    let fresh = try! PreviewFiles.write(Data([3]), baseName: "b", ext: "png", in: folder)
    expect([mine.lastPathComponent, again.lastPathComponent], ["a.png", "a-2.png"], "never overwrites")
    let foreign = folder.appendingPathComponent("foreign.png")
    try! Data([4]).write(to: foreign)
    let sub = folder.appendingPathComponent("sub")
    try! files.createDirectory(at: sub, withIntermediateDirectories: false)
    let outside = try! PreviewFiles.write(Data([5]), baseName: "outside", ext: "png", in: root.appendingPathComponent("other"))
    let link = folder.appendingPathComponent("link.png")
    try! files.createSymbolicLink(at: link, withDestinationURL: outside)
    [mine, again, foreign, sub, outside].forEach(age)
    let folderLink = root.appendingPathComponent("folderLink")
    try! files.createSymbolicLink(at: folderLink, withDestinationURL: folder)
    PreviewFiles.clean(folderLink)
    expect(there(mine), true, "a linked folder is left alone")
    PreviewFiles.clean(folder)
    expect([there(mine), there(again)], [false, false], "our old files go")
    expect([there(fresh), there(foreign), there(sub), there(link), there(outside)], [true, true, true, true, true],
           "new, foreign, folders, links and their targets stay")
    try! files.removeItem(at: root)
}

// Display P3 captures stay P3
let p3Screen = solid(CGColorSpace.displayP3, 0.5, 0.5, 0.5)
let p3Out = AnnotationRenderer.export(cropped: p3Screen, crop: r(0, 0, 4, 4), imageHeight: 4, scale: 1, marks: [])!
expect(p3Out.colorSpace?.name as String?, CGColorSpace.displayP3 as String, "colour space kept")

print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
