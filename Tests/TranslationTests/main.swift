//
//  Translation from a screenshot with a fake translator (scripts/test.sh):
//  nothing here reaches the system's translation service, no window is put on
//  screen and the clipboard is a private one. All text is made up.
//

import AppKit
@preconcurrency import Vision

var language = "en"
func screenshotText(_ zh: String, _ en: String) -> String { language == "en" ? en : zh }

var checks = 0
var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String, line: Int = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL line \(line): \(name): got \(actual), expected \(expected)")
    }
}

struct Refused: Error {}

@MainActor
final class Fake: TranslationBackend, TranslatingSession {
    var status = TranslationAvailability.installed
    var afterPrepare: TranslationAvailability?
    var prepareFails = false
    var failing: Set<String> = []
    /// Never hands over a session.
    var silent = false
    /// Translations wait for `release`.
    var hold = false
    private var held: [CheckedContinuation<Void, Never>] = []
    var calls: [String] = []
    var runs: [TranslationDirection] = []
    var traditional = false
    var prepared = 0

    func availability(_ direction: TranslationDirection, traditional: Bool) async -> TranslationAvailability { status }
    func run(_ direction: TranslationDirection, traditional: Bool,
             job: @escaping @MainActor (TranslatingSession) async -> Void) {
        runs.append(direction)
        self.traditional = traditional
        if !silent { Task { await job(self) } }
    }
    func prepare() async throws {
        prepared += 1
        if let afterPrepare { status = afterPrepare }
        if prepareFails { throw Refused() }
    }
    func translate(_ text: String) async throws -> String {
        calls.append(text)
        if hold { await withCheckedContinuation { held.append($0) } }
        if failing.contains(text) { throw Refused() }
        return "<\(text)>"
    }
    func release() {
        hold = false
        held.forEach { $0.resume() }
        held = []
    }
}

@MainActor
func spin(_ time: TimeInterval = 0.05) {
    let until = Date().addingTimeInterval(time)
    while Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
}

@MainActor
func wait(_ limit: TimeInterval = 20, _ done: () -> Bool) {
    let until = Date().addingTimeInterval(limit)
    while !done() && Date() < until { spin(0.01) }
}

/// A line 20 px high whose top is `top` px below the top of a 1000 px image.
func line(_ text: String, x: CGFloat = 20, top: CGFloat, width: CGFloat, height: CGFloat = 20) -> TextLine {
    TextLine(text: text, box: CGRect(x: x, y: 1000 - top - height, width: width, height: height))
}

/// The paragraphs of lines as recognition would give them.
func joined(_ lines: [TextLine]) -> [String] {
    ParagraphJoiner.paragraphs(of: TextLayout.text(lines), layout: lines).map(\.text)
}

func paragraphs(_ texts: [String]) -> [TextParagraph] { texts.map { TextParagraph(text: $0) } }

@MainActor
func rules() {
    typealias T = TranslationText
    expect(T.direction(of: "请明天上午把报告发给我。"), .toEnglish, "Chinese")
    expect(T.direction(of: "請明天上午把報告發給我。"), .toEnglish, "Traditional Chinese")
    expect(T.direction(of: "Please send me the report tomorrow."), .toChinese, "English")
    expect(T.direction(of: "我们用 Slack 和 Jira 开会"), .toEnglish, "Chinese with English names")
    expect(T.direction(of: "Please check the 订单 page today"), .toChinese, "English with a Chinese word")
    expect(T.direction(of: "好的 https://example.com/a/very/long/path/with/many/words"), .toEnglish, "links do not count")
    expect(T.direction(of: "12345 !!!"), .toChinese, "no words at all")
    expect([T.isTraditional("請明天把報告發給我"), T.isTraditional("请明天把报告发给我"), T.isTraditional("hello")],
           [true, false, false], "traditional or simplified")

    expect([T.keeps("See you", .toEnglish), T.keeps("明天见", .toEnglish)], [true, false], "already English stays")
    expect([T.keeps("明天见", .toChinese), T.keeps("好的 OK", .toChinese), T.keeps("See you", .toChinese)],
           [true, true, false], "already Chinese stays")
    for code in ["https://example.com/x?y=1", "someone@example.com", "2026-12-29 10:30", "100%",
                 "let total = items.count", "if (a == b) { return }", "git push origin main"] {
        expect([T.keeps(code, .toChinese), T.keeps(code, .toEnglish)], [true, true], "left alone: \(code)")
    }
    for prose in ["Return to the office by noon.", "Let me know what you think", "Import the file and save it"] {
        expect(T.keeps(prose, .toChinese), false, "prose is translated: \(prose)")
    }
    let mixed = "Pay 1,250.50 at https://example.com/pay with `make pay` today"
    expect(T.protectedRanges(mixed).map { String(mixed[$0]) },
           ["1,250.50", "https://example.com/pay", "`make pay`"], "protected parts")

    let long = String(repeating: "This is one sentence. ", count: 20) + String(repeating: "字", count: 70) + "。"
    let pieces = T.pieces(long, limit: 60)
    expect(pieces.joined(), long, "nothing lost in splitting")
    expect(pieces.allSatisfy { $0.count <= 60 }, true, "no piece over the limit")
    expect(pieces.first?.hasSuffix(".") ?? false, true, "split at a sentence end")
    expect(T.pieces("short", limit: 60), ["short"], "short text is one piece")
}

@MainActor
func joining() {
    expect(joined([line("The quarterly report is nearly finished and I", top: 0, width: 420),
                   line("will send it to the whole team on Friday", top: 26, width: 390),
                   line("afternoon.", top: 52, width: 90)]),
           ["The quarterly report is nearly finished and I will send it to the whole team on Friday afternoon."],
           "wrapped English sentence")
    expect(joined([line("这个季度的报告基本上已经写完了，我会在", top: 0, width: 380),
                   line("星期五下午发给整个团队。", top: 28, width: 240)]),
           ["这个季度的报告基本上已经写完了，我会在星期五下午发给整个团队。"], "wrapped Chinese, no space")
    expect(joined([line("请大家在周五之前完成 Jira 上的", top: 0, width: 320),
                   line("Sprint review，然后更新文档。", top: 26, width: 290)]),
           ["请大家在周五之前完成 Jira 上的 Sprint review，然后更新文档。"], "mixed")
    expect(joined([line("Are you free for lunch today?", top: 0, width: 280),
                   line("Sure, see you at twelve.", top: 60, width: 240),
                   line("我带上昨天的文件", top: 120, width: 170)]),
           ["Are you free for lunch today?", "Sure, see you at twelve.", "我带上昨天的文件"], "chat bubbles")
    expect(joined([line("Did you book the meeting room?", top: 0, width: 300),
                   line("Yes, the big one upstairs.", x: 300, top: 28, width: 260)]),
           ["Did you book the meeting room?", "Yes, the big one upstairs."], "bubbles on both sides")
    expect(joined([line("好的", top: 0, width: 40), line("收到", top: 26, width: 40)]),
           ["好的", "收到"], "short lines stay apart")
    expect(joined([line("• Update the release notes for the client", top: 0, width: 400),
                   line("• Check the numbers in the second table", top: 26, width: 390),
                   line("3. Send the invoice before the end of the", top: 52, width: 400),
                   line("month", x: 42, top: 78, width: 60),
                   line("4. 预订会议室", top: 104, width: 140)]),
           ["• Update the release notes for the client", "• Check the numbers in the second table",
            "3. Send the invoice before the end of the month", "4. 预订会议室"], "list items")
    expect(joined([line("Project status", top: 0, width: 300, height: 34),
                   line("Everything is on schedule for the launch next", top: 40, width: 430),
                   line("week.", top: 66, width: 50)]),
           ["Project status", "Everything is on schedule for the launch next week."], "larger heading")
    expect(joined([line("Next steps", top: 0, width: 110),
                   line("We will review the design with the customer", top: 26, width: 430)]),
           ["Next steps", "We will review the design with the customer"], "heading of the same size")
    expect(joined([line("首先，我们需要确认所有的测试都已经通过了", x: 60, top: 0, width: 400),
                   line("并且没有新的问题。", top: 28, width: 180)]),
           ["首先，我们需要确认所有的测试都已经通过了并且没有新的问题。"], "indented first line")
    expect(joined([line("let first = values.first;", top: 0, width: 400),
                   line("let second = values.last;", top: 26, width: 400)]),
           ["let first = values.first;", "let second = values.last;"], "code lines")

    let layout = [line("The quarterly report is nearly finished and I", top: 0, width: 420),
                  line("will send it on Friday.", top: 26, width: 220)]
    expect(ParagraphJoiner.paragraphs(of: TextLayout.text(layout), layout: layout).count, 1, "as recognised")
    expect(ParagraphJoiner.paragraphs(of: "The quarterly report is nearly finished and I\n\nwill send it on Friday.",
                                      layout: layout).map(\.gapBefore), [false, true], "an added empty line separates")
    expect(ParagraphJoiner.paragraphs(of: "First typed message.\nSecond typed message.", layout: layout).map(\.text),
           ["First typed message.", "Second typed message."], "typed lines that end a sentence")
}

@MainActor
func flows() {
    func flow(_ fake: Fake?, limit: Int = 1000, total: Int = 40_000, timeout: TimeInterval = 30) -> TranslationFlow {
        TranslationFlow(backend: fake, requestLimit: limit, totalLimit: total, answerTimeout: timeout)
    }
    let three = paragraphs(["first line here", "https://example.com/", "third line here"])
    var fake = Fake(), f = flow(fake)
    f.start(three)
    wait { !f.state.isBusy }
    expect(f.state, .finished(failed: 0), "finished")
    expect(fake.calls, ["first line here", "third line here"], "in order, the link is not sent")
    expect(f.output(mark: "!"), "<first line here>\nhttps://example.com/\n<third line here>", "order kept")
    expect(fake.runs, [.toChinese], "English goes to Chinese")

    f.start(paragraphs(["請明天把報告發給我"]))
    wait { !f.state.isBusy }
    expect([fake.runs.last == .toEnglish, fake.traditional], [true, true], "Traditional to English")
    f.start(three, direction: .toEnglish)
    wait { !f.state.isBusy }
    expect(f.state, .finished(failed: 0), "nothing to translate")
    expect(f.output(mark: "!"), "first line here\nhttps://example.com/\nthird line here", "shown as it is")

    fake = Fake()
    fake.failing = ["third line here"]
    f = flow(fake)
    f.start(three)
    wait { !f.state.isBusy }
    expect(f.state, .finished(failed: 1), "partial failure")
    expect(f.output(mark: "!"), "<first line here>\nhttps://example.com/\n⚠︎ ! third line here", "marked, others shown")

    fake = Fake()
    fake.failing = ["first line here", "third line here"]
    f = flow(fake)
    f.start(three)
    wait { !f.state.isBusy }
    expect(f.state, .failed, "everything failed")

    fake = Fake()
    fake.hold = true
    f = flow(fake)
    f.start(three)
    wait { fake.calls.count == 1 }
    expect(f.state, .translating(done: 0, total: 2), "progress")
    f.cancel()
    expect(f.state, .cancelled, "cancelled")
    fake.release()
    spin()
    expect(fake.calls.count, 1, "nothing more asked after cancel")
    expect([f.state == .cancelled, f.output(mark: "!") == "https://example.com/"], [true, true], "late answer dropped")

    f = flow(nil)
    f.start(three)
    expect(f.state, .unsupportedSystem, "macOS 13 and 14")
    fake = Fake()
    f = flow(fake)
    f.start([])
    expect(f.state, .noText, "no text")
    fake.status = .unsupported
    f.start(three)
    wait { !f.state.isBusy }
    expect([f.state == .unsupportedMac, fake.runs.isEmpty], [true, true], "this Mac cannot")
    f = flow(Fake(), total: 20)
    f.start(three)
    expect(f.state, .tooLong, "over the total limit")

    fake = Fake()
    f = flow(fake, limit: 30)
    f.start(paragraphs(["One sentence is here. Another sentence follows it."]))
    wait { !f.state.isBusy }
    expect(fake.calls, ["One sentence is here.", "Another sentence follows it."], "long paragraph split")
    expect(f.output(mark: "!"), "<One sentence is here.> <Another sentence follows it.>", "and put together")

    fake = Fake()
    fake.status = .needsDownload
    f = flow(fake)
    f.start(three)
    wait { !f.state.isBusy }
    expect([f.state == .needsDownload, fake.runs.isEmpty, fake.prepared == 0], [true, true, true],
           "no session and no system question without the button")
    fake.prepareFails = true
    f.download()
    wait { !f.state.isBusy }
    expect([f.state == .downloadFailed, fake.prepared == 1, fake.calls.isEmpty], [true, true, true], "declined")
    fake.prepareFails = false
    f.download()
    wait { !f.state.isBusy }
    expect(f.state, .downloadFailed, "still not installed afterwards")
    fake.afterPrepare = .installed
    f.download()
    wait { !f.state.isBusy }
    expect([f.state == .finished(failed: 0), fake.calls.count == 2], [true, true], "downloaded, then translated")

    fake = Fake()
    fake.failing = ["first line here", "third line here"]
    f = flow(fake)
    f.start(three)
    fake.hold = true
    wait { fake.calls.count == 1 }
    fake.status = .needsDownload
    fake.release()
    wait { !f.state.isBusy }
    expect(f.state, .needsDownload, "languages gone since the check")

    fake = Fake()
    fake.hold = true
    f = flow(fake, timeout: 0.2)
    f.start(three)
    wait { !f.state.isBusy }
    expect([f.state == .failed, fake.calls.count == 1], [true, true], "a request that never answers is reported")
    fake.release()

    // Saying why the text came back as it was.
    fake = Fake()
    f = flow(fake)
    f.start(paragraphs(["See you at noon."]), direction: .toEnglish)
    wait { !f.state.isBusy }
    expect(f.note, .alreadyTarget, "nothing to do")
    f.start(paragraphs(["https://example.com/", "12:30"]))
    wait { !f.state.isBusy }
    expect(f.note, .nothingToTranslate, "links and numbers")
    f.start(paragraphs(["See you at noon."]))
    wait { !f.state.isBusy }
    expect(f.note, nil, "a real translation")
    expect([TranslationText.nearlySame(mixedName, mixedName.replacingOccurrences(of: "克劳德", with: "Claude")),
            TranslationText.nearlySame("See you at noon.", "中午见。")], [true, false], "nearly the same")

    fake = Fake()
    fake.silent = true
    f = flow(fake, timeout: 0.1)
    f.start(three)
    wait { !f.state.isBusy }
    expect(f.state, .failed, "a service that never answers is reported")

    for state: TranslationState in [.noText, .checking, .needsDownload, .downloading, .downloadFailed,
                                    .unsupportedSystem, .unsupportedMac, .tooLong, .translating(done: 1, total: 2),
                                    .finished(failed: 1), .failed, .cancelled] {
        language = "zh"
        let zh = TranslationPane.message(state)
        language = "en"
        let en = TranslationPane.message(state)
        expect([zh.isEmpty, en.isEmpty, zh == en], [false, false, false], "words for \(state)")
    }
}

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func picture(_ width: Int, _ height: Int, _ draw: () -> Void) -> CGImage {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(gray: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: width, height: height))
    c.translateBy(x: 0, y: CGFloat(height))
    c.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    draw()
    NSGraphicsContext.current = nil
    return c.makeImage()!
}

