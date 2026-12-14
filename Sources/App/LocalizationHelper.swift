//
//  LocalizationHelper.swift
//  Simple localization helper for Chinese UI strings.
//

import Foundation

/// Returns a localized string for the given key in the requested language.
func localized(_ key: String, language: String) -> String {
    if language == "en" { return englishFallback(key) }
    return localized(key)
}

private func englishFallback(_ key: String) -> String {
    switch key {
    case "category.solar_terms": return "Chinese Solar Terms"
    case "category.china_holiday": return "Chinese Public Holidays"
    case "category.australia": return "Australian Public Holidays"
    case "category.custom": return "Custom Calendars"

    case "region.au.nsw": return "New South Wales (NSW)"
    case "region.au.vic": return "Victoria (VIC)"
    case "region.au.qld": return "Queensland (QLD)"
    case "region.au.sa": return "South Australia (SA)"
    case "region.au.wa": return "Western Australia (WA)"
    case "region.au.act": return "Australian Capital Territory (ACT)"
    case "region.au.tas": return "Tasmania (TAS)"
    case "region.au.nt": return "Northern Territory (NT)"

    case "menubar.mode.dateOnly": return "Calendar icon"
    case "menubar.mode.dateNumber": return "Day number"
    case "menubar.mode.dateDayMonth": return "Day + month"
    case "menubar.mode.dateWeekdayDayMonth": return "Weekday + day + month"

    case "refresh.hourly": return "Hourly"
    case "refresh.daily": return "Daily"
    case "refresh.weekly": return "Weekly"

    default: return key
    }
}

/// Returns a localized string for the given key, falling back to the key itself.
func localized(_ key: String) -> String {
    // For MVP, we use hardcoded Chinese strings since Localizable.strings
    // will be added in Resources/ later. This helper makes it easy to swap.
    let bundle = Bundle.main
    if let path = bundle.path(forResource: "Localizable", ofType: "strings"),
       let dict = NSDictionary(contentsOfFile: path) {
        return dict[key] as? String ?? key
    }
    // Fallback to hardcoded Chinese strings for MVP.
    return fallbackChinese(key)
}

private func fallbackChinese(_ key: String) -> String {
    switch key {
    case "category.solar_terms": return "中国节气"
    case "category.china_holiday": return "中国法定节假日"
    case "category.australia": return "澳大利亚公共假期"
    case "category.custom": return "自定义日历"

    case "region.au.nsw": return "新南威尔士州 (NSW)"
    case "region.au.vic": return "维多利亚州 (VIC)"
    case "region.au.qld": return "昆士兰州 (QLD)"
    case "region.au.sa": return "南澳大利亚州 (SA)"
    case "region.au.wa": return "西澳大利亚州 (WA)"
    case "region.au.act": return "首都领地 (ACT)"
    case "region.au.tas": return "塔斯马尼亚州 (TAS)"
    case "region.au.nt": return "北领地 (NT)"

    case "menubar.mode.dateOnly": return "日历图标"
    case "menubar.mode.dateNumber": return "仅日期数字"
    case "menubar.mode.dateDayMonth": return "日 + 月"
    case "menubar.mode.dateWeekdayDayMonth": return "星期 + 日 + 月"

    case "refresh.hourly": return "每小时"
    case "refresh.daily": return "每天"
    case "refresh.weekly": return "每周"

    default: return key
    }
}
