//
//  ScrollLifecycle.swift
//  The parts of a scrolling capture that must not go wrong: one exit that
//  releases the keys and the stream exactly once, one match at a time, and the
//  numbers kept about each session.
//

import CoreGraphics
import Foundation

enum ScrollEnd: String, Codable, CaseIterable {
    case done, cancel, limit, streamError, displayChange, sleep, userSwitch, quit

    /// Whether what was captured goes on to Save.
    var keeps: Bool { self != .cancel && self != .quit }
}

/// Everything that is held during a session is added here and given back by
/// `finish`, once, whatever the reason.
final class ScrollLifecycle {
    private var releases: [() -> Void] = []
    private(set) var end: ScrollEnd?

    /// `release` runs at the end, or at once if the session is already over.
    func hold(_ release: @escaping () -> Void) {
        if end == nil { releases.append(release) } else { release() }
    }

    /// False if the session had already ended.
    @discardableResult
    func finish(_ reason: ScrollEnd) -> Bool {
        guard end == nil else { return false }
        end = reason
        // Newest first: the keys, taken last, are given back first.
        releases.reversed().forEach { $0() }
        releases = []
        return true
    }

    deinit { releases.reversed().forEach { $0() } }
}

/// Hands frames to `process` one at a time on its own queue. While it is busy
/// only the newest waiting frame is kept.
final class ScrollMailbox<Frame>: @unchecked Sendable {
    private let queue = DispatchQueue(label: "scroll.match", qos: .userInitiated)
    private let lock = NSLock()
    private let process: (Frame) -> Void
    private var waiting: Frame?
    private var scheduled = false
    private var closed = false
    private var replaced = 0

    init(process: @escaping (Frame) -> Void) { self.process = process }

    func submit(_ frame: Frame) {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        if waiting != nil { replaced += 1 }
        waiting = frame
        guard !scheduled else { return }
        scheduled = true
        queue.async { self.drain() }
    }

    private func drain() {
        while true {
            lock.lock()
            guard let frame = waiting else {
                scheduled = false
                lock.unlock()
                return
            }
            waiting = nil
            lock.unlock()
            process(frame)
        }
    }

    /// Returns once everything queued so far has run.
    func wait() { queue.sync {} }

    /// Takes no more frames. `then` runs on the matching queue after the current
    /// match and the one already waiting (dropped when `discard` is true).
    func close(discard: Bool, then: @escaping (_ replaced: Int) -> Void) {
        lock.lock()
        closed = true
        if discard { waiting = nil }
        lock.unlock()
        queue.async {
            self.lock.lock()
            let replaced = self.replaced
            self.lock.unlock()
            then(replaced)
        }
    }
}

/// Numbers about one session, for tuning. Never anything from the screen.
struct ScrollSummary: Codable, Equatable {
    var started: Double = 0
    var seconds: Double = 0
    var width = 0
    var height = 0
    var scale: Double = 0
    var seen = 0
    var accepted = 0
    var still = 0
    var refused: [String: Int] = [:]
    var replacedWhileBusy = 0
    var longestPause: Double = 0
    var matchMsMedian: Double = 0
    var matchMsMax: Double = 0
    var finalHeight = 0
    var keysFailed = false
    var ended = ScrollEnd.cancel

    private var times: [Double] = []
    private var pausedSince: Double?

    enum CodingKeys: String, CodingKey {
        case started, seconds, width, height, scale, seen, accepted, still, refused, replacedWhileBusy
        case longestPause, matchMsMedian, matchMsMax, finalHeight, keysFailed, ended
    }

    mutating func note(_ step: ScrollCanvas.Step, at time: Double, milliseconds: Double) {
        seen += 1
        times.append(milliseconds)
        switch step {
        case .still: still += 1
        case .added: accepted += 1
        case .unsure(let why): refused[why.rawValue, default: 0] += 1
        }
        if case .unsure = step {
            if pausedSince == nil { pausedSince = time }
        } else {
            endPause(at: time)
        }
    }

    private mutating func endPause(at time: Double) {
        if let since = pausedSince { longestPause = max(longestPause, time - since) }
        pausedSince = nil
    }

    mutating func close(_ reason: ScrollEnd, at time: Double) {
        endPause(at: time)
        ended = reason
        seconds = time - started
        let sorted = times.sorted()
        matchMsMedian = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        matchMsMax = sorted.last ?? 0
    }
}

enum ScrollLog {
    static let kept = 20

    /// Adds a session, dropping the oldest beyond `kept`.
    static func append(_ summary: ScrollSummary, to url: URL) throws {
        var all = (try? JSONDecoder().decode([ScrollSummary].self, from: Data(contentsOf: url))) ?? []
        all.append(summary)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(Array(all.suffix(kept))).write(to: url, options: .atomic)
    }
}