/// A text window that can only reach its own clipboard, with a fake service.
@MainActor
func makeWindow(_ fake: Fake, _ found: [TextLine]) -> (TextWindow, NSPasteboard) {
    let board = NSPasteboard(name: NSPasteboard.Name("translation-tests-\(getpid())"))
    board.clearContents()
    let text = TextWindow()
    text.pasteboard = board
    text.makeBackend = { _ in fake }
    text.read = { _, _ in found }
    return (text, board)
}

@MainActor
func settle(_ text: TextWindow) {
    wait { text.pane.flow.state != .idle && !text.pane.flow.state.isBusy }
}

/// Types into the original as the keyboard would.
@MainActor
func type(_ text: TextWindow, _ new: String) {
    let view = text.textView
    view.insertText(new, replacementRange: NSRange(location: 0, length: (view.string as NSString).length))
}

@MainActor
func click(_ text: TextWindow, _ segment: Int) {
    text.pane.direction.selectedSegment = segment
    text.pane.directionPicked()
}

let found = [line("The quarterly report is nearly finished and I", top: 0, width: 420),
             line("will send it to the team on Friday.", top: 26, width: 340)]
let sentence = "The quarterly report is nearly finished and I will send it to the team on Friday."
let mixedName = "S 克劳德 Screenshot translation built, uncommitted; clipboard was disturbed"

