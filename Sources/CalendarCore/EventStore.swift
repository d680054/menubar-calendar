//
//  EventStore.swift
//  Cache layer: persists parsed events to disk so the app works offline, and
//  serves queries (month grid, today's terms) without re-parsing.
//

import Foundation

/// One cached feed: its source metadata plus parsed events and refresh state.
public struct CachedFeed: Codable, Equatable, Sendable {
    public var sourceID: UUID
    public var events: [CalendarEvent]
    public var lastRefreshed: Date?
    public var lastError: String?
    /// HTTP validators so the next refresh can use a conditional request.
    public var etag: String?
    public var lastModified: String?

    public init(
        sourceID: UUID,
        events: [CalendarEvent],
        lastRefreshed: Date?,
        lastError: String?,
        etag: String? = nil,
        lastModified: String? = nil
    ) {
        self.sourceID = sourceID
        self.events = events
        self.lastRefreshed = lastRefreshed
        self.lastError = lastError
        self.etag = etag
        self.lastModified = lastModified
    }
}

/// The full on-disk cache document.
public struct CacheDocument: Codable, Sendable {
    public var version: Int
    public var feeds: [CachedFeed]

    public init(version: Int = 1, feeds: [CachedFeed] = []) {
        self.version = version
        self.feeds = feeds
    }
}

/// Errors surfaced by the store.
public enum EventStoreError: Error, LocalizedError {
    case cannotCreateDirectory(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .cannotCreateDirectory(let path): return "无法创建缓存目录：\(path)"
        case .writeFailed(let reason): return "写入缓存失败：\(reason)"
        }
    }
}

/// Thread-safe JSON-backed event store.
///
/// Storage location: `~/Library/Application Support/<bundleID>/calendar-cache.json`.
/// This path is sandbox-friendly (App Store apps may write to their own container)
/// and survives app updates, giving offline viewing between refreshes.
public final class EventStore {

    /// Directory name under Application Support. Kept stable so upgrades reuse data.
    private let directoryName: String

    private let fileManager = FileManager.default
    private let queue = DispatchQueue(label: "com.menubar-calendar.eventstore", qos: .utility)

    /// In-memory mirror of the cache, keyed by source id, for fast UI reads.
    private var memory: [UUID: CachedFeed] = [:]

    public init(directoryName: String = "MenubarCalendar") {
        self.directoryName = directoryName
    }

    // MARK: - Paths

    /// Resolves the cache directory, creating it if needed.
    private func cacheDirectory() throws -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent(directoryName, isDirectory: true)

        if !fileManager.fileExists(atPath: dir.path) {
            do {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            } catch {
                throw EventStoreError.cannotCreateDirectory(dir.path)
            }
        }
        return dir
    }

    private var cacheFileURL: URL? {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(directoryName, isDirectory: true)
            .appendingPathComponent("calendar-cache.json")
    }

    // MARK: - Load / save

    /// Loads the cache from disk into memory. Safe to call repeatedly; returns
    /// an empty store if no cache exists yet (first launch).
    @discardableResult
    public func load() -> [UUID: CachedFeed] {
        queue.sync {
            guard let url = cacheFileURL,
                  let data = try? Data(contentsOf: url),
                  let doc = try? JSONDecoder().decode(CacheDocument.self, from: data) else {
                memory = [:]
                return memory
            }
            var map: [UUID: CachedFeed] = [:]
            for feed in doc.feeds { map[feed.sourceID] = feed }
            memory = map
            return memory
        }
    }

    /// Persists the current in-memory state to disk. Called after each refresh.
    public func save() throws {
        try queue.sync {
            let dir = try cacheDirectory()
            let doc = CacheDocument(version: 1, feeds: Array(memory.values))
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

            let data = try encoder.encode(doc)
            let url = dir.appendingPathComponent("calendar-cache.json")
            do {
                try data.write(to: url, options: [.atomic])
            } catch {
                throw EventStoreError.writeFailed(String(error.localizedDescription))
            }
        }
    }

    // MARK: - Feed updates

    /// Records freshly parsed events for a source and persists them.
    public func updateFeed(
        sourceID: UUID,
        events: [CalendarEvent],
        etag: String? = nil,
        lastModified: String? = nil
    ) throws {
        queue.sync {
            memory[sourceID] = CachedFeed(
                sourceID: sourceID,
                events: events,
                lastRefreshed: Date(),
                lastError: nil,
                etag: etag,
                lastModified: lastModified
            )
        }
        try save()
    }

    /// HTTP validators of the last successful download for a source.
    public func validators(for sourceID: UUID) -> (etag: String?, lastModified: String?)? {
        queue.sync {
            guard let feed = memory[sourceID] else { return nil }
            return (feed.etag, feed.lastModified)
        }
    }

    /// Marks a source as refreshed without replacing its cached events (HTTP 304).
    public func touchFeed(sourceID: UUID) {
        queue.sync {
            guard var feed = memory[sourceID] else { return }
            feed.lastRefreshed = Date()
            feed.lastError = nil
            memory[sourceID] = feed
        }
        try? save()
    }

    /// Records a refresh failure without discarding previously cached events.
    public func recordError(sourceID: UUID, message: String) {
        queue.sync {
            var feed = memory[sourceID] ?? CachedFeed(sourceID: sourceID, events: [], lastRefreshed: nil, lastError: nil)
            feed.lastError = message
            memory[sourceID] = feed
        }
        // Errors are transient; persist best-effort without throwing.
        try? save()
    }

    /// Removes a source's cache (used when the user deletes a custom feed).
    public func removeFeed(sourceID: UUID) {
        _ = queue.sync { memory.removeValue(forKey: sourceID) }
        try? save()
    }

    // MARK: - Queries

    /// All cached events across enabled sources, sorted by start date.
    public func allEvents(enabledSourceIDs: Set<UUID>) -> [CalendarEvent] {
        queue.sync {
            memory.values
                .filter { enabledSourceIDs.contains($0.sourceID) }
                .flatMap { $0.events }
                .sorted { $0.startDate < $1.startDate }
        }
    }

    /// Events for a single source.
    public func events(for sourceID: UUID) -> [CalendarEvent] {
        queue.sync { memory[sourceID]?.events ?? [] }
    }

    /// Last successful refresh date per source (nil if never refreshed).
    public func lastRefreshed(sourceID: UUID) -> Date? {
        queue.sync { memory[sourceID]?.lastRefreshed }
    }

    /// Most recent error message per source, for the settings/debug view.
    public func lastError(sourceID: UUID) -> String? {
        queue.sync { memory[sourceID]?.lastError }
    }

    /// Whether any cached data exists at all (drives the "loading" vs "empty" UI).
    public var hasAnyData: Bool {
        queue.sync { !memory.isEmpty }
    }
}