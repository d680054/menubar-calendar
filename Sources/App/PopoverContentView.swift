//
//  PopoverContentView.swift
//  Main popover content: month grid calendar with sidebar source toggles.
//

import SwiftUI
import AppKit

// MARK: - Floating tooltip (fast, drawn outside the popover)

/// A lightweight floating tip window so holiday names never overlap the grid.
final class TooltipController {
    static let shared = TooltipController()
    private var panel: NSPanel?

    func show(_ text: String) {
        hide()
        let font = NSFont.systemFont(ofSize: 11)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let lines = text.components(separatedBy: "\n")
        let sizes = lines.map { ($0 as NSString).size(withAttributes: attrs) }
        let width = max((sizes.map { $0.width }.max() ?? 0) + 28, 30)
        let height = sizes.reduce(0) { $0 + $1.height } + 10

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]

        let effect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        effect.material = .toolTip
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 6
        effect.layer?.masksToBounds = true

        let label = NSTextField(labelWithString: text)
        label.font = font
        label.alignment = .center
        label.frame = NSRect(x: 10, y: 5, width: width - 20, height: height - 10)
        effect.addSubview(label)
        panel.contentView = effect

        let mouse = NSEvent.mouseLocation
        panel.setFrameOrigin(NSPoint(x: mouse.x + 14, y: mouse.y - height - 12))
        panel.orderFront(nil)
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

// MARK: - Frosted glass background (matches the reference popover)

// MARK: - Design tokens (glassmorphism palette)

enum GlassPalette {
    /// Accent blue used for today, selection and highlights.
    static let accent = Color(red: 0x16 / 255, green: 0x85 / 255, blue: 0xF8 / 255)
    /// Primary text.
    static let primary = Color(red: 0x20 / 255, green: 0x21 / 255, blue: 0x24 / 255)
    /// Secondary text (lunar dates, headers).
    static let secondary = Color(red: 0x92 / 255, green: 0x97 / 255, blue: 0x9D / 255)
    /// Muted text (week numbers, adjacent-month days).
    static let muted = Color(red: 0xB5 / 255, green: 0xB8 / 255, blue: 0xBC / 255)
    /// Soft environmental blue tint.
    static let tint = Color(red: 0xEA / 255, green: 0xF3 / 255, blue: 0xFA / 255)
    /// Navigation arrows: muted dark grey.
    static let nav = Color(red: 0x5F / 255, green: 0x63 / 255, blue: 0x68 / 255)
}

struct PopoverContentView: View {
    @EnvironmentObject var manager: CalendarManager
    @State private var selectedMonth = Date()
    @State private var today = Date()
    @AppStorage("calendar.language") private var language = "zh"
    @AppStorage("calendar.showLunar") private var showLunar = true

    var body: some View {
        VStack(spacing: 0) {
            MonthHeaderView(
                selectedMonth: $selectedMonth,
                isRefreshing: manager.snapshot.isRefreshing,
                language: language,
                refreshAction: { manager.refreshAll() },
                openSettingsAction: openSettings
            )
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            Divider()

            MonthGridView(
                selectedMonth: selectedMonth,
                manager: manager,
                language: language,
                showLunar: showLunar,
                today: today
            )
        }
        .frame(width: 300)
        .onDisappear {
            TooltipController.shared.hide()
        }
        // The popover view is built once at launch and kept alive, so "today"
        // would otherwise stay frozen on the launch date. Refresh whenever the
        // panel is shown, at calendar midnight, and via a light minute check.
        .onReceive(NotificationCenter.default.publisher(for: .calendarPanelWillShow)) { _ in
            let now = Date()
            today = now
            selectedMonth = now
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshTodayIfNeeded()
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            refreshTodayIfNeeded()
        }
    }

    private func openSettings() {
        // Always go through the app delegate: it closes this panel first and
        // then creates or re-shows the settings window.
        NotificationCenter.default.post(name: .openSettingsWindow, object: nil)
    }