@MainActor
func window() {
    let fake = Fake()
    let (text, clipboard) = makeWindow(fake, found)
    let untouched = clipboard.changeCount
    let image = picture(40, 40) {}
    let lines = found.map(\.text).joined(separator: "\n")

    // Plain recognition is as it was, with a Translate button.
    text.recognize(image, save: {}, show: false)
    wait { !text.textView.string.isEmpty }
    expect([text.translating, fake.calls.isEmpty, text.translateButton.isHidden], [false, true, false],
           "recognition alone translates nothing")
    expect(text.window!.title, "Text recognition", "title")
    expect(text.textView.string, lines, "lines as recognised")
    let plain = (text.window!.contentView!.bounds.width - text.copyButton.frame.maxX,
                 text.window!.contentView!.bounds.height - text.copyButton.frame.maxY)
    text.translatePressed()
    settle(text)
    expect(fake.calls, [sentence], "Translate button joins the lines")
    expect(text.textView.string, lines, "original pane keeps the lines")
    expect(text.pane.textView.string, "<\(sentence)>", "translation shown")
    expect([text.pane.textView.isSelectable, text.pane.textView.isEditable, text.textView.isEditable],
           [true, false, true], "both selectable, the original editable")
    expect(text.pane.direction.selectedSegment, 1, "shows the direction")
    expect(text.translateButton.isHidden, true, "no Translate button in the translation view")

    // Layout: the two Copy buttons line up, the areas are equal, and the
    // plain window's button sits where the first one does.
    for size in [CGSize(width: 480, height: 540), CGSize(width: 360, height: 380), CGSize(width: 700, height: 701)] {
        text.window!.setContentSize(size)
        spin()
        let a = text.copyButton.frame, b = text.pane.copyButton.frame
        expect([a.minX == b.minX, a.size == b.size], [true, true], "Copy buttons line up at \(size)")
        expect(text.textView.enclosingScrollView!.frame.height, text.pane.scroll.frame.height, "equal areas at \(size)")
        expect(text.pane.direction.frame.minY > a.maxY, true, "the control is on top")
        expect(text.pane.scroll.frame.minY >= 12, true, "inside the window")
        // Visible edges of buttons, headings and boxes are the same.
        let box = text.textView.enclosingScrollView!.frame
        func seen(_ view: NSView) -> CGRect { view.alignmentRect(forFrame: view.frame) }
        for button in [text.copyButton, text.pane.copyButton] {
            expect(seen(button).maxX, box.maxX, "Copy ends where the box ends at \(size)")
        }
        for heading in text.window!.contentView!.subviews.compactMap({ $0 as? NSTextField })
        where ["Original", "Translation"].contains(heading.stringValue) {
            expect(seen(heading).minX, box.minX, "heading starts where the box does")
        }
    }
    let content = text.window!.contentView!.bounds
    expect([content.width - text.copyButton.frame.maxX, content.height - text.copyButton.frame.maxY],
           [plain.0, plain.1], "Copy is where the plain window has it")

    // Copy, and what it says.
    expect(clipboard.changeCount, untouched, "nothing on the clipboard by itself")
    text.copyButton.confirmation = 0.1
    text.pane.copyButton.confirmation = 0.1
    text.copyAll()
    expect([clipboard.string(forType: .string) == lines, text.copyButton.title == "Copied"], [true, true], "Copy original")
    text.pane.copyPressed()
    expect([clipboard.string(forType: .string) == "<\(sentence)>", text.pane.copyButton.title == "Copied"],
           [true, true], "Copy translation")
    spin(0.3)
    expect([text.copyButton.title, text.pane.copyButton.title], ["Copy", "Copy"], "Copied is brief")
    let copied = clipboard.changeCount

    // Direction: one click translates; the same one again asks nothing.
    fake.calls = []
    click(text, 1)
    spin()
    expect(fake.calls, [], "same direction, same text: no request")
    click(text, 0)
    settle(text)
    expect(text.pane.textView.string, sentence, "other direction: already English")
    expect(text.pane.status.stringValue, TranslationPane.message(.alreadyTarget, .toEnglish), "and says so")
    expect(text.pane.status.stringValue.contains("To Chinese"), true, "pointing at the other button")
    click(text, 1)
    settle(text)
    expect([fake.calls == [sentence], text.pane.status.stringValue.isEmpty], [true, true], "and back")

    // Editing: after a pause, once, and only if the text changed.
    fake.calls = []
    text.pane.delay = 0.15
    type(text, "Lunch is")
    spin(0.08)
    type(text, "Lunch is at noon.")
    spin(0.08)
    expect(fake.calls, [], "not while typing goes on")
    wait { !fake.calls.isEmpty }
    settle(text)
    spin(0.3)
    expect(fake.calls, ["Lunch is at noon."], "once, with the last text")
    type(text, "  Lunch is   at noon.  ")
    spin(0.4)
    expect(fake.calls.count, 1, "spacing alone is not a change")

    // An input method still composing holds it back.
    fake.calls = []
    text.textView.setMarkedText("mingtian", selectedRange: NSRange(location: 8, length: 0),
                                replacementRange: NSRange(location: 0, length: (text.textView.string as NSString).length))
    text.textView.didChangeText()
    spin(0.6)
    expect([text.textView.hasMarkedText(), fake.calls.isEmpty], [true, true], "nothing while composing")
    text.textView.insertText("See you tomorrow.", replacementRange: text.textView.markedRange())
    wait { !fake.calls.isEmpty }
    settle(text)
    expect(fake.calls, ["See you tomorrow."], "after it is committed")
    expect(text.pane.direction.selectedSegment, 1, "a hand-picked direction holds for this text")
    type(text, "明天见。")
    wait { !text.pane.status.stringValue.isEmpty && !text.pane.flow.state.isBusy }
    expect(text.pane.status.stringValue, TranslationPane.message(.alreadyTarget, .toChinese), "already Chinese")

    // Editing during a running translation: the old answer never lands, and
    // the previous translation stays, dimmed.
    type(text, "First version of the note.")
    wait { text.pane.textView.string == "<First version of the note.>" }
    fake.calls = []
    fake.hold = true
    type(text, "Second version of the note.")
    wait { fake.calls.count == 1 }
    expect([text.pane.textView.string == "<First version of the note.>",
            text.pane.textView.textColor == .tertiaryLabelColor, text.pane.copyButton.isEnabled],
           [true, true, false], "old text dimmed while the new one runs")
    type(text, "Third version of the note.")
    wait { fake.calls.count == 2 }
    fake.release()
    settle(text)
    spin()
    expect(fake.calls, ["Second version of the note.", "Third version of the note."], "newer request")
    expect([text.pane.textView.string == "<Third version of the note.>", text.pane.textView.textColor == .textColor],
           [true, true], "only the newest is shown")

    // Emptied.
    type(text, "")
    wait { text.pane.flow.state == .noText }
    expect([text.pane.textView.string.isEmpty, text.copyButton.isEnabled, text.pane.copyButton.isEnabled],
           [true, false, false], "nothing to copy")

    // A new capture: automatic again, though a direction was picked before.
    text.read = { _, _ in [line("Good morning everyone.", top: 0, width: 260)] }
    click(text, 0)
    fake.calls = []
    text.recognize(image, translate: true, save: {}, show: false)
    settle(text)
    expect([text.pane.direction.selectedSegment == 1, fake.calls == ["Good morning everyone."]], [true, true],
           "key L: the earlier choice is gone")
    expect(clipboard.changeCount, copied, "still nothing on the clipboard")
    expect(text.window!.title, "Translation", "title")

    // The reported sentence goes to Chinese, also after another choice.
    text.read = { _, _ in [line(mixedName, top: 0, width: 500)] }
    click(text, 0)
    text.recognize(image, translate: true, save: {}, show: false)
    settle(text)
    expect(text.pane.flow.direction, .toChinese, "mostly English with a Chinese name")
    expect(TranslationText.direction(of: mixedName), .toChinese, "by the rule")

    // Try again, only after a failure.
    expect(text.pane.actionButton.isHidden, true, "no button after success")
    fake.failing = ["Good morning everyone."]
    text.read = { _, _ in [line("Good morning everyone.", top: 0, width: 260)] }
    text.recognize(image, translate: true, save: {}, show: false)
    settle(text)
    expect([text.pane.actionButton.isHidden, text.pane.actionButton.title == "Try again"], [false, true], "offered")
    fake.failing = []
    text.pane.actionPressed()
    settle(text)
    expect([text.pane.textView.string == "<Good morning everyone.>", text.pane.actionButton.isHidden],
           [true, true], "and works")

    // Languages missing: the button is in the translation's area.
    fake.status = .needsDownload
    text.recognize(image, translate: true, save: {}, show: false)
    settle(text)
    expect([text.pane.actionButton.title == "Download…",
            text.pane.scroll.frame.contains(text.pane.actionButton.frame)], [true, true], "download")
    fake.status = .installed

    // Closing cancels, a pending edit too.
    fake.calls = []
    fake.hold = true
    text.read = { _, _ in [line("one short line here", top: 0, width: 200),
                           line("another one far below", top: 100, width: 200)] }
    text.recognize(image, translate: true, save: {}, show: false)
    wait { fake.calls.count == 1 }
    type(text, "typed just before closing")
    text.windowWillClose(Notification(name: NSWindow.willCloseNotification))
    fake.release()
    spin(0.4)
    expect([fake.calls.count == 1, text.pane.textView.string.isEmpty, text.textView.string.isEmpty],
           [true, true, true], "closing stops it and clears both")

    text.read = { _, _ in [] }
    text.recognize(image, translate: true, save: {}, show: false)
    wait { text.pane.flow.state == .noText }
    expect(text.pane.flow.state, .noText, "no text in the picture")

    text.read = { _, _ in found }
    text.recognize(image, save: {}, show: false)
    wait { !text.textView.string.isEmpty }
    expect([text.translating, text.pane.scroll.superview == nil, text.window!.title == "Text recognition"],
           [false, true, true], "back to recognition only")
}

