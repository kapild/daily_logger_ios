import Foundation
import LoggerCore

/// Quick log entries, one small file each, so the widget and the app can both
/// write at the same moment without overwriting each other.
enum QuickLogStore {
    private static let entriesDir = Shared.folder("quicklog")
    /// Empty files named after entries you deleted, so their events are removed too.
    private static let removedDir = Shared.folder("quicklog-removed")

    static func tiles() -> [Tile] { Shared.load("quickLogTiles") ?? QuickLog.defaultTiles }
    static func save(tiles: [Tile]) { Shared.save(tiles, "quickLogTiles") }

    static func cutoff(_ now: Date) -> Date { now.addingTimeInterval(-Double(QuickLog.keepDays) * 86_400) }

    /// Everything from the last 30 days, newest first.
    static func entries(now: Date = Date()) -> [LogEntry] {
        let from = cutoff(now).ms
        return files(entriesDir)
            .compactMap { url in (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(LogEntry.self, from: $0) } }
            .filter { $0.startMs >= from }
            .sorted { $0.startMs > $1.startMs }
    }

    static func put(_ e: LogEntry) {
        try? JSONEncoder().encode(e).write(to: entriesDir.appendingPathComponent(e.id), options: .atomic)
    }

    static func remove(_ id: String) {
        try? Data().write(to: removedDir.appendingPathComponent(id))
        try? FileManager.default.removeItem(at: entriesDir.appendingPathComponent(id))
    }

    static func removedIDs() -> Set<String> { Set(files(removedDir).map(\.lastPathComponent)) }

    /// Drops files last touched more than 30 days ago. Their calendar events stay.
    static func prune(now: Date = Date()) {
        for url in files(entriesDir) + files(removedDir) {
            let changed = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let changed, changed < cutoff(now) { try? FileManager.default.removeItem(at: url) }
        }
    }

    private static func files(_ dir: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
    }
}

/// Logs, edits and removes entries, one at a time. Each change is saved first
/// and then written to the calendar; if the calendar can't be written right
/// now, the app's next sync catches up.
actor QuickLogger {
    static let shared = QuickLogger()
    private static let day: TimeInterval = 86_400

    /// A widget tap. Ignored if the tile was logged in the last two minutes, so a double tap logs once.
    func tap(tileID: String) async {
        let now = Date()
        guard let tile = QuickLogStore.tiles().first(where: { $0.id == tileID }),
              QuickLog.coolingDown(QuickLogStore.entries(now: now), tileID: tileID, now: now.ms) == nil else { return }
        await save(QuickLog.entry(tile, now: now.ms))
    }

    /// Saves a new entry, or an edited one given what it was before.
    func save(_ entry: LogEntry, was old: LogEntry? = nil) async {
        var entry = entry
        entry.savedMs = max(Date().ms, (old?.version ?? 0) + 1) // so Health replaces its older copy
        QuickLogStore.put(entry)
        let starts = [entry.startMs, old?.startMs ?? entry.startMs]
        await write([entry], from: Date(ms: starts.min()!), to: Date(ms: starts.max()!))
    }

    func delete(_ id: String) async {
        let entry = QuickLogStore.entries().first { $0.id == id }
        QuickLogStore.remove(id)
        if let entry { await write([], from: Date(ms: entry.startMs), to: Date(ms: entry.startMs)) }
    }

    /// Makes the last 30 days of the calendar and Apple Health match the saved entries.
    @discardableResult
    func sync() async -> String {
        QuickLogStore.prune()
        let now = Date()
        return await write(QuickLogStore.entries(now: now), from: QuickLogStore.cutoff(now), to: now)
    }

    /// Writes to the calendar, then to Apple Health. Only entries you deleted
    /// are ever removed, so reinstalling the app (which empties the store)
    /// leaves your history alone.
    @discardableResult
    private func write(_ entries: [LogEntry], from: Date, to: Date) async -> String {
        let removed = Set(QuickLogStore.removedIDs().map(QuickLog.tag))
        let start = from.addingTimeInterval(-Self.day), end = to.addingTimeInterval(2 * Self.day)
        let calendar = writeCalendar(entries, removed: removed, from: start, to: end)
        let health = await HealthWriter.apply(entries, removed: removed, from: start, to: end)
        return [calendar, health].compactMap { $0 }.joined(separator: " ")
    }

    private func writeCalendar(_ entries: [LogEntry], removed: Set<String>, from: Date, to: Date) -> String {
        let store = CalendarStore.shared
        guard store.authorized else { return "Quick log: calendar access needed." }
        guard let calendar = store.calendar(id: Shared.quickLogCalendarID ?? Shared.calendarID) else {
            return "Quick log: choose a calendar in Setup."
        }
        do {
            let summary = try store.apply(
                QuickLog.events(entries, tz: .current), to: calendar, from: from, to: to,
                isStale: { removed.contains($0) }, staleFrom: from)
            return "Quick log: \(summary)."
        } catch {
            return "Quick log: \(error.localizedDescription)"
        }
    }
}
