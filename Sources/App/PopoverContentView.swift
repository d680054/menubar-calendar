//
//  PopoverContentView.swift
//  Main popover content: month grid calendar with sidebar source toggles.
//

import SwiftUI
import AppKit

// MARK: - Floating tooltip (fast, drawn outside the popover)

/// Draws the wrapped tooltip text itself (an NSTextField label could truncate
/// long single-line titles instead of wrapping them).
final class TooltipLabelView: NSView {
    var attributed: NSAttributedString = NSAttributedString(string: "")
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        attributed.draw(
            with: bounds,
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
    }
}

/// A lightweight floating tip window so holiday names never overlap the grid.
final class TooltipController {
    static let shared = TooltipController()
    private(set) var panel: NSPanel?

    /// Shows a floating tooltip near `anchor` (mouse location by default).
    /// The box sizes itself to the text (wrapping long lines) and flips to the
    /// left / above the anchor when it would otherwise run off the screen.
    func show(_ text: String, anchor: NSPoint? = nil) {
        hide()
        let font = NSFont.systemFont(ofSize: 11)
        let paragraph = NSMutableParagraphStyle()
        // Every line of a day with several events starts at the same edge.
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byWordWrapping
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph]
        let attributed = NSAttributedString(string: text, attributes: attrs)
        let maxTextWidth: CGFloat = 260
        let naturalWidth = ceil((text.components(separatedBy: "\n")
            .map { ($0 as NSString).size(withAttributes: attrs).width }
            .max() ?? 0))
        let wrapWidth = max(min(naturalWidth, maxTextWidth), 18)
        let bounding = attributed.boundingRect(
            with: NSSize(width: wrapWidth, height: 2000),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        // Wrapped lines end short of the limit: keep the two sides even.
        let textWidth = max(min(ceil(bounding.width) + 1, wrapWidth), 18)
        let textHeight = ceil(bounding.height)
        let horizontalPadding: CGFloat = 12
        let verticalPadding: CGFloat = 7
        let width = textWidth + horizontalPadding * 2
        let height = textHeight + verticalPadding * 2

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

        let label = TooltipLabelView(frame: NSRect(
            x: horizontalPadding,
            y: verticalPadding,
            width: textWidth,
            height: textHeight
        ))
        label.attributed = attributed
        effect.addSubview(label)
        panel.contentView = effect

        let point = anchor ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        let visible = screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gap: CGFloat = 12
        let margin: CGFloat = 8

        // Prefer below-right of the cursor; flip left/above when close to an edge.
        var x = point.x + 14
        if x + width > visible.maxX - margin {
            x = point.x - width - 14
        }
        var y = point.y - height - gap
        if y < visible.minY + margin {
            y = point.y + gap
        }
        // Clamp as a last resort (e.g. tiny screens or very long tooltips).
        x = min(max(x, visible.minX + margin), max(visible.minX + margin, visible.maxX - width - margin))
        y = min(max(y, visible.minY + margin), max(visible.minY + margin, visible.maxY - height - margin))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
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
    @StateObject private var notesStore = DayNotesStore.shared
    @State private var selectedMonth = Date()
    @State private var today = Date()
    @State private var selectedDay: Date?
    @State private var noteDraft = ""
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
            // The month buttons make the row 4 pt taller than its text.
            .padding(.top, 8)
            .padding(.bottom, 4)

            Divider()

            MonthGridView(
                selectedMonth: selectedMonth,
                manager: manager,
                language: language,
                showLunar: showLunar,
                today: today,
                notesStore: notesStore,
                selectedDay: selectedDay,
                onSelectDay: selectDay
            )

            if let day = selectedDay {
                Divider()
                DayNoteEditor(
                    date: day,
                    text: $noteDraft,
                    language: language,
                    onTextChange: { newValue in
                        // Ignore teardown updates (closing/switching day clears
                        // the draft) so Done/close never wipes a saved note.
                        if let selected = selectedDay,
                           Calendar.current.isDate(selected, inSameDayAs: day) {
                            notesStore.setNote(newValue, for: day)
                        }
                    },
                    onDelete: {
                        noteDraft = ""
                        notesStore.setNote("", for: day)
                    },
                    onDone: {
                        notesStore.setNote(noteDraft, for: day)
                        closeEditor()
                    }
                )
            }
        }
        .frame(width: 300)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { reportContentHeight(proxy.size.height) }
                    .onChange(of: proxy.size.height) { newHeight in
                        reportContentHeight(newHeight)
                    }
            }
        )
        .onDisappear {
            TooltipController.shared.hide()
        }
        // The popover view is built once at launch and kept alive, so "today"
        // would otherwise stay frozen on the launch date. Refresh whenever the
        // panel is shown, at calendar midnight, and via a light minute check.
        .onReceive(NotificationCenter.default.publisher(for: .calendarPanelWillShow)) { _ in
            let now = Date()
            if let previousDay = selectedDay {
                notesStore.setNote(noteDraft, for: previousDay)
            }
            today = now
            selectedMonth = now
            selectedDay = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .calendarNoteDemo)) { _ in
            let now = Date()
            today = now
            selectedMonth = now
            selectedDay = Calendar.current.startOfDay(for: now)
            noteDraft = notesStore.note(for: now) ?? ""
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

    /// Opens the per-day note editor for the tapped day.
    private func selectDay(_ date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        if let selectedDay {
            if Calendar.current.isDate(selectedDay, inSameDayAs: day) { return }
            // Persist the previous day's draft before switching editors.
            notesStore.setNote(noteDraft, for: selectedDay)
        }
        selectedDay = day
        noteDraft = notesStore.note(for: day) ?? ""
    }

    private func closeEditor() {
        selectedDay = nil
    }

    /// Lets the AppDelegate resize the popover panel vertically when the note
    /// editor opens/closes.
    private func reportContentHeight(_ height: CGFloat) {
        guard height > 50 else { return }
        NotificationCenter.default.post(name: .calendarPanelHeightChanged, object: height)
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
    static let calendarPanelHeightChanged = Notification.Name("calendarPanelHeightChanged")
    static let calendarNoteDemo = Notification.Name("calendarNoteDemo")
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

            HStack(spacing: 0) {
                Button(action: previousMonth) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(GlassPalette.primary)
                        .navTarget()
                }
                .buttonStyle(.plain)
                .padding(.leading, -2.5) // The arrow stays where it was.

                // Jump back to today.
                Button(action: goToToday) {
                    Circle()
                        .fill(GlassPalette.primary)
                        .frame(width: 6, height: 6)
                        .navTarget()
                }
                .buttonStyle(.plain)
                .help(language == "zh" ? "回到今天" : "Jump to today")

                Button(action: nextMonth) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(GlassPalette.primary)
                        .navTarget()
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

private extension View {
    /// A month button, 23 pt square to click.
    func navTarget() -> some View {
        frame(width: 23, height: 23).contentShape(Rectangle())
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
    @ObservedObject var notesStore: DayNotesStore
    var selectedDay: Date? = nil
    var onSelectDay: (Date) -> Void = { _ in }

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
                        let note = day.inMonth ? notesStore.note(for: day.date) : nil
                        let isSelected = day.inMonth && (selectedDay.map {
                            Calendar.current.isDate($0, inSameDayAs: day.date)
                        } ?? false)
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
                            language: language,
                            note: note,
                            isSelected: isSelected,
                            onTap: { if day.inMonth { onSelectDay(day.date) } }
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
    var note: String? = nil
    var isSelected: Bool = false
    var onTap: () -> Void = {}

    @State private var isHovered = false
    @State private var hoverWork: DispatchWorkItem?

    private var dayNumber: Int {
        Calendar.current.component(.day, from: date)
    }

    /// Tooltip text: one event per line, plus the day's own note when present.
    private var tooltipText: String? {
        var lines = dayEvents.map(\.title)
        if let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append(note)
        }
        guard !lines.isEmpty else { return nil }
        return lines.joined(separator: "\n")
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

            // Event dots (max 3); a day's own note gets a teal dot.
            HStack(spacing: 2) {
                ForEach(dotEvents.prefix(note != nil ? 2 : 3)) { event in
                    Circle()
                        .fill(event.color)
                        .frame(width: 4, height: 4)
                }
                if note != nil {
                    Circle()
                        .fill(Color(red: 0.18, green: 0.70, blue: 0.56))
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
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(GlassPalette.accent, lineWidth: 1.5)
                        .padding(.horizontal, 2)
                        .padding(.vertical, 1)
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
        .onHover { hovering in
            isHovered = hovering
            hoverWork?.cancel()
            if hovering, tooltipText != nil {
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

// MARK: - Day Note Editor (inline panel below the month grid)

struct DayNoteEditor: View {
    let date: Date
    @Binding var text: String
    var language: String
    var onTextChange: (String) -> Void
    var onDelete: () -> Void
    var onDone: () -> Void

    private var dateTitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: language == "en" ? "en_US" : "zh_CN")
        f.dateFormat = language == "en" ? "EEE, d MMM yyyy" : "M月d日 EEE"
        return f.string(from: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(dateTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(GlassPalette.primary)
                Spacer()
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(language == "zh" ? "清除" : "Clear") {
                        text = ""
                        onDelete()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(.red.opacity(0.85))
                }
                Button(language == "zh" ? "完成" : "Done") { onDone() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(GlassPalette.accent)
            }
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(language == "zh" ? "记录这天的任务或备注…" : "Add a task or note for this day…")
                        .font(.system(size: 12))
                        .foregroundColor(GlassPalette.secondary.opacity(0.85))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                    .frame(height: 62)
                    .background(Color.white.opacity(0.72))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.black.opacity(0.10), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .onChange(of: text) { newValue in
                onTextChange(newValue)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
