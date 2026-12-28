//
//  Runs the real ScrollSession with a fake stream and keys (scripts/test.sh).
//  No window is put on screen and no key is registered.
//

import AppKit

func screenshotText(_ zh: String, _ en: String) -> String { en }

var checks = 0
var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String, line: Int = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL line \(line): \(name): got \(actual), expected \(expected)")
    }
}

final class FakeSource: ScrollSource {
    var frame: ((ScrollFrame) -> Void)?
    var failed: ((String) -> Void)?
    var stops = 0
    func start(frame: @escaping (ScrollFrame) -> Void, failed: @escaping (String) -> Void) {
        self.frame = frame
        self.failed = failed
    }
    func stop() { stops += 1 }
}

final class FakeKeys: ScrollKeys {
    var available = true
    var done: (() -> Void)?
    var cancel: (() -> Void)?
    var held = false
    var releases = 0
    func register(done: @escaping () -> Void, cancel: @escaping () -> Void) -> Bool {
        self.done = done
        self.cancel = cancel
        held = true
        return available
    }
    func release() {
        held = false
        releases += 1
    }
}

func bars(_ offset: Int) -> ScrollFrame {
    let width = 200, height = 300
    var p = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        var state = UInt64(y + offset) &* 0x9E37_79B9_7F4A_7C15
        state ^= state >> 31
        for x in 0..<width where ((state &* UInt64(x / 7 + 3)) >> 40) & 1 == 1 {
            for c in 0..<3 { p[(y * width + x) * 4 + c] = 0 }
        }
    }
    return p.withUnsafeBytes {
        ScrollFrame(bgra: $0.baseAddress!, width: width, height: height, bytesPerRow: width * 4, scale: 1)
    }
}

let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
let area = ScrollArea(displayID: 1, screenFrame: screen, scale: 1, rect: CGRect(x: 100, y: 100, width: 200, height: 300),
                      source: CGRect(x: 100, y: 500, width: 200, height: 300), width: 200, height: 300,
                      colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, region: nil)

@MainActor
func spin(until done: () -> Bool) {
    let limit = Date().addingTimeInterval(5)
    while !done() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
}

@MainActor
final class Rig {
    let source = FakeSource()
    let keys = FakeKeys()
    var results: [ScrollResult] = []
    let session: ScrollSession
    /// Whether Return and Esc were still held when the result arrived.
    var heldAtResult: [Bool] = []

    init(keysAvailable: Bool = true, timeout: TimeInterval = 60) {
        keys.available = keysAvailable
        session = ScrollSession(area: area, source: source, keys: keys, log: nil)
        session.startTimeout = timeout
        session.onFinish = { [unowned self] in
            heldAtResult.append(keys.held)
            results.append($0)
        }
        session.start(show: false)
    }

    /// Two frames, the second scrolled.
    func scroll() {
        source.frame?(bars(0))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        source.frame?(bars(80))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
}

@MainActor
func run() {
    let exits: [(String, ScrollEnd, (Rig) -> Void)] = [
        ("Done button", .done, { $0.session.controls?.onDone?() }),
        ("Cancel button", .cancel, { $0.session.controls?.onCancel?() }),
        ("Return", .done, { $0.keys.done?() }),
        ("Esc", .cancel, { $0.keys.cancel?() }),
        ("limit", .limit, { $0.session.finish(.limit) }),
        ("stream error", .streamError, { $0.source.failed?("gone") }),
        ("display gone", .displayChange, { $0.session.screensChanged([]) }),
        ("display resized", .displayChange, { $0.session.screensChanged([(1, screen.insetBy(dx: 1, dy: 1), 1)]) }),
        ("sleep", .sleep, { _ in NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil) }),
        ("user switch", .userSwitch, { _ in NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil) }),
        ("quit", .quit, { $0.session.finish(.quit) })
    ]
    for (name, end, leave) in exits {
        let rig = Rig()
        rig.scroll()
        expect([rig.keys.held, rig.source.stops == 0], [true, true], "\(name): running")
        leave(rig)
        spin { rig.keys.releases > 0 }
        expect(rig.keys.releases, 1, "\(name): keys released")
        expect(rig.source.stops, 1, "\(name): stream stopped")
        // Anything that arrives afterwards changes nothing.
        rig.session.finish(.done)
        rig.keys.cancel?()
        rig.source.failed?("late")
        rig.source.frame?(bars(160))
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        spin { !rig.results.isEmpty || end == .quit }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expect([rig.keys.releases, rig.source.stops], [1, 1], "\(name): once only")
        expect(rig.results.count, 1, "\(name): one result")
        expect(rig.results.first?.end, end, "\(name): reason")
        expect(rig.heldAtResult, [false], "\(name): Esc and Return free before the result")
        expect(rig.results.first?.image?.height, end.keeps ? 380 : nil, "\(name): image")
    }

    // Another app or Space coming forward does not end it.
    let rig = Rig()
    rig.scroll()
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    rig.session.screensChanged([(1, screen, 1), (2, screen.offsetBy(dx: 1440, dy: 0), 2)])
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    expect([rig.keys.held, rig.source.stops == 0, rig.results.isEmpty], [true, true, true], "stays running")
    rig.session.finish(.cancel)
    spin { !rig.results.isEmpty }

    // Keys that cannot be taken: carry on with the buttons.
    let without = Rig(keysAvailable: false)
    without.scroll()
    without.session.controls?.onDone?()
    spin { !without.results.isEmpty }
    expect(without.results.first?.summary.keysFailed, true, "key failure noted")
    expect([without.results.first?.image?.height, without.keys.releases], [380, 1], "buttons still work")

    // Never a frame.
    let silent = Rig(timeout: 0.1)
    spin { !silent.results.isEmpty }
    expect(silent.results.first?.end, .streamError, "no picture times out")
    expect([silent.results.first?.image == nil, silent.keys.releases == 1, silent.source.stops == 1],
           [true, true, true], "and releases")

    // Done waits for what is still arriving; Cancel does not wait.
    let late = Rig()
    late.scroll()
    late.session.finish(.done)
    late.session.finish(.done)
    expect([late.keys.held, late.source.stops == 0], [true, true], "still capturing just after Done")
    late.source.frame?(bars(160))
    spin { !late.results.isEmpty }
    expect([late.results.first?.image?.height, late.results.count], [460, 1], "a frame after Done is taken")
    let impatient = Rig()
    impatient.scroll()
    impatient.session.finish(.done)
    impatient.session.finish(.cancel)
    expect(impatient.source.stops, 1, "Cancel during the wait ends at once")
    spin { !impatient.results.isEmpty }
    RunLoop.main.run(until: Date().addingTimeInterval(0.7))
    expect([impatient.results.count, impatient.results.first?.image == nil ? 1 : 0], [1, 1], "and keeps nothing")

    // Done right after a frame: the waiting one still counts.
    let quick = Rig()
    quick.source.frame?(bars(0))
    quick.source.frame?(bars(80))
    quick.session.finish(.done)
    spin { !quick.results.isEmpty }
    expect(quick.results.first?.image?.height, 380, "frames that arrived before Done are matched")
}

MainActor.assumeIsolated { run() }
print("\(checks) session checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
