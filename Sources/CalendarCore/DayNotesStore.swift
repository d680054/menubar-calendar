//
//  DayNotesStore.swift
//  User-entered tasks / notes keyed by calendar day. Persisted in UserDefaults
//  as a small [yyyy-MM-dd: String] dictionary so they survive feed refreshes
//  and app restarts.
//

import Foundation
import Combine

public final class DayNotesStore: ObservableObject {

    public static let shared = DayNotesStore()

    /// Notes keyed by "yyyy-MM-dd" local dates.
    @Published public private(set) var notes: [String: String] = [:]

    private let defaults: UserDefaults
    private let key = "calendar.dayNotes"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            notes = decoded
        }
    }

    /// Stable local-date key for a day.
    public static func key(for date: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Returns the note for a day, or nil when empty/absent.
    public func note(for date: Date) -> String? {
        guard let text = notes[Self.key(for: date)],
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    public func hasNote(for date: Date) -> Bool {
        note(for: date) != nil
    }

    /// Saves a day's note; whitespace-only text removes the note.
    public func setNote(_ text: String, for date: Date) {
        let k = Self.key(for: date)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if notes[k] != nil {
                notes[k] = nil
                persist()
            }
        } else if notes[k] != text {
            notes[k] = text
            persist()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(notes) {
            defaults.set(data, forKey: key)
        }
    }
}
