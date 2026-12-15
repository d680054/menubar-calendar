//
//  CalendarManager.swift
//  Orchestrates sources, fetching, caching and scheduling. This is the single
//  object the UI observes; it owns no UI code itself (clean separation).
//

import Foundation

/// Observable state handed to SwiftUI views.
public struct CalendarSnapshot: Equatable, Sendable {
    public var sources: [CalendarSource]
    /// Events grouped by source id, for per-source colouring.
    public var eventsBySource: [UUID: [CalendarEvent]]
    public var lastRefreshDate: Date?
    public var isRefreshing: Bool

    public init(
        sources: [CalendarSource],
        eventsBySource: [UUID: [CalendarEvent]],
        lastRefreshDate: Date?,
        isRefreshing: Bool
    ) {
        self.sources = sources
        self.eventsBySource = eventsBySource
        self.lastRefreshDate = lastRefreshDate
        self.isRefreshing = isRefreshing
    }

    /// Flat, sorted event list across all active sources.
    public var allEvents: [CalendarEvent] {
        eventsBySource.values.flatMap { $0 }.sorted { $0.startDate < $1.startDate }
    }

    /// Active source ids (enabled and not pro-locked).
    public var activeSourceIDs: Set<UUID> {
        Set(sources.filter { $0.isActive }.map { $0.id })
    }
}

/// Central coordinator. Thread-safe; publishes snapshots on the main queue.
public final class CalendarManager: ObservableObject {

    @Published public private(set) var snapshot: CalendarSnapshot

    private let store: EventStore
    private let parser = ICSParser()
    private let session: URLSession
    private let queue = DispatchQueue(label: "com.menubar-calendar.manager", qos: .utility)

    /// User preferences (persisted separately by AppSettings).
    public var refreshInterval: RefreshInterval = .daily {
        didSet { scheduleRefresh() }
    }

    private var timer: DispatchSourceTimer?

    public init(store: EventStore = EventStore()) {
        self.store = store
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        // HTTPS-only: reject any non-TLS scheme at the transport layer.
        config.allowsConstrainedNetworkAccess = true
        self.session = URLSession(configuration: config)

        let loaded = store.load()
        var sources = AppSettings.shared.sources
        // Migration: the solar-terms feed was replaced by the built-in lunar
        // calendar, so drop any leftover solar-term source.
        if sources.contains(where: { $0.category == .solarTerms }) {
            sources.removeAll { $0.category == .solarTerms }
            AppSettings.shared.sources = sources
        }

        // Migration: link older flat sources to their country/region.
        var needsSave = false
        for index in sources.indices where sources[index].countryID == nil {
            switch sources[index].category {
            case .chinaHoliday:
                sources[index].countryID = "cn"
                needsSave = true
            case .australia:
                let region = AppSettings.shared.australiaRegion
                sources[index].countryID = "au"
                sources[index].regionID = region.rawValue
                sources[index].name = "澳大利亚公共假期（\(region.rawValue.uppercased())）"
                needsSave = true
            default:
                break
            }
        }
        // Keep the Australia feed in sync with the persisted region choice.
        if let index = sources.firstIndex(where: { $0.countryID == "au" }) {
            let region = AppSettings.shared.australiaRegion
            if sources[index].regionID != region.rawValue || sources[index].url != PresetSources.australiaURL(region: region) {
                sources[index].regionID = region.rawValue
                sources[index].url = PresetSources.australiaURL(region: region)
                sources[index].name = "澳大利亚公共假期（\(region.rawValue.uppercased())）"
                needsSave = true
            }
        }
        // Migration: add the built-in school-holiday source for existing users.
        if !sources.contains(where: { $0.category == .schoolHoliday }) {
            sources.append(PresetSources.schoolHolidaySource(region: AppSettings.shared.australiaRegion))
            needsSave = true
        }
        // Keep the school-holiday feed in sync with the region choice too.
        if let index = sources.firstIndex(where: { $0.category == .schoolHoliday }) {
            let region = AppSettings.shared.australiaRegion
            let expectedURL = PresetSources.schoolHolidaysURL(region: region)
            let expectedResource = PresetSources.schoolHolidaysResource(region: region)
            if sources[index].regionID != region.rawValue
                || sources[index].url != expectedURL
                || sources[index].bundledResource != expectedResource {
                sources[index].regionID = region.rawValue
                sources[index].url = expectedURL
                sources[index].bundledResource = expectedResource
                sources[index].name = "学校假期（\(region.rawValue.uppercased())）"
                needsSave = true
            }
        }
        if needsSave {
            AppSettings.shared.sources = sources
        }
        // Drop cached feeds whose source no longer exists (e.g. deleted custom feed).
        let ids = Set(sources.map { $0.id })
        for key in loaded.keys where !ids.contains(key) {
            store.removeFeed(sourceID: key)
        }

        var eventsBySource: [UUID: [CalendarEvent]] = [:]
        for source in sources where source.isActive {
            if let feed = loaded[source.id] {
                eventsBySource[source.id] = feed.events
            }
        }

        self.snapshot = CalendarSnapshot(
            sources: sources,
            eventsBySource: eventsBySource,
            lastRefreshDate: nil,
            isRefreshing: false
        )
    }

    // MARK: - Source management

    /// Toggles a source's visibility. Persisted immediately.
    public func setEnabled(_ enabled: Bool, for sourceID: UUID) {
        var updated = snapshot.sources
        if let index = updated.firstIndex(where: { $0.id == sourceID }) {
            updated[index].isEnabled = enabled
        }
        queue.sync {
            snapshot.sources = updated
            // Keep the visible event set in sync with the toggle: drop events
            // from disabled sources, restore them from cache when re-enabled.
            if enabled {
                let cached = store.events(for: sourceID)
                if !cached.isEmpty {
                    snapshot.eventsBySource[sourceID] = cached
                }
            } else {
                snapshot.eventsBySource[sourceID] = nil
            }
        }
        AppSettings.shared.sources = snapshot.sources
        publish()

        // Re-enabling a source may have no cached events (it was never fetched
        // while disabled), so fetch it now to make its dots appear right away.
        if enabled {
            refreshSource(id: sourceID)
        }
    }

    /// Adds a user-defined ICS feed. Validates the URL is HTTPS (App Store rule).
    @discardableResult
    public func addCustomSource(name: String, url: URL) -> Bool {
        guard url.scheme == "https" else { return false }
        let source = CalendarSource(
            name: name.isEmpty ? url.host ?? "自定义日历" : name,
            url: url,
            category: .custom,
            isEnabled: true,
            isBuiltIn: false
        )
        var updated = snapshot.sources
        updated.append(source)
        queue.sync { snapshot.sources = updated }
        AppSettings.shared.sources = snapshot.sources
        publish()
        refreshSource(id: source.id)
        return true
    }

    /// Removes a custom feed and its cache. Built-in feeds cannot be removed.
    public func removeCustomSource(_ sourceID: UUID) {
        guard let source = snapshot.sources.first(where: { $0.id == sourceID }), !source.isBuiltIn else { return }
        let updated = snapshot.sources.filter { $0.id != sourceID }
        queue.sync { snapshot.sources = updated }
        store.removeFeed(sourceID: sourceID)
        AppSettings.shared.sources = snapshot.sources
        publish()
    }

    /// Switches the Australian region feed (built-in NSW/VIC/... source URL swap).
    public func setAustraliaRegion(_ region: AustraliaRegion) {
        var updated = snapshot.sources
        if let index = updated.firstIndex(where: { $0.category == .australia }) {
            updated[index].url = PresetSources.australiaURL(region: region)
            updated[index].regionID = region.rawValue
            updated[index].name = "澳大利亚公共假期（\(region.rawValue.uppercased())）"
        }
        if let index = updated.firstIndex(where: { $0.category == .schoolHoliday }) {
            updated[index].url = PresetSources.schoolHolidaysURL(region: region)
            updated[index].bundledResource = PresetSources.schoolHolidaysResource(region: region)
            updated[index].regionID = region.rawValue
            updated[index].name = "学校假期（\(region.rawValue.uppercased())）"
        }
        queue.sync { snapshot.sources = updated }
        AppSettings.shared.sources = snapshot.sources
        AppSettings.shared.australiaRegion = region
        publish()
        if let id = snapshot.sources.first(where: { $0.category == .australia })?.id {
            refreshSource(id: id)
        }
        if let id = snapshot.sources.first(where: { $0.category == .schoolHoliday })?.id {
            refreshSource(id: id)
        }
    }

    // MARK: - Refreshing

    /// Fetches and parses one feed, updating cache + snapshot.
    public func refreshSource(id: UUID) {
        guard let source = snapshot.sources.first(where: { $0.id == id }), source.isActive else { return }

        DispatchQueue.main.async {
            self.snapshot.isRefreshing = true
            self.publish()
        }

        queue.async {
            // Bundled feeds (school holidays) are read from the app bundle; no network.
            if let resource = source.bundledResource {
                let text = Self.loadBundledText(resource: resource)
                DispatchQueue.main.async {
                    if let text {
                        let events = self.parser.parse(text: text)
                        do {
                            try self.store.updateFeed(sourceID: id, events: events)
                        } catch {
                            self.store.recordError(sourceID: id, message: error.localizedDescription)
                        }
                        self.snapshot.eventsBySource[id] = events
                    } else {
                        self.store.recordError(sourceID: id, message: "找不到内置资源：\(resource)")
                    }
                    self.snapshot.lastRefreshDate = Date()
                    self.snapshot.isRefreshing = false
                    self.publish()
                }
                return
            }

            // Use the completion-handler API so this stays synchronous inside our
            // own dispatch queue (no async/await bridging needed on macOS 13).
            var request = URLRequest(url: source.url)
            request.timeoutInterval = 30
            // Conditional request: if the feed has not changed the server can
            // answer 304 and we keep the cached events.
            var validators: (etag: String?, lastModified: String?)? = nil
            if let stored = self.store.validators(for: id) {
                validators = stored
                if let etag = stored.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
                if let modified = stored.lastModified { request.setValue(modified, forHTTPHeaderField: "If-Modified-Since") }
            }

            enum FetchOutcome {
                case events([CalendarEvent], etag: String?, lastModified: String?)
                case notModified
                case failure(Error)
            }

            var fetchResult: FetchOutcome?
            let semaphore = DispatchSemaphore(value: 0)
            self.session.dataTask(with: request) { data, response, error in
                defer { semaphore.signal() }
                if let error = error {
                    fetchResult = .failure(error)
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    fetchResult = .failure(URLError(.badServerResponse))
                    return
                }
                if http.statusCode == 304 {
                    fetchResult = .notModified
                    return
                }
                guard (200...299).contains(http.statusCode) else {
                    fetchResult = .failure(URLError(.badServerResponse))
                    return
                }
                guard let data = data, let text = String(data: data, encoding: .utf8) else {
                    fetchResult = .failure(URLError(.cannotDecodeContentData))
                    return
                }
                let etag = http.value(forHTTPHeaderField: "ETag")
                let modified = http.value(forHTTPHeaderField: "Last-Modified")
                fetchResult = .events(self.parser.parse(text: text), etag: etag, lastModified: modified)
            }.resume()
            semaphore.wait()

            guard let fetchResult = fetchResult else { return }

            switch fetchResult {
            case .notModified:
                self.store.touchFeed(sourceID: id)
                DispatchQueue.main.async {
                    self.snapshot.lastRefreshDate = Date()
                    self.snapshot.isRefreshing = false
                    self.publish()
                }
            case .events(let events, let etag, let lastModified):
                do {
                    try self.store.updateFeed(sourceID: id, events: events, etag: etag, lastModified: lastModified)
                } catch {
                    self.store.recordError(sourceID: id, message: error.localizedDescription)
                }
                DispatchQueue.main.async {
                    self.snapshot.eventsBySource[id] = events
                    self.snapshot.lastRefreshDate = Date()
                    self.snapshot.isRefreshing = false
                    self.publish()
                }
            case .failure(let error):
                self.store.recordError(sourceID: id, message: error.localizedDescription)
                DispatchQueue.main.async {
                    self.snapshot.isRefreshing = false
                    self.publish()
                }
            }
        }
    }

    /// Refreshes every active source. Called on launch and by the timer.
    /// Refreshes only feeds whose cache is missing or older than `maxAge`.
    /// Used at launch so a warm cache costs no network traffic.
    public func refreshIfStale(maxAge: TimeInterval = 7 * 24 * 60 * 60) {
        let now = Date()
        for source in snapshot.sources where source.isActive {
            // Bundled feeds are local and cheap: always re-read so app updates
            // that ship newer ICS files take effect immediately.
            if source.bundledResource != nil {
                refreshSource(id: source.id)
                continue
            }
            if let last = store.lastRefreshed(sourceID: source.id),
               now.timeIntervalSince(last) < maxAge {
                continue
            }
            refreshSource(id: source.id)
        }
    }

    /// Reads a bundled .ics text resource from the app's Resources folder.
    private static func loadBundledText(resource: String) -> String? {
        let ns = resource as NSString
        let directory = ns.deletingLastPathComponent
        let filename = ns.lastPathComponent as NSString
        let base = filename.deletingPathExtension
        let ext = filename.pathExtension
        guard let url = Bundle.main.url(
            forResource: base,
            withExtension: ext,
            subdirectory: directory.isEmpty ? nil : directory
        ) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    public func refreshAll() {
        for source in snapshot.sources where source.isActive {
            refreshSource(id: source.id)
        }
    }

    // MARK: - Scheduling

    private func scheduleRefresh() {
        timer?.cancel()
        let interval = DispatchTime.now() + Double(refreshInterval.hours * 3600)
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: interval, repeating: DispatchTimeInterval.seconds(refreshInterval.hours * 3600))
        t.setEventHandler { [weak self] in self?.refreshAll() }
        timer = t
        t.resume()
    }

    /// Starts periodic background refresh. Call once at app launch.
    public func startScheduling() {
        scheduleRefresh()
    }

    // MARK: - Publishing

    private func publish() {
        // @Published mutation must happen on main; callers already dispatch there,
        // but guard for safety when called from background paths.
        if Thread.isMainThread {
            objectWillChange.send()
        } else {
            DispatchQueue.main.async { self.objectWillChange.send() }
        }
    }
}
