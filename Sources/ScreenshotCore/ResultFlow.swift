//
//  ResultFlow.swift
//  What the result panel of a scrolling capture does: which button does what,
//  when closing asks first, and what happens when something fails. No windows.
//

import Foundation

enum ResultButton: CaseIterable {
    case copy, save, share, preview, text, discard
}

enum ResultKey: Equatable {
    case button(ResultButton)
    /// Esc: like closing the window.
    case close

    /// The panel's keys: ⌘C, ⌘S, P, O and Esc.
    static func from(characters: String, keyCode: UInt16, command: Bool, otherModifiers: Bool) -> ResultKey? {
        if otherModifiers { return nil }
        if keyCode == 53 { return command ? nil : .close }
        switch (characters.lowercased(), command) {
        case ("c", true): return .button(.copy)
        case ("s", true): return .button(.save)
        case ("w", true): return .close
        case ("p", false): return .button(.preview)
        case ("o", false): return .button(.text)
        default: return nil
        }
    }
}

enum ResultWork: Equatable {
    case copying, saving, opening
    /// The share menu is open.
    case sharing
}

/// How a chosen sharing service ended.
enum ShareResult: Equatable {
    case shared, cancelled
    case failed(String)
}

enum ResultMessage: Equatable {
    case copyTooLarge, copyFailed
    /// This format failed; Save now offers the other one.
    case encodeFailed(ImageFormat)
    case previewFailed(String)
    case shareFailed(String)
}

/// Everything the flow does outside itself.
@MainActor
protocol ResultEffects: AnyObject {
    /// The format setting.
    var format: ImageFormat { get }
    /// Encodes off the main thread; nil if it cannot.
    func encode(_ format: ImageFormat, done: @escaping @MainActor (Data?) -> Void)
    func copy(_ data: Data) -> Bool
    /// `done` gets the written file, or nil if nothing was written.
    func save(_ data: Data, format: ImageFormat, done: @escaping @MainActor (URL?) -> Void)
    func openInPreview(_ data: Data, format: ImageFormat, done: @escaping @MainActor (Error?) -> Void)
    func recognizeText()
    /// Opens the share menu. `chose` says whether a service was picked from it;
    /// `done` how that service ended, possibly much later.
    func share(_ data: Data, format: ImageFormat, chose: @escaping @MainActor (Bool) -> Void,
               done: @escaping @MainActor (ShareResult) -> Void)
    /// True to throw the capture away.
    func confirmDiscard() -> Bool
    /// The clipboard (nil) or a file has the image.
    func delivered(file: URL?)
    /// Opened in Preview or sent to text recognition: no notification.
    func signal()
    func remember()
    /// Takes the panel away; `restoreFocus` returns to the earlier app.
    func close(restoreFocus: Bool)
    /// Back to the panel after a save panel.
    func takeFocus()
    /// The state below changed.
    func refresh()
}

@MainActor
final class ResultFlow {
    /// A PNG bigger than this is not put on the clipboard.
    nonisolated static let copyLimit = 200_000_000

    private weak var effects: ResultEffects?
    private let copyLimit: Int
    private(set) var work: ResultWork?
    private(set) var message: ResultMessage?
    /// Copied, saved, shared or opened: closing no longer asks.
    private(set) var delivered = false
    private(set) var closed = false
    private var asking = false
    private var fallback: ImageFormat?

    init(effects: ResultEffects, copyLimit: Int = ResultFlow.copyLimit) {
        self.effects = effects
        self.copyLimit = copyLimit
    }

    /// While true every button is off.
    var busy: Bool { work != nil || asking || closed }

    /// What Save writes: the setting, or the other one after it failed.
    var saveFormat: ImageFormat { fallback ?? effects?.format ?? .png }

    func press(_ button: ResultButton) {
        guard !busy, let effects else { return }
        switch button {
        case .copy: copy()
        case .save: save()
        case .share: share()
        case .preview: preview()
        case .text:
            message = nil
            effects.recognizeText()
            effects.signal()
            effects.remember()
            effects.refresh()
        case .discard: end(restoreFocus: true)
        }
    }

    func press(_ key: ResultKey) {
        switch key {
        case .button(let button): press(button)
        case .close: requestClose()
        }
    }

    /// Esc and the window's close button.
    func requestClose() {
        guard !busy, mayDiscard() else { return }
        end(restoreFocus: true)
    }

    /// A new scrolling capture wants the place. False keeps this one.
    func replace() -> Bool {
        if closed { return true }
        guard !busy, mayDiscard() else { return false }
        end(restoreFocus: false)
        return true
    }

    private func mayDiscard() -> Bool {
        if delivered { return true }
        asking = true
        defer { asking = false }
        return effects?.confirmDiscard() ?? true
    }

    private func end(restoreFocus: Bool) {
        closed = true
        effects?.close(restoreFocus: restoreFocus)
    }

    private func start(_ work: ResultWork, format: ImageFormat, then: @escaping @MainActor (Data) -> Void) {
        self.work = work
        message = nil
        effects?.refresh()
        effects?.encode(format) { [weak self] data in
            guard let self, !self.closed else { return }
            guard let data else {
                if work == .copying {
                    self.stop(.copyFailed)
                } else {
                    self.fallback = format == .png ? .jpg : .png
                    self.stop(.encodeFailed(format))
                }
                return
            }
            then(data)
        }
    }

    private func stop(_ message: ResultMessage?) {
        work = nil
        self.message = message
        effects?.refresh()
    }

    private func copy() {
        start(.copying, format: .png) { [weak self] data in
            guard let self, let effects = self.effects else { return }
            guard data.count <= self.copyLimit else { return self.stop(.copyTooLarge) }
            guard effects.copy(data) else { return self.stop(.copyFailed) }
            self.succeeded(file: nil)
        }
    }

    private func save() {
        let format = saveFormat
        start(.saving, format: format) { [weak self] data in
            self?.effects?.save(data, format: format) { url in
                guard let self, !self.closed else { return }
                if let url {
                    self.succeeded(file: url)
                } else {
                    self.stop(nil)
                    self.effects?.takeFocus()
                }
            }
        }
    }

    private func share() {
        let format = saveFormat
        start(.sharing, format: format) { [weak self] data in
            self?.effects?.share(data, format: format, chose: { chosen in
                guard let self, !self.closed else { return }
                self.stop(nil)
                if !chosen { self.effects?.takeFocus() }
            }, done: { result in
                guard let self, !self.closed else { return }
                switch result {
                case .shared:
                    self.delivered = true
                    self.effects?.signal()
                    self.effects?.remember()
                case .failed(let detail):
                    self.message = .shareFailed(detail)
                case .cancelled:
                    break
                }
                self.effects?.refresh()
            })
        }
    }

    private func succeeded(file: URL?) {
        work = nil
        delivered = true
        effects?.delivered(file: file)
        effects?.remember()
        end(restoreFocus: true)
    }

    private func preview() {
        let format = effects?.format ?? .png
        start(.opening, format: format) { [weak self] data in
            self?.effects?.openInPreview(data, format: format) { error in
                guard let self, !self.closed else { return }
                if let error { return self.stop(.previewFailed(error.localizedDescription)) }
                self.delivered = true
                self.effects?.signal()
                self.effects?.remember()
                self.stop(nil)
            }
        }
    }
}
