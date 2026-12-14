//
//  ICSParser.swift
//  Lightweight RFC 5545 (iCalendar) parser. No third-party dependencies.
//
//  Handles the subset of iCalendar needed for holiday / solar-term feeds:
//    - Line unfolding (continuation lines starting with space or tab)
//    - Property value unescaping (\n \, \; \\ )
//    - Parameter handling (VALUE=DATE, TZID=...)
//    - DTSTART / DTEND / SUMMARY / DESCRIPTION / UID / TRANSP / STATUS
//    - RRULE expansion for basic recurrence rules (FREQ, INTERVAL, COUNT, UNTIL, BYMONTH, BYMONTHDAY)
//    - VTIMEZONE blocks are skipped (we only need local dates)
//

import Foundation

/// A single parsed calendar event. All-day events use `Date` at day granularity.
public struct CalendarEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    /// Inclusive start date (day precision for all-day events).
    public var startDate: Date
    /// Exclusive end date per RFC 5545 semantics; equals `startDate` when absent.
    public var endDate: Date
    public var isAllDay: Bool
    public var description: String?
    public var transparency: Transparency

    public enum Transparency: String, Codable, Sendable {
        case opaque      // blocks time — treated as a real holiday
        case transparent // does not block time (e.g. "eve" events)
    }

    /// Number of days this event spans (minimum 1).
    public var daySpan: Int {
        let cal = Calendar(identifier: .gregorian)
        let start = cal.startOfDay(for: startDate)
        let end = cal.startOfDay(for: endDate)
        let days = cal.dateComponents([.day], from: start, to: end).day ?? 0
        return max(1, days + (isAllDay ? 0 : 1))
    }

    /// All calendar days this event covers, inclusive of the start day and
    /// exclusive of an all-day DTEND (RFC 5545: DTEND for DATE values is exclusive).
    public func coveredDays() -> [Date] {
        let cal = Calendar(identifier: .gregorian)
        var result: [Date] = []
        var cursor = cal.startOfDay(for: startDate)
        // For all-day events DTEND is exclusive, so stop before it.
        let limit = isAllDay ? cal.startOfDay(for: endDate) : cal.date(byAdding: .day, value: 1, to: cursor)!
        while cursor < limit {
            result.append(cursor)
            guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }
}

/// Errors surfaced by the parser. Parsing is best-effort: malformed events are
/// skipped rather than failing the whole feed.
public enum ICSParserError: Error, LocalizedError {
    case emptyData
    case notAnICalendar

    public var errorDescription: String? {
        switch self {
        case .emptyData: return "日历数据为空"
        case .notAnICalendar: return "数据不是有效的 iCalendar 文件"
        }
    }
}

public struct ICSParser {
    public init() {}

    /// Parse raw ICS text into events.
    /// - Parameters:
    ///   - text: The decoded ICS content.
    ///   - fallbackTimezone: Used when a DTSTART has no TZID and the calendar's
    ///     X-WR-TIMEZONE is absent or unknown.
    public func parse(text: String, fallbackTimezone: TimeZone = TimeZone(identifier: "Asia/Shanghai")!) -> [CalendarEvent] {
        let lines = unfold(lines: text.components(separatedBy: .newlines))

        var events: [CalendarEvent] = []
        var calendarTimezoneName: String?

        // First pass: collect the VCALENDAR-level timezone so bare DTSTARTs resolve correctly.
        for line in lines {
            if line.uppercased().hasPrefix("X-WR-TIMEZONE:") {
                let value = String(line.dropFirst("X-WR-TIMEZONE:".count)).trimmingCharacters(in: .whitespaces)
                calendarTimezoneName = value.isEmpty ? nil : value
                break
            }
        }

        var current: [String: (name: String, params: [String: String], value: String)] = [:]
        var inVTimezone = false
        var uidCounter = 0

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            // Skip VTIMEZONE bodies — we only need local calendar dates.
            if line.uppercased() == "BEGIN:VTIMEZONE" { inVTimezone = true; continue }
            if line.uppercased() == "END:VTIMEZONE" { inVTimezone = false; continue }
            if inVTimezone { continue }

            let (name, params, value) = splitProperty(line)

            switch name.uppercased() {
            case "BEGIN":
                if value.trimmingCharacters(in: .whitespaces).uppercased() == "VEVENT" {
                    current.removeAll(keepingCapacity: true)
                }
            case "END":
                if value.trimmingCharacters(in: .whitespaces).uppercased() == "VEVENT" {
                    if let event = buildEvent(from: current, uidCounter: &uidCounter, calendarTimezoneName: calendarTimezoneName, fallbackTimezone: fallbackTimezone) {
                        events.append(event)
                    }
                }
            default:
                // Last value wins for duplicated properties within a VEVENT.
                current[name.uppercased()] = (name, params, value)
            }
        }

