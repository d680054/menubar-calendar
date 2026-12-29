//
//  TranslationFlow.swift
//  One translation at a time: availability, download, progress, cancel. The
//  service itself is behind `TranslationBackend` (a fake one in tests).
//

import Foundation

enum TranslationAvailability: Equatable { case installed, needsDownload, unsupported }

@MainActor
protocol TranslatingSession {
    /// Lets the system ask to download the languages.
    func prepare() async throws
    func translate(_ text: String) async throws -> String
}

@MainActor
protocol TranslationBackend: AnyObject {
    func availability(_ direction: TranslationDirection, traditional: Bool) async -> TranslationAvailability
    /// Calls `job` with a session that is only good until `job` returns.
    func run(_ direction: TranslationDirection, traditional: Bool,
             job: @escaping @MainActor (TranslatingSession) async -> Void)
}

enum TranslationState: Equatable {
    case idle
    case noText
    case checking
    case needsDownload
    case downloading
    /// Declined, failed, or not finished yet.
    case downloadFailed
    case unsupportedSystem
    case unsupportedMac
    case tooLong
    case translating(done: Int, total: Int)
    case finished(failed: Int)
    /// Every paragraph failed, or the service never answered.
    case failed
    case cancelled

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .translating: return true
        default: return false
        }
    }
}

/// Why a finished translation shows the original again.
enum TranslationNote: Equatable { case alreadyTarget, nothingToTranslate }

enum TranslatedParagraph: Equatable {
    case translated(String)
    /// Already in the target language, or a link, number or code.
    case kept(String)
    case failed(String)
}

@MainActor
final class TranslationFlow {
    private let backend: TranslationBackend?
    /// Characters in one request, and in one translation altogether.
    let requestLimit: Int
    let totalLimit: Int
    /// How long the service may take to answer before we say it does not work.
    let answerTimeout: TimeInterval

    var onChange: (() -> Void)?
    private(set) var state = TranslationState.idle
    private(set) var direction = TranslationDirection.toEnglish
    private(set) var paragraphs: [TextParagraph] = []
    /// One per paragraph, in order; nil until done.
    private(set) var results: [TranslatedParagraph?] = []
    private var traditional = false
    private var generation = 0
    /// Counts requests, to tell whether one is still unanswered.
    private var asking = 0

    init(backend: TranslationBackend?, requestLimit: Int = 1000, totalLimit: Int = 40_000,
         answerTimeout: TimeInterval = 30) {
        self.backend = backend
        self.requestLimit = requestLimit
        self.totalLimit = totalLimit
        self.answerTimeout = answerTimeout
    }

    /// The finished paragraphs from the top. `mark` labels one that failed.
    func output(mark: String) -> String {
        var text = ""
        for (paragraph, result) in zip(paragraphs, results) {
            guard let result else { continue }
            if !text.isEmpty { text += paragraph.gapBefore ? "\n\n" : "\n" }
            switch result {
            case .translated(let new): text += new
            case .kept(let old): text += old
            case .failed(let old): text += "⚠︎ \(mark) \(old)"
            }
        }
        return text
    }

    var note: TranslationNote? {
        guard state == .finished(failed: 0) else { return nil }
        let original = paragraphs.map(\.text).joined(separator: "\n")
        let chinese = TranslationText.isMainlyChinese(original)
        // Mostly in the target language before anything was done to it.
        let there = direction == .toEnglish ? !chinese && TranslationText.counts(original).words > 0 : chinese
        var new: [String] = [], kept = 0
        for result in results {
            switch result {
            case .translated(let text): new.append(text)
            case .kept(let text): new.append(text); kept += 1
            case .failed, nil: return nil
            }
        }
        if kept == results.count { return there ? .alreadyTarget : .nothingToTranslate }
        return there && TranslationText.nearlySame(original, new.joined(separator: "\n")) ? .alreadyTarget : nil
    }

