//
//  AppSettings.swift
//  UserDefaults-backed preferences. Kept separate from the event cache so user
//  choices survive feed refreshes and can be reset independently.
//

import Foundation

/// Singleton settings store. All keys are namespaced to avoid collisions.
public final class AppSettings {

    public static let shared = AppSettings()

    private let defaults: UserDefaults
    private let queue = DispatchQueue(label: "com.menubar-calendar.settings")

    private enum Keys {
        static let sources = "calendar.sources"
        static let australiaRegion = "calendar.australiaRegion"
        static let refreshInterval = "calendar.refreshInterval"
        static let menuBarMode = "calendar.menuBarMode"
        static let proUnlocked = "calendar.proUnlocked" // reserved; MVP never sets true
        static let language = "calendar.language"
    }

    private init() {
        defaults = UserDefaults.standard
    }

    // MARK: - Sources

    /// Persisted source list. Falls back to presets on first launch or decode failure.
    public var sources: [CalendarSource] {
        get {
            if let data = defaults.data(forKey: Keys.sources),
               let decoded = try? JSONDecoder().decode([CalendarSource].self, from: data) {
                return decoded
            }
            return PresetSources.defaults()
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.sources)
            }
        }
    }

    // MARK: - Australia region

    public var australiaRegion: AustraliaRegion {
        get {
            if let raw = defaults.string(forKey: Keys.australiaRegion),
               let region = AustraliaRegion(rawValue: raw) {
                return region
            }
            return .nsw
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.australiaRegion) }
    }

    // MARK: - Refresh interval

    public var refreshInterval: RefreshInterval {
        get {
            if let raw = defaults.string(forKey: Keys.refreshInterval),
               let hours = Int(raw),
               let interval = RefreshInterval.allCases.first(where: { $0.hours == hours }) {
                return interval
            }
            return .weekly
        }
        set { defaults.set(String(newValue.hours), forKey: Keys.refreshInterval) }
    }

    // MARK: - Menu bar display mode

    public var menuBarMode: MenuBarDisplayMode {
        get {
            if let raw = defaults.string(forKey: Keys.menuBarMode),
               let mode = MenuBarDisplayMode(rawValue: raw) {
                return mode
            }
            // Older builds stored modes that no longer exist.
            return .dateOnly
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.menuBarMode) }
    }

    // MARK: - Language (Chinese / English calendar display)

    public var language: String {
        get {
            return defaults.string(forKey: Keys.language) ?? "zh"
        }
        set { defaults.set(newValue, forKey: Keys.language) }
    }

    // MARK: - Pro (reserved, not implemented in MVP)

    /// Placeholder for future paid entitlement. Always false in the MVP; the UI
    /// shows a "coming soon" entry point but never gates real features on it.
    public var proUnlocked: Bool {
        get { defaults.bool(forKey: Keys.proUnlocked) }
        set { /* intentionally ignored until Pro ships */ }
    }

    /// Resets all settings to factory defaults (used by a future "reset" button).
    public func resetToDefaults() {
        for key in [Keys.sources, Keys.australiaRegion, Keys.refreshInterval, Keys.menuBarMode] {
            defaults.removeObject(forKey: key)
        }
    }
}