/// Real recognition of a made-up picture with a covered and a pixelated line:
/// neither reaches the translator.
@MainActor
func hidden() {
    let page = picture(800, 600) {
        for (string, y) in [("password hunter2 secret", 140), ("private account balance", 260),
                            ("public notice board", 400)] {
            NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: 32),
                                                            .foregroundColor: NSColor.black])
                .draw(at: CGPoint(x: 130, y: CGFloat(y)))
        }
    }
    let screen = CGRect(x: 0, y: 0, width: 400, height: 300)
    for marked in [true, false] {
        let session = CaptureSession(displays: [DisplayCapture(frame: screen, topInset: 0, image: page)],
                                     windows: [], primaryHeight: screen.height)
        var shot: Screenshot?
        session.onFinish = { if case .translate(let s) = $0 { shot = s } }
        func drag(_ a: CGPoint, _ b: CGPoint) {
            session.mouseDown(at: a, display: 0)
            session.mouseDragged(to: b)
            session.mouseUp(at: b)
        }
        drag(CGPoint(x: 20, y: 280), CGPoint(x: 380, y: 40))
        if marked {
            session.choose(.cover)
            drag(CGPoint(x: 55, y: 235), CGPoint(x: 320, y: 200))
            session.choose(.pixelate)
            drag(CGPoint(x: 55, y: 175), CGPoint(x: 320, y: 138))
        }
        session.translate()
        guard let source = shot?.textSource else {
            expect(true, false, "text input")
            continue
        }
        let fake = Fake()
        let text = makeWindow(fake, []).0
        text.read = { try TextRecognizer.lines(in: $0, using: $1) }
        #if arch(x86_64)
        // Rosetta cannot run accurate recognition; what is hidden is the same.
        text.read = { image, request in
            request.recognitionLevel = .fast
            return try TextRecognizer.lines(in: image, using: request)
        }
        #endif
        text.recognize(source, translate: true, save: {}, show: false)
        // The first accurate recognition of a process can take a while.
        wait(180) { text.pane.flow.state == .finished(failed: 0) }
        let sent = fake.calls.joined(separator: " ").lowercased()
        for word in ["hunter", "account"] {
            expect(sent.contains(word), !marked, "\(marked ? "hidden" : "control"): \(word) in (\(sent))")
        }
        expect(sent.contains("public"), true, "other text is sent (\(sent))")
    }
}

MainActor.assumeIsolated {
    rules()
    joining()
    flows()
    window()
    hidden()
}

print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
