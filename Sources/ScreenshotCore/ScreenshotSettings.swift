//
//  ScreenshotSettings.swift
//  Stored screenshot options (UserDefaults keys under "screenshot.").
//

import Foundation

enum ImageFormat: String, CaseIterable {
    case jpg, png
}

final class ScreenshotSettings {
    static let shared = ScreenshotSettings()

    private let defaults: UserDefaults
    private let shortcutKey = "screenshot.shortcut"
    private let formatKey = "screenshot.format"
    private let folderKey = "screenshot.saveFolder"

    private let lastRegionKey = "screenshot.lastRegion"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Nil means the user cleared it. Never set: the default shortcut.
    var shortcut: Shortcut? {
        get {
            guard let data = defaults.data(forKey: shortcutKey) else { return .standard }
            return try? JSONDecoder().decode(Shortcut.self, from: data)
        }
        set {
            // Empty data marks "cleared", distinct from "never set".
            let data = newValue.flatMap { try? JSONEncoder().encode($0) } ?? Data()
            defaults.set(data, forKey: shortcutKey)
        }
    }

    /// None until the user records one.
    var timedShortcut: Shortcut? {
        get { defaults.data(forKey: "screenshot.timedShortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "screenshot.timedShortcut") }
    }

    /// The delay of the timed screenshot's shortcut, in seconds.
    var timedDelay: Int {
        get {
            let stored = defaults.integer(forKey: "screenshot.timedDelay")
            return TimedCapture.delays.contains(stored) ? stored : TimedCapture.defaultDelay
        }
        set { defaults.set(newValue, forKey: "screenshot.timedDelay") }
    }

    var format: ImageFormat {
        get { defaults.string(forKey: formatKey).flatMap(ImageFormat.init) ?? .jpg }
        set { defaults.set(newValue.rawValue, forKey: formatKey) }
    }

    var lastRegion: LastRegion? {
        get {
            defaults.data(forKey: lastRegionKey)
                .flatMap { try? JSONDecoder().decode(LastRegion.self, from: $0) }
        }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: lastRegionKey) }
    }

    var markColor: MarkColor {
        get { defaults.string(forKey: "screenshot.markColor").flatMap(MarkColor.init) ?? .red }
        set { defaults.set(newValue.rawValue, forKey: "screenshot.markColor") }
    }

    var coverColor: MarkColor {
        get { defaults.string(forKey: "screenshot.coverColor").flatMap(MarkColor.init) ?? .black }
        set { defaults.set(newValue.rawValue, forKey: "screenshot.coverColor") }
    }

    var markerColor: MarkColor {
        get {
            defaults.string(forKey: "screenshot.markerColor").flatMap(MarkColor.init)
                .flatMap { MarkColor.markers.contains($0) ? $0 : nil } ?? .markerYellow
        }
        set { defaults.set(newValue.rawValue, forKey: "screenshot.markerColor") }
    }

    /// Each tool remembers its own size.
    var markSizes: [MarkTool: CGFloat] {
        get {
            var sizes: [MarkTool: CGFloat] = [:]
            for tool in MarkTool.allCases {
                if let value = defaults.object(forKey: "screenshot.size.\(tool.rawValue)") as? Double {
                    sizes[tool] = CGFloat(value)
                }
            }
            return sizes
        }
        set {
            for (tool, value) in newValue {
                defaults.set(Double(value), forKey: "screenshot.size.\(tool.rawValue)")
            }
        }
    }

    private func flag(_ key: String, _ fallback: Bool) -> Bool {
        defaults.object(forKey: "screenshot.\(key)") as? Bool ?? fallback
    }

    private func setFlag(_ key: String, _ value: Bool) { defaults.set(value, forKey: "screenshot.\(key)") }

    var margin: Bool {
        get { flag("margin", false) }
        set { setFlag("margin", newValue) }
    }
    var windowShadow: Bool {
        get { flag("windowShadow", true) }
        set { setFlag("windowShadow", newValue) }
    }
    var transparentBackground: Bool {
        get { flag("transparentBackground", true) }
        set { setFlag("transparentBackground", newValue) }
    }
    var notifies: Bool {
        get { flag("notify", true) }
        set { setFlag("notify", newValue) }
    }
    var playsSound: Bool {
        get { flag("sound", true) }
        set { setFlag("sound", newValue) }
    }
    var haptics: Bool {
        get { flag("haptics", true) }
        set { setFlag("haptics", newValue) }
    }

    var finishOptions: FinishOptions {
        FinishOptions(margin: margin, windowShadow: windowShadow,
                      transparent: format == .png && transparentBackground)
    }

    /// Nil means unspecified: Save asks each time.
    var saveFolder: URL? {
        get {
            guard let path = defaults.string(forKey: folderKey), !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set { defaults.set(newValue?.path, forKey: folderKey) }
    }
}
