//
//  CalendarSource.swift
//  Registry of calendar feeds. Adding a new source (or a paid/pro source) means
//  adding one entry here — no UI or parser changes required.
//

import Foundation

/// The kind of content a feed provides. Drives colour and legend labelling.
public enum CalendarCategory: String, Codable, CaseIterable, Sendable {
    case solarTerms   // 中国节气
    case chinaHoliday // 中国法定节假日（含调休）
    case australia     // 澳大利亚公共假期
    case schoolHoliday // 澳大利亚学校假期
    case custom        // 用户自定义 ICS

    /// Stable accent colour per category (used for month-view dots).
    public var colorName: String {
        switch self {
        case .solarTerms: return "green"
        case .chinaHoliday: return "red"
        case .australia: return "blue"
        case .schoolHoliday: return "orange"
        case .custom: return "purple"
        }
    }

    /// Localized display name key.
    public var localizationKey: String {
        switch self {
        case .solarTerms: return "category.solar_terms"
        case .chinaHoliday: return "category.china_holiday"
        case .australia: return "category.australia"
        case .schoolHoliday: return "category.school_holiday"
        case .custom: return "category.custom"
        }
    }
}

/// Australian states/territories with their ICS feed slugs.
public enum AustraliaRegion: String, Codable, CaseIterable, Identifiable, Sendable {
    case nsw = "nsw"
    case vic = "vic"
    case qld = "qld"
    case sa  = "sa"
    case wa  = "wa"
    case act = "act"
    case tas = "tas"
    case nt  = "nt"

    public var id: String { rawValue }

    /// Localized region name key.
    public var localizationKey: String { "region.au.\(rawValue)" }

    /// Feed URL for this region. All verified reachable at build time.
    public var feedURL: URL? {
        URL(string: "https://www.simplecalendar.com.au/public-holidays/\(rawValue)/calendar.ics")
    }
}

/// A configured calendar feed. `isBuiltIn` feeds cannot be deleted by the user,
/// but can be toggled off; custom feeds are fully removable.
public struct CalendarSource: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var url: URL
    public var category: CalendarCategory
    public var isEnabled: Bool
    public var isBuiltIn: Bool

    /// Country this holiday feed belongs to ("au", "cn"), nil for custom feeds.
    public var countryID: String?
    /// Sub-region of the country ("qld", "nsw"), nil when the country has none.
    public var regionID: String?

    /// Reserved for future paid features — a pro source stays hidden unless the
    /// user has an active entitlement. MVP never sets this true.
    public var requiresPro: Bool
    /// Path under the app bundle's Resources for offline, bundled feeds (e.g.
    /// "SchoolHolidays/nsw.ics"). When set, the feed is read from the app
    /// bundle instead of fetching `url` over the network. nil for remote feeds.
    public var bundledResource: String?

    public init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        category: CalendarCategory,
        isEnabled: Bool = true,
        isBuiltIn: Bool = false,
        countryID: String? = nil,
        regionID: String? = nil,
        requiresPro: Bool = false,
        bundledResource: String? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.category = category
        self.isEnabled = isEnabled
        self.isBuiltIn = isBuiltIn
        self.countryID = countryID
        self.regionID = regionID
        self.requiresPro = requiresPro
        self.bundledResource = bundledResource
    }

    /// Whether this source should be fetched and displayed right now.
    public var isActive: Bool {
        isEnabled && !requiresPro
    }
}

/// The three preset feeds shipped with the app.
public enum PresetSources {
    public static let solarTermsURL = URL(string: "https://raw.githubusercontent.com/KaitoHH/24-jieqi-ics/master/23_solar_terms_2015-01-01_2050-12-31.ics")!

    public static let chinaHolidayURL = URL(string: "https://yangh9.github.io/ChinaCalendar/cal_holiday.ics")!

    /// Default Australian region is NSW; the user can switch in Settings.
    public static func australiaURL(region: AustraliaRegion) -> URL {
        region.feedURL ?? AustraliaRegion.nsw.feedURL!
    }

    /// Bundled school-holiday feed resource path inside the app bundle.
    public static func schoolHolidaysResource(region: AustraliaRegion) -> String {
        "SchoolHolidays/\(region.rawValue).ics"
    }

    /// Placeholder URL for the bundled school-holiday feed. The feed is read
    /// from `bundledResource`, not fetched; the scheme simply marks it local.
    public static func schoolHolidaysURL(region: AustraliaRegion) -> URL {
        URL(string: "bundled://school-holidays/\(region.rawValue).ics")!
    }

    /// Built-in school-holiday source for a region.
    public static func schoolHolidaySource(region: AustraliaRegion) -> CalendarSource {
        CalendarSource(
            name: "学校假期（\(region.rawValue.uppercased())）",
            url: schoolHolidaysURL(region: region),
            category: .schoolHoliday,
            isEnabled: true,
            isBuiltIn: true,
            regionID: region.rawValue,
            bundledResource: schoolHolidaysResource(region: region)
        )
    }

    /// Build the default source list for a fresh install.
    public static func defaults(australiaRegion: AustraliaRegion = .nsw) -> [CalendarSource] {
        [
            CalendarSource(
                name: "中国法定节假日",
                url: chinaHolidayURL,
                category: .chinaHoliday,
                isEnabled: true,
                isBuiltIn: true,
                countryID: "cn"
            ),
            CalendarSource(
                name: "澳大利亚公共假期（\(australiaRegion.rawValue.uppercased())）",
                url: australiaURL(region: australiaRegion),
                category: .australia,
                isEnabled: true,
                isBuiltIn: true,
                countryID: "au",
                regionID: australiaRegion.rawValue
            ),
            schoolHolidaySource(region: australiaRegion)
        ]
    }
}

/// How the menu bar item presents itself.
public enum MenuBarDisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case dateOnly            // 日历页图标（红条月份 + 日期数字）
    case dateNumber          // 纯数字，如 14
    case dateDayMonth        // 如 14 Dec / 12月14日
    case dateWeekdayDayMonth // 如 Mon 14 Dec / 周一 12月14日

    public var id: String { rawValue }
    public var localizationKey: String { "menubar.mode.\(rawValue)" }
}

/// Refresh cadence options for background ICS updates.
public enum RefreshInterval: String, Codable, CaseIterable, Identifiable, Sendable {
    case hourly = "hourly"
    case daily = "daily"
    case weekly = "weekly"

    public var id: String { rawValue }
    public var hours: Int {
        switch self {
        case .hourly: return 1
        case .daily: return 24
        case .weekly: return 168
        }
    }
    public var localizationKey: String { "refresh.\(rawValue)" }
}
