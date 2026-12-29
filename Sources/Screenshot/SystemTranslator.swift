//
//  SystemTranslator.swift
//  Apple's on-device translation (macOS 15 and later). Before macOS 26 a
//  session only comes from a SwiftUI view, so an empty one is put in the window.
//

import AppKit
import SwiftUI
import Translation

enum SystemTranslation {
    /// Nil where the system has no translation framework for apps.
    @MainActor
    static func backend(in view: @escaping () -> NSView?) -> TranslationBackend? {
        if #available(macOS 15.0, *) { return SystemTranslator(view) }
        return nil
    }
}

@available(macOS 15.0, *)
@MainActor
final class SystemTranslator: TranslationBackend {
    private let view: () -> NSView?

    /// `view`: in the window that any download question should belong to.
    init(_ view: @escaping () -> NSView?) { self.view = view }

    private func languages(_ direction: TranslationDirection,
                           traditional: Bool) -> (source: Locale.Language, target: Locale.Language) {
        let chinese = Locale.Language(identifier: traditional ? "zh-Hant" : "zh-Hans")
        let english = Locale.Language(identifier: "en")
        switch direction {
        case .toEnglish: return (chinese, english)
        case .toChinese: return (english, Locale.Language(identifier: "zh-Hans"))
        }
    }

    func availability(_ direction: TranslationDirection, traditional: Bool) async -> TranslationAvailability {
        let pair = languages(direction, traditional: traditional)
        switch await LanguageAvailability().status(from: pair.source, to: pair.target) {
        case .installed: return .installed
        case .supported: return .needsDownload
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    func run(_ direction: TranslationDirection, traditional: Bool,
             job: @escaping @MainActor (TranslatingSession) async -> Void) {
        guard let parent = view() else { return }
        let pair = languages(direction, traditional: traditional)
        let holder = NSView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        let host = NSHostingView(rootView: TranslationHost(
            configuration: TranslationSession.Configuration(source: pair.source, target: pair.target),
            action: { [weak holder] session in
                await job(Session(session: session))
                // Removed only now: a session must not outlive its view.
                holder?.removeFromSuperview()
            }))
        host.frame = holder.bounds
        holder.addSubview(host)
        parent.addSubview(holder)
    }

    @MainActor
    private struct Session: TranslatingSession {
        let session: TranslationSession

        func prepare() async throws { try await session.prepareTranslation() }

        func translate(_ text: String) async throws -> String {
            // Links, code and numbers can be marked from macOS 26.4 on.
            if #available(macOS 26.4, *) {
                var marked = AttributedString(text)
                for range in TranslationText.protectedRanges(text) {
                    if let part = Range(range, in: marked) { marked[part].translation.skipsTranslation = true }
                }
                return try await session.translate(marked).targetText
            }
            return try await session.translate(text).targetText
        }
    }
}

@available(macOS 15.0, *)
private struct TranslationHost: View {
    let configuration: TranslationSession.Configuration
    let action: @MainActor (TranslationSession) async -> Void

    var body: some View {
        Color.clear.translationTask(configuration) { session in await action(session) }
    }
}