    /// Moves the "today" marker when the date rolls over. If the user was
    /// looking at the month that contained the previous today, follow the new
    /// day (including across a month/year boundary).
    private func refreshTodayIfNeeded() {
        let now = Date()
        let cal = Calendar.current
        guard !cal.isDate(now, inSameDayAs: today) else { return }
        let previousToday = today
        today = now
        if cal.isDate(selectedMonth, equalTo: previousToday, toGranularity: .month) {
            selectedMonth = now
        }
    }
}

extension Notification.Name {
    static let openSettingsWindow = Notification.Name("openSettingsWindow")
    static let calendarPanelWillShow = Notification.Name("calendarPanelWillShow")
}

// MARK: - Month Header View

struct MonthHeaderView: View {
    @Binding var selectedMonth: Date
    var isRefreshing: Bool
    var language: String

    private var monthFormatter: DateFormatter {
        let f = DateFormatter()
        if language == "en" {
            f.locale = Locale(identifier: "en_US")
            f.dateFormat = "MMMM yyyy"
        } else {
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "yyyy年M月"
        }
        return f
    }

    var body: some View {
        ZStack {
            Text(monthFormatter.string(from: selectedMonth))
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(GlassPalette.primary)

            HStack(spacing: 12) {
                Button(action: previousMonth) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(GlassPalette.primary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)

                // Jump back to today.
                Button(action: goToToday) {
                    Circle()
                        .fill(GlassPalette.primary)
                        .frame(width: 6, height: 6)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(language == "zh" ? "回到今天" : "Jump to today")

                Button(action: nextMonth) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(GlassPalette.primary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)

                Spacer()

                Menu {
                    Button(language == "zh" ? "设置…" : "Settings…") { openSettingsAction() }
                    Divider()
                    Button(language == "zh" ? "退出" : "Quit") { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13))
                        .foregroundColor(GlassPalette.primary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
    }

    var refreshAction: () -> Void = {}
    var openSettingsAction: () -> Void = {}

    private func previousMonth() {
        withAnimation(.easeInOut(duration: 0.2)) {
            selectedMonth = Calendar.current.date(byAdding: .month, value: -1, to: selectedMonth) ?? selectedMonth
        }
    }

    private func nextMonth() {
        withAnimation(.easeInOut(duration: 0.2)) {
            selectedMonth = Calendar.current.date(byAdding: .month, value: 1, to: selectedMonth) ?? selectedMonth
        }
    }

    private func goToToday() {
        withAnimation(.easeInOut(duration: 0.2)) {
            NotificationCenter.default.post(name: .calendarPanelWillShow, object: nil)
        }
    }
}

// MARK: - Month Grid View (compact rows + week numbers + tooltip)

/// One cell in the month grid; `inMonth == false` means it belongs to the
/// previous or next month and is rendered dimmed.
struct GridDay: Identifiable {
    let date: Date
    let inMonth: Bool
    var id: Date { date }
}

struct MonthGridView: View {
    let selectedMonth: Date
    @ObservedObject var manager: CalendarManager
    var language: String = "zh"
    var showLunar: Bool = true
    var today: Date = Date()

    private var rowHeight: CGFloat { showLunar ? 46 : 37 }
    private static let headerHeight: CGFloat = 20
    private static let weekColWidth: CGFloat = 20

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = language == "en" ? 1 : 1 // Monday start for both
        return cal
    }

    /// ISO 8601 week number for a given date.
    private func isoWeekNumber(for date: Date) -> Int {
        let cal = Calendar(identifier: .iso8601)
        let weekOfYear = cal.component(.weekOfYear, from: date)
        return weekOfYear
    }

    /// Day headers based on language.
    private var dayHeaders: [String] {
        if language == "en" {
            return ["M", "Tu", "W", "Th", "F", "Sa", "Su"]
        } else {
            return ["一", "二", "三", "四", "五", "六", "日"]
        }
    }

    /// Events grouped by start-of-day date, each tagged with its source colour.
    /// Within a day, public holidays sort before school holidays before custom
    /// feeds (deterministic, so backgrounds/dots do not flicker between reloads).
    private var eventsByDay: [Date: [DayEvent]] {
        let cal = Calendar(identifier: .gregorian)
        var colorsBySource: [UUID: Color] = [:]
        var categoriesBySource: [UUID: CalendarCategory] = [:]
        for source in manager.snapshot.sources {
            colorsBySource[source.id] = color(for: source.category)
            categoriesBySource[source.id] = source.category
        }

        var result: [Date: [DayEvent]] = [:]
        for (sourceID, events) in manager.snapshot.eventsBySource {
            let color = colorsBySource[sourceID] ?? .gray
            let category = categoriesBySource[sourceID] ?? .custom
            for event in events {
                for day in event.coveredDays() {
                    let startOfDay = cal.startOfDay(for: day)
                    result[startOfDay, default: []].append(
                        DayEvent(id: event.id, title: event.title, color: color, category: category)
                    )
                }
            }
        }
        for key in Array(result.keys) {
            result[key]?.sort { categoryRank($0.category) < categoryRank($1.category) }
        }
        return result
    }

    private func categoryRank(_ category: CalendarCategory) -> Int {
        switch category {
        case .chinaHoliday, .australia: return 0
        case .schoolHoliday: return 1
        case .custom: return 2
        case .solarTerms: return 3
        }
    }

    private func color(for category: CalendarCategory) -> Color {
        switch category.colorName {
        case "green": return .green
        case "red": return .red
        case "blue": return .blue
        case "orange": return .orange
        case "purple": return .purple
        default: return .gray
        }
    }

    /// Build the grid rows with week numbers.
    private var gridRows: [(weekNumber: Int, days: [GridDay])] {
        let cal = calendar
        guard let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: selectedMonth)),
              let range = cal.range(of: .day, in: .month, for: monthStart),
              let gridStart = cal.date(byAdding: .day, value: -leadingOffset(for: monthStart, cal: cal), to: monthStart)
        else { return [] }

        let offset = leadingOffset(for: monthStart, cal: cal)

        // Always show six week rows so the popover keeps a stable size and the
        // trailing days of the next month fill the last row, as in the reference.
        let neededRows = (offset + range.count + 6) / 7
        let rowCount = max(neededRows, 6)
        var rows: [(weekNumber: Int, days: [GridDay])] = []

        for row in 0..<rowCount {
            var days: [GridDay] = []
            for column in 0..<7 {
                guard let date = cal.date(byAdding: .day, value: row * 7 + column, to: gridStart) else { continue }
                let inMonth = cal.isDate(date, equalTo: monthStart, toGranularity: .month)
                days.append(GridDay(date: date, inMonth: inMonth))
            }
            let week = days.first.map { isoWeekNumber(for: $0.date) } ?? 0
            rows.append((weekNumber: week, days: days))
        }

        return rows
    }

    /// Monday-based offset (0 = Monday ... 6 = Sunday) of the month's first day.
    private func leadingOffset(for monthStart: Date, cal: Calendar) -> Int {
        let firstWeekday = cal.component(.weekday, from: monthStart)
        return (firstWeekday + 5) % 7
    }

    var body: some View {
        let evtsByDay = eventsByDay
        let rows = gridRows

        VStack(spacing: 0) {
            // Day header row with week number column.
            HStack(spacing: 0) {
                // Week number header (blank).
                Text("")
                    .font(.system(size: 8))
                    .frame(width: Self.weekColWidth)

                ForEach(Array(dayHeaders.enumerated()), id: \.offset) { _, header in
                    Text(header)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(GlassPalette.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: Self.headerHeight)

            // Date rows.
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                HStack(spacing: 0) {
                    // Week number column.
                    Text(row.weekNumber > 0 ? "\(row.weekNumber)" : "")
                        .font(.system(size: 8.5, weight: .regular, design: .rounded))
                        .foregroundColor(GlassPalette.muted)
                        .frame(width: Self.weekColWidth, alignment: .trailing)
                        .padding(.trailing, 4)

                    // Day cells.
                    ForEach(row.days) { day in
                        let lunar = LunarCalendarHelper.label(for: day.date)
                        DayCellView(
                            date: day.date,
                            dayEvents: day.inMonth
                                ? (evtsByDay[Calendar.current.startOfDay(for: day.date)] ?? [])
                                : [],
                            isToday: Calendar.current.isDate(day.date, inSameDayAs: today),
                            isOutsideMonth: !day.inMonth,
                            lunarText: showLunar && day.inMonth ? lunar.text : nil,
                            lunarIsFestival: lunar.isFestival,
                            cellHeight: rowHeight,
                            language: language
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: rowHeight)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
    }
}

// MARK: - Day Cell View (with hover tooltip for events)

/// One event shown in a day cell, carrying the colour of its source.
struct DayEvent: Identifiable {
    let id: String
    let title: String
    let color: Color
    let category: CalendarCategory
}

struct DayCellView: View {
    let date: Date
    let dayEvents: [DayEvent]
    let isToday: Bool
    var isOutsideMonth: Bool = false
    var lunarText: String? = nil
    var lunarIsFestival: Bool = false
    var cellHeight: CGFloat = 37
    var language: String = "zh"

    @State private var isHovered = false
    @State private var hoverWork: DispatchWorkItem?

    private var dayNumber: Int {
        Calendar.current.component(.day, from: date)
    }

    /// Tooltip text: one event per line.
    private var tooltipText: String? {
        guard !dayEvents.isEmpty else { return nil }
        return dayEvents.map(\.title).joined(separator: "\n")
    }

    /// Soft background tint for days covered by the Australian school holidays
    /// feed only (continuous spans get every day shaded). Other holidays keep
    /// their coloured dots but no background block.
    private var highlightColor: Color? {
        guard dayEvents.contains(where: { $0.category == .schoolHoliday }) else { return nil }
        return Color.orange.opacity(0.10)
    }

    /// Events shown as dots under the day number: everything except school
    /// holidays, which are already marked by the background block.
    private var dotEvents: [DayEvent] {
        dayEvents.filter { $0.category != .schoolHoliday }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("\(dayNumber)")
                .font(.system(size: 13, weight: isToday ? .semibold : .regular))
                .foregroundColor(isToday ? .white : (isOutsideMonth ? GlassPalette.muted : GlassPalette.primary))
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(isToday ? GlassPalette.accent : Color.clear)
                )

            if let lunarText {
                Text(lunarText)
                    .font(.system(size: 9))
                    .foregroundColor(lunarIsFestival ? GlassPalette.accent : GlassPalette.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 1)
            }

            // Event dots (max 3).
            HStack(spacing: 2) {
                ForEach(dotEvents.prefix(3)) { event in
                    Circle()
                        .fill(event.color)
                        .frame(width: 4, height: 4)
                }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity)
        .frame(height: cellHeight)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(highlightColor ?? Color.clear)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 1)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isHovered && !isToday ? GlassPalette.accent.opacity(0.10) : Color.clear)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 1)
            }
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            hoverWork?.cancel()
            if hovering, !dayEvents.isEmpty {
                let work = DispatchWorkItem {
                    if let tooltipText { TooltipController.shared.show(tooltipText) }
                }
                hoverWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
            } else {
                TooltipController.shared.hide()
            }
        }
    }

    private func colorForCategory(_ category: CalendarCategory) -> Color {
        switch category.colorName {
        case "green": return .green
        case "red": return .red
        case "blue": return .blue
        case "orange": return .orange
        case "purple": return .purple
        default: return .gray
        }
    }
}