    /// Replaces whatever was running. A nil `direction` is chosen from the text.
    func start(_ paragraphs: [TextParagraph], direction: TranslationDirection? = nil) {
        generation += 1
        let all = paragraphs.map(\.text).joined(separator: "\n")
        self.paragraphs = paragraphs
        self.direction = direction ?? TranslationText.direction(of: all)
        traditional = TranslationText.isTraditional(all)
        results = paragraphs.map {
            TranslationText.keeps($0.text, self.direction) ? .kept($0.text) : nil
        }
        guard let backend else { return set(.unsupportedSystem) }
        guard !paragraphs.isEmpty else { return set(.noText) }
        guard all.count <= totalLimit else {
            results = []
            return set(.tooLong)
        }
        // Nothing for the service to do.
        guard results.contains(nil) else { return set(.finished(failed: 0)) }
        set(.checking)
        let current = generation
        watch(current) { $0 == .checking }
        Task { [weak self] in
            guard let self else { return }
            let availability = await backend.availability(self.direction, traditional: self.traditional)
            guard current == self.generation, self.state == .checking else { return }
            switch availability {
            case .unsupported: self.set(.unsupportedMac)
            case .needsDownload: self.set(.needsDownload)
            case .installed: self.open(current, download: false)
            }
        }
    }

    /// Only ever from a button: this is what makes the system ask.
    func download() {
        guard state == .needsDownload || state == .downloadFailed else { return }
        generation += 1
        set(.downloading)
        open(generation, download: true)
    }

    func cancel() {
        generation += 1
        if state.isBusy { set(.cancelled) }
    }

    /// Back to nothing, for a closed window.
    func reset() {
        generation += 1
        paragraphs = []
        results = []
        state = .idle
    }

    private func set(_ new: TranslationState) {
        state = new
        onChange?()
    }

    private func watch(_ current: Int, _ stuck: @escaping (TranslationState) -> Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + answerTimeout) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, current == self.generation, stuck(self.state) else { return }
                self.generation += 1
                self.set(.failed)
            }
        }
    }

    private func open(_ current: Int, download: Bool) {
        asking = 0
        guard let backend else { return }
        var answered = false
        DispatchQueue.main.asyncAfter(deadline: .now() + answerTimeout) { [weak self] in
            MainActor.assumeIsolated {
                guard !answered, let self, current == self.generation else { return }
                self.generation += 1
                self.set(.failed)
            }
        }
        backend.run(direction, traditional: traditional) { [weak self] session in
            answered = true
            guard let self, current == self.generation else { return }
            if download {
                // The system's answer is checked, not the error: declining and
                // a download still under way both leave them not installed.
                try? await session.prepare()
                guard current == self.generation else { return }
                let availability = await backend.availability(self.direction, traditional: self.traditional)
                guard current == self.generation else { return }
                guard availability == .installed else { return self.set(.downloadFailed) }
            }
            await self.translate(with: session, current)
        }
    }

    private func translate(with session: TranslatingSession, _ current: Int) async {
        let waiting = results.indices.filter { results[$0] == nil }
        var done = 0, failed = 0
        set(.translating(done: 0, total: waiting.count))
        for index in waiting {
            let original = paragraphs[index].text
            var translated = ""
            var ok = true
            for piece in TranslationText.pieces(original, limit: requestLimit) {
                // A closed or restarted translation asks nothing more.
                guard current == generation else { return }
                asking += 1
                let request = asking
                DispatchQueue.main.asyncAfter(deadline: .now() + answerTimeout) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, current == self.generation, request == self.asking,
                              case .translating = self.state else { return }
                        self.generation += 1
                        self.set(.failed)
                    }
                }
                do {
                    let new = try await session.translate(piece.trimmingCharacters(in: .whitespaces))
                    translated = translated.isEmpty ? new : ParagraphJoiner.joined(translated, new)
                    asking += 1
                } catch {
                    asking += 1
                    ok = false
                    break
                }
            }
            guard current == generation else { return }
            results[index] = ok ? .translated(translated) : .failed(original)
            done += 1
            if !ok {
                failed += 1
                // The languages may have gone since the check.
                if failed == done, let backend {
                    let availability = await backend.availability(direction, traditional: traditional)
                    guard current == generation else { return }
                    if availability == .needsDownload {
                        results = paragraphs.map { _ in nil }
                        return set(.needsDownload)
                    }
                }
            }
            set(.translating(done: done, total: waiting.count))
        }
        set(failed == waiting.count ? .failed : .finished(failed: failed))
    }
}
