//
//  SettingsView.swift
//  Settings window: AU region, refresh interval, menu bar display mode, language, custom ICS URLs.
//

import SwiftUI
import AppKit

// SwiftUI bridge kept only for the settings window background.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blending: NSVisualEffectView.BlendingMode = .behindWindow
    var isEmphasized: Bool = true

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        view.isEmphasized = isEmphasized
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
        view.state = .active
        view.isEmphasized = isEmphasized
    }
}


struct SettingsView: View {
    @EnvironmentObject var manager: CalendarManager
    @State private var newSourceName = ""
    @State private var newSourceURL = ""
    @State private var showProAlert = false
    @AppStorage("calendar.language") private var language = "zh"
    @AppStorage("calendar.showLunar") private var showLunar = true
    @State private var menuBarMode: MenuBarDisplayMode = AppSettings.shared.menuBarMode

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .popover)
            Color.white.opacity(0.6)

            TabView {
                calendarSettings
                    .tabItem { Text(language == "en" ? "Calendar" : "日历") }
                ScreenshotSettingsView()
                    .tabItem { Text(language == "en" ? "Screenshot" : "截图") }
            }
            .padding(.top, 14)
        }
        // Fixed size so the hosting controller always reports a concrete fitting
        // size; without it the grouped Form's scroll view collapses and the
        // window opens as a tiny sliver.
        .frame(width: 480, height: 560)
        .alert(language == "en" ? "Pro Features" : "专业版功能", isPresented: $showProAlert) {
            Button(language == "en" ? "OK" : "知道了", role: .cancel) {}
        } message: {
            Text(language == "en"
                 ? "Pro features (multi-calendar sync, lunar calendar, reminders, etc.) will be available in future versions."
                 : "专业版功能（多日历同步、农历、提醒等）将在后续版本推出。")
        }
    }

    private var calendarSettings: some View {
                Form {
                // MARK: - Language / Display
                Section(header: Text(language == "en" ? "Display" : "显示语言")) {
                    Picker(language == "en" ? "Calendar language" : "日历语言", selection: $language) {
                        Text("中文").tag("zh")
                        Text("English").tag("en")
                    }
                    .pickerStyle(.segmented)

                    Toggle(isOn: $showLunar) {
                        Text(language == "en" ? "Show lunar dates" : "显示农历")
                    }
                }

                // MARK: - Public holidays + school holidays (country → region)
                Section(header: Text(language == "en" ? "Public & School Holidays" : "公共假期与学校假期")) {
                    ForEach(holidayCountries, id: \.id) { country in
                        Toggle(isOn: countryBinding(country.id)) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(color(for: country.category))
                                    .frame(width: 8, height: 8)
                                Text(countryTitle(country.id))
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        if country.id == "au" {
                            HStack {
                                Text(language == "en" ? "Region" : "州/领地")
                                Spacer()
                                Picker("", selection: regionBinding) {
                                    ForEach(AustraliaRegion.allCases) { region in
                                        Text(localized(region.localizationKey, language: language))
                                            .tag(region)
                                    }
                                }
                                .labelsHidden()
                                .disabled(!countryBinding(country.id).wrappedValue && !schoolHolidayEnabled)
                            }
                            .padding(.leading, 16)
                            .opacity(countryBinding(country.id).wrappedValue ? 1 : 0.45)
                        }
                    }

                    if let schoolSource = manager.snapshot.sources.first(where: { $0.category == .schoolHoliday }) {
                        Toggle(isOn: schoolHolidayBinding(schoolSource)) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(color(for: .schoolHoliday))
                                    .frame(width: 8, height: 8)
                                Text(language == "en" ? "Australian School Holidays" : "澳大利亚学校假期")
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        Text(language == "en"
                             ? "Term dates from simplecalendar.com.au, based on state education department publications. Not an official government publication."
                             : "数据来源：simplecalendar.com.au（基于各州教育部公布，非官方出版物）")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, 16)
                    }
                }

                // MARK: - Startup
                Section(header: Text(language == "en" ? "Startup" : "启动")) {
                    Toggle(isOn: Binding(
                        get: {
                            UserDefaults.standard.object(forKey: "launchAtLogin") == nil
                                ? true
                                : UserDefaults.standard.bool(forKey: "launchAtLogin")
                        },
                        set: { newValue in
                            UserDefaults.standard.set(newValue, forKey: "launchAtLogin")
                            NotificationCenter.default.post(name: .updateLaunchAtLogin, object: nil)
                        }
                    )) {
                        Text(language == "en" ? "Launch at login" : "开机自动启动")
                    }
                }

                // MARK: - Menu Bar Display Mode
                Section(header: Text(language == "en" ? "Menu Bar Display" : "菜单栏显示")) {
                    HStack {
                        Text(language == "en" ? "Display mode" : "显示模式")
                        Spacer()
                        DisplayModePicker(
                            mode: Binding(
                                get: { menuBarMode },
                                set: { newValue in
                                    menuBarMode = newValue
                                    AppSettings.shared.menuBarMode = newValue
                                    NotificationCenter.default.post(name: .updateMenuBarTitle, object: nil)
                                }
                            ),
                            language: language
                        )
                        // Hug the control's content so it sits at the row's trailing
                        // edge like every other value; a stretched pop-up button made
                        // its menu open over the middle of the form.
                        .fixedSize()
                    }
                }

                // MARK: - Custom ICS Sources
                Section(header: Text(language == "en" ? "Custom Calendars" : "自定义日历")) {
                    HStack {
                        TextField(language == "en" ? "Name" : "名称", text: $newSourceName)
                            .frame(width: 100)
                        TextField("https://...", text: $newSourceURL)
                        Button(language == "en" ? "Add" : "添加") { addCustomSource() }
                            .disabled(newSourceURL.isEmpty || !newSourceURL.hasPrefix("https://"))
                    }

                    ForEach(manager.snapshot.sources.filter { !$0.isBuiltIn }) { source in
                        HStack {
                            Text(source.name)
                            Spacer()
                            Button(role: .destructive) {
                                manager.removeCustomSource(source.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // MARK: - Pro Features (placeholder)
                Section(header: Text(language == "en" ? "Advanced Features" : "高级功能")) {
                    Button(action: { showProAlert = true }) {
                        HStack {
                            Image(systemName: "star.fill")
                                .foregroundColor(.yellow)
                            Text(language == "en" ? "Unlock Pro" : "解锁专业版")
                            Spacer()
                            Text(language == "en" ? "Coming soon" : "即将推出")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
    }

    private func addCustomSource() {
        guard let url = URL(string: newSourceURL), url.scheme == "https" else { return }
        manager.addCustomSource(name: newSourceName, url: url)
        newSourceName = ""
        newSourceURL = ""
    }

    /// Countries present in the current source list, in display order.
    private var holidayCountries: [(id: String, category: CalendarCategory)] {
        var seen = Set<String>()
        var result: [(id: String, category: CalendarCategory)] = []
        for source in manager.snapshot.sources {
            guard let countryID = source.countryID, !seen.contains(countryID) else { continue }
            seen.insert(countryID)
            result.append((countryID, source.category))
        }
        return result
    }

    private func countryTitle(_ countryID: String) -> String {
        switch countryID {
        case "au":
            return language == "en" ? "Australian Public Holidays" : "澳大利亚公共假期"
        case "cn":
            return language == "en" ? "Chinese Public Holidays" : "中国法定节假日"
        default:
            return countryID
        }
    }

    private func countryBinding(_ countryID: String) -> Binding<Bool> {
        Binding(
            get: {
                let sources = manager.snapshot.sources.filter { $0.countryID == countryID }
                return !sources.isEmpty && sources.allSatisfy { $0.isEnabled }
            },
            set: { newValue in
                for source in manager.snapshot.sources where source.countryID == countryID {
                    manager.setEnabled(newValue, for: source.id)
                }
            }
        )
    }

    private var regionBinding: Binding<AustraliaRegion> {
        Binding(
            get: { AppSettings.shared.australiaRegion },
            set: { manager.setAustraliaRegion($0) }
        )
    }

    private var schoolHolidayEnabled: Bool {
        manager.snapshot.sources.first(where: { $0.category == .schoolHoliday })?.isEnabled ?? false
    }

    private func schoolHolidayBinding(_ source: CalendarSource) -> Binding<Bool> {
        Binding(
            get: { manager.snapshot.sources.first(where: { $0.id == source.id })?.isEnabled ?? false },
            set: { manager.setEnabled($0, for: source.id) }
        )
    }

    /// Source name in the current language (custom feeds keep their own name).
    private func sourceLabel(for source: CalendarSource) -> String {
        guard language == "en", source.category != .custom else { return source.name }
        if source.category == .australia {
            let region = AppSettings.shared.australiaRegion
            return "Australian Public Holidays (\(region.rawValue.uppercased()))"
        }
        return localized(source.category.localizationKey, language: language)
    }

    private func binding(for source: CalendarSource) -> Binding<Bool> {
        Binding(
            get: { manager.snapshot.sources.first(where: { $0.id == source.id })?.isEnabled ?? false },
            set: { manager.setEnabled($0, for: source.id) }
        )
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
}

extension Notification.Name {
    static let updateMenuBarTitle = Notification.Name("updateMenuBarTitle")
    static let updateLaunchAtLogin = Notification.Name("updateLaunchAtLogin")
}

/// AppKit pop-up button so the display-mode menu can show real rendered
/// previews (icon images or sample date text) instead of descriptions.
struct DisplayModePicker: NSViewRepresentable {
    @Binding var mode: MenuBarDisplayMode
    var language: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        var parent: DisplayModePicker

        init(_ parent: DisplayModePicker) {
            self.parent = parent
        }

        @objc func changed(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            let modes = MenuBarDisplayMode.allCases
            guard modes.indices.contains(index) else { return }
            parent.mode = modes[index]
        }
    }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        button.removeAllItems()

        let today = Date()
        let day = Calendar.current.component(.day, from: today)
        let monthFormatter = DateFormatter()
        monthFormatter.locale = Locale(identifier: "en_US")
        monthFormatter.dateFormat = "MMM"
        let month = monthFormatter.string(from: today).uppercased()

        for displayMode in MenuBarDisplayMode.allCases {
            let item = NSMenuItem()
            switch displayMode {
            case .dateOnly:
                item.image = makeCalendarPageIcon(day: day, month: month, size: NSSize(width: 16, height: 16))
                item.title = " "
            case .dateNumber:
                item.image = makeDayNumberIcon(day: day, size: NSSize(width: 16, height: 16))
                item.title = " "
            case .dateDayMonth, .dateWeekdayDayMonth:
                item.title = menuBarPreviewText(for: displayMode, language: language)
            }
            button.menu?.addItem(item)
        }

        if let index = MenuBarDisplayMode.allCases.firstIndex(of: mode) {
            button.selectItem(at: index)
        }
    }
}