        return deduplicated(events)
    }

    // MARK: - Line handling

    /// RFC 5545 §3.1: long lines are folded with a CRLF followed by a single
    /// whitespace character. Unfold by dropping that leading whitespace and
    /// joining onto the previous logical line.
    private func unfold(lines: [String]) -> [String] {
        var result: [String] = []
        for line in lines {
            if let first = line.first, (first == " " || first == "\t"), !result.isEmpty {
                result[result.count - 1] += String(line.dropFirst())
            } else {
                result.append(line)
            }
        }
        return result
    }

    /// Split `NAME;PARAM=VALUE:content` into its three parts.
    private func splitProperty(_ line: String) -> (String, [String: String], String) {
        guard let colonIndex = line.firstIndex(of: ":") else {
            return (line, [:], "")
        }
        let head = line[line.startIndex..<colonIndex]
        let value = unescape(String(line[line.index(after: colonIndex)...]))

        // The head may carry parameters separated by ';'. Only the first segment is the name.
        var params: [String: String] = [:]
        var name = String(head)
        if let semiIndex = head.firstIndex(of: ";") {
            name = String(head[head.startIndex..<semiIndex])
            for parameter in head[head.index(after: semiIndex)...].split(separator: ";") {
                let parts = parameter.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else { continue }
                params[String(parts[0]).uppercased()] = String(parts[1])
            }
        }
        return (name.trimmingCharacters(in: .whitespaces), params, value)
    }

    /// RFC 5545 §3.3.? — backslash escapes in text values.
    private func unescape(_ value: String) -> String {
        var result = ""
        var iterator = value.makeIterator()
        while let char = iterator.next() {
            if char == "\\" {
                guard let next = iterator.next() else { break }
                switch next {
                case "n", "N": result.append("\n")
                case ",": result.append(",")
                case ";": result.append(";")
                case "\\": result.append("\\")
                default: result.append(next)
                }
            } else {
                result.append(char)
            }
        }
        return result
    }

    // MARK: - Event construction

    private func buildEvent(
        from properties: [String: (name: String, params: [String: String], value: String)],
        uidCounter: inout Int,
        calendarTimezoneName: String?,
        fallbackTimezone: TimeZone
    ) -> CalendarEvent? {
        guard let startProperty = properties["DTSTART"] else { return nil }

        // Resolve the timezone for this event.
        var timezone = fallbackTimezone
        if let tzid = startProperty.params["TZID"], let resolved = TimeZone(identifier: tzid) {
            timezone = resolved
        } else if let calendarTzName = calendarTimezoneName, let resolved = TimeZone(identifier: calendarTzName) {
            timezone = resolved
        }

        var isAllDay = startProperty.params["VALUE"]?.uppercased() == "DATE"
        // Some feeds omit VALUE=DATE but still use a bare 8-digit date.
        if !isAllDay, isBareDate(startProperty.value) { isAllDay = true }

        guard let startDate = parseDateTime(startProperty.value, allDay: isAllDay, timezone: timezone) else { return nil }

        var endDate = startDate
        var endIsAllDay = isAllDay
        if let endProperty = properties["DTEND"] {
            let eAllDay = endProperty.params["VALUE"]?.uppercased() == "DATE" || isBareDate(endProperty.value)
            if let parsedEnd = parseDateTime(endProperty.value, allDay: eAllDay, timezone: timezone) {
                endDate = parsedEnd
                endIsAllDay = eAllDay
            }
        }

        // Expand recurrence rules into individual occurrences.
        var occurrences: [Date] = [startDate]
        if let rule = properties["RRULE"]?.value, !rule.isEmpty {
            occurrences = expandRecurrence(rule: rule, start: startDate, allDay: isAllDay, timezone: timezone)
        }

        let title = properties["SUMMARY"]?.value.trimmingCharacters(in: .whitespaces) ?? ""
        let description = properties["DESCRIPTION"]?.value
        let transparencyRaw = properties["TRANSP"]?.value.uppercased()
        let statusRaw = properties["STATUS"]?.value.uppercased()

        // Skip cancelled events.
        if statusRaw == "CANCELLED" { return nil }

        var result: [CalendarEvent] = []
        for occurrence in occurrences {
            uidCounter += 1
            let baseID = properties["UID"]?.value ?? ""
            let id = baseID.isEmpty ? "\(title)-\(occurrence.timeIntervalSince1970)-\(uidCounter)" : "\(baseID)#\(Int(occurrence.timeIntervalSince1970))"

            // Shift the end date by the same offset as the start moved.
            let offset = endDate.timeIntervalSince(startDate)
            result.append(CalendarEvent(
                id: id,
                title: title.isEmpty ? "未命名事件" : title,
                startDate: occurrence,
                endDate: occurrence.addingTimeInterval(offset),
                isAllDay: isAllDay || endIsAllDay,
                description: description?.isEmpty == true ? nil : description,
                transparency: (transparencyRaw == "TRANSPARENT") ? .transparent : .opaque
            ))
        }

        // Collapse to the first occurrence for callers that expect one event per UID.
        return result.first
    }

    private func isBareDate(_ value: String) -> Bool {
        let digits = value.filter { $0.isNumber }
        return digits.count == 8 && !value.contains("T") && !value.contains("Z")
    }

    /// Parse an iCalendar date-time. Supports DATE (20260101), DATETIME
    /// (20260101T090000) and UTC form (…Z).
    private func parseDateTime(_ value: String, allDay: Bool, timezone: TimeZone) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)

        // Basic format: 20260101 or 20260101T090000(Z)
        if trimmed.count >= 8, trimmed.prefix(8).allSatisfy({ $0.isNumber }) {
            let year = Int(trimmed.prefix(4)) ?? 1970
            let month = Int(trimmed.dropFirst(4).prefix(2)) ?? 1
            let day = Int(trimmed.dropFirst(6).prefix(2)) ?? 1

            var hour = 0, minute = 0, second = 0
            // Time portion follows the 'T' separator: 20260101T090000
            if trimmed.count >= 15 {
                let afterT = trimmed.dropFirst(9)
                hour = Int(afterT.prefix(2)) ?? 0
                minute = afterT.count >= 4 ? (Int(afterT.dropFirst(2).prefix(2)) ?? 0) : 0
                second = afterT.count >= 6 ? (Int(afterT.dropFirst(4).prefix(2)) ?? 0) : 0
            }

            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = day
            if !allDay {
                components.hour = hour
                components.minute = minute
                components.second = second
            }

            // A trailing Z means UTC regardless of the calendar timezone.
            let useUTC = trimmed.hasSuffix("Z")
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = useUTC ? TimeZone(secondsFromGMT: 0)! : timezone
            return cal.date(from: components)
        }

        // Fallback to ISO8601 parsing.
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: trimmed) { return date }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: trimmed)
    }

    // MARK: - RRULE expansion (basic subset)

    /// Expand a recurrence rule into concrete dates. Supports FREQ=DAILY/WEEKLY/
    /// MONTHLY/YEARLY with INTERVAL, COUNT, UNTIL, BYMONTH and BYMONTHDAY.
    /// Bounded to 500 occurrences so a malformed rule cannot hang the app.
    private func expandRecurrence(rule: String, start: Date, allDay: Bool, timezone: TimeZone) -> [Date] {
        var fields: [String: String] = [:]
        for part in rule.split(separator: ";") {
            let pieces = part.split(separator: "=", maxSplits: 1)
            guard pieces.count == 2 else { continue }
            fields[String(pieces[0]).uppercased()] = String(pieces[1])
        }

        let freq = (fields["FREQ"] ?? "DAILY").uppercased()
        let interval = max(1, Int(fields["INTERVAL"] ?? "") ?? 1)
        let count = Int(fields["COUNT"] ?? "") ?? 0
        var until: Date?
        if let rawUntil = fields["UNTIL"], let parsed = parseDateTime(rawUntil, allDay: false, timezone: TimeZone(secondsFromGMT: 0)!) {
            until = parsed
        }

        let byMonth = (fields["BYMONTH"] ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        let byMonthDay = (fields["BYMONTHDAY"] ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timezone

        var results: [Date] = []
        var cursor = start
        let maxOccurrences = 500

        for _ in 0..<maxOccurrences {
            if count > 0 && results.count >= count { break }
            if let until, cursor > until { break }

            // BYMONTH filter: skip occurrences outside the listed months.
            let monthMatches = byMonth.isEmpty || byMonth.contains(cal.component(.month, from: cursor))
            if monthMatches {
                // BYMONTHDAY filter for monthly rules.
                let dayOK: Bool
                if freq == "MONTHLY", !byMonthDay.isEmpty {
                    dayOK = byMonthDay.contains(cal.component(.day, from: cursor))
                } else {
                    dayOK = true
                }
                if dayOK { results.append(cursor) }
            }

            switch freq {
            case "DAILY":
                guard let next = cal.date(byAdding: .day, value: interval, to: cursor) else { break }
                cursor = next
            case "WEEKLY":
                guard let next = cal.date(byAdding: .weekOfYear, value: interval, to: cursor) else { break }
                cursor = next
            case "MONTHLY":
                guard let next = cal.date(byAdding: .month, value: interval, to: cursor) else { break }
                cursor = next
            case "YEARLY":
                guard let next = cal.date(byAdding: .year, value: interval, to: cursor) else { break }
                cursor = next
            default:
                // Unknown frequency — stop rather than loop forever.
                return results.isEmpty ? [start] : results
            }
        }

        return results.isEmpty ? [start] : results
    }

    /// Collapse events that share a UID, keeping the earliest occurrence.
    private func deduplicated(_ events: [CalendarEvent]) -> [CalendarEvent] {
        var seen: [String: CalendarEvent] = [:]
        for event in events {
            if let existing = seen[event.id] {
                if event.startDate < existing.startDate { seen[event.id] = event }
            } else {
                seen[event.id] = event
            }
        }
        return Array(seen.values).sorted { $0.startDate < $1.startDate }
    }
}