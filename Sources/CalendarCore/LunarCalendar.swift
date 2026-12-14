//
//  LunarCalendar.swift
//  Chinese lunar calendar labels for month-view cells.
//

import Foundation

/// Provides the Chinese lunar date (or festival name) shown under a day number.
public enum LunarCalendarHelper {

    private static let chinese = Calendar(identifier: .chinese)

    private static let dayNames: [String] = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]

    private static let monthNames: [String] = [
        "正月", "二月", "三月", "四月", "五月", "六月",
        "七月", "八月", "九月", "十月", "冬月", "腊月"
    ]

    /// Lunar festivals keyed by (lunar month, lunar day).
    private static let festivals: [Int: [Int: String]] = [
        1: [1: "春节", 15: "元宵"],
        2: [2: "龙抬头"],
        5: [5: "端午"],
        7: [7: "七夕", 15: "中元"],
        8: [15: "中秋"],
        9: [9: "重阳"],
        12: [8: "腊八"]
    ]

    /// Text to display and whether it is a festival (rendered in red).
    public static func label(for date: Date) -> (text: String, isFestival: Bool) {
        let comps = chinese.dateComponents([.month, .day], from: date)
        guard let month = comps.month, let day = comps.day,
              month >= 1, month <= 12, day >= 1, day <= 30 else {
            return ("", false)
        }

        if let festival = festivals[month]?[day] {
            return (festival, true)
        }

        // New Year's Eve falls on the last day of the 12th lunar month.
        if month == 12, day >= 29 {
            let next = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: date) ?? date
            let nextComps = chinese.dateComponents([.month, .day], from: next)
            if nextComps.month == 1, nextComps.day == 1 {
                return ("除夕", true)
            }
        }

        if day == 1 {
            return (monthNames[month - 1], false)
        }
        return (dayNames[day - 1], false)
    }
}
