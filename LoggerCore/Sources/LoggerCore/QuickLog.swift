import Foundation

/// A button on the Quick log widget and tab.
public struct Tile: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var label: String
    public var emoji: String
    public var on: Bool
    public var custom: Bool

    public init(_ id: String, _ label: String, _ emoji: String, on: Bool = true, custom: Bool = false) {
        self.id = id
        self.label = label
        self.emoji = emoji
        self.on = on
        self.custom = custom
    }
}

/// One thing you logged: "Coffee at 3:39 AM for 15 min, oat latte".
public struct LogEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var tileID: String
    public var label: String
    public var emoji: String
    public var startMs: Int64
    public var minutes: Int
    public var note: String
    /// When it was logged, which can be later than when it happened.
    public var tappedMs: Int64
    /// When it was last saved or edited. Missing in entries from before Health sync.
    public var savedMs: Int64?

    /// Goes up with each edit.
    public var version: Int64 { savedMs ?? tappedMs }

    public var endMs: Int64 { startMs + Int64(minutes) * 60_000 }

    public init(id: String, tileID: String, label: String, emoji: String, startMs: Int64,
                minutes: Int = QuickLog.defaultMinutes, note: String = "", tappedMs: Int64, savedMs: Int64? = nil) {
        self.id = id
        self.tileID = tileID
        self.label = label
        self.emoji = emoji
        self.startMs = startMs
        self.minutes = minutes
        self.note = note
        self.tappedMs = tappedMs
        self.savedMs = savedMs
    }
}

/// Quick log: one tap writes a short event, "Coffee | At: 3:54 am", to your
/// calendar.
public enum QuickLog {
    /// The Android app removes any "ql:" event it didn't write itself, so the
    /// iPhone's entries use their own root.
    public static let tagRoot = "iql:"
    public static let defaultMinutes = 15
    /// After a widget tap, that tile ignores further taps for this long, so a double tap logs once.
    public static let cooldownMs: Int64 = 2 * 60_000
    /// How long the "Coffee logged" line with Edit and Undo stays on the widget.
    public static let confirmMs: Int64 = 15_000
    public static let keepDays = 30
    /// How many tiles the widget has room for.
    public static let maxTiles = 9

    public static let defaultTiles = [
        Tile("coffee", "Coffee", "☕"),
        Tile("meal", "Meal", "🍽️"),
        Tile("snack", "Snack", "🍪"),
        Tile("water", "Water", "💧"),
        Tile("alcohol", "Alcohol", "🍷"),
        Tile("meds", "Meds", "💊"),
        Tile("intimate", "Intimate", "❤️"),
        Tile("nap", "Nap", "😴"),
        Tile("mood", "Mood", "🙂"),
    ]

    public static func tag(_ entryID: String) -> String { tagRoot + entryID }

    /// Calendar events for `entries`, with the note in the description.
    public static func events(_ entries: [LogEntry], tz: TimeZone) -> [DesiredEvent] {
        entries.map { e in
            let tag = Self.tag(e.id)
            let note = e.note.trimmingCharacters(in: .whitespacesAndNewlines)
            return DesiredEvent(
                tag: tag, startMs: e.startMs, endMs: e.endMs,
                title: Format.markerTitle(e.label, at: e.startMs, tz),
                notes: (note.isEmpty ? "" : note + "\n") + "Logged with Quick log\n\n\(tagPrefix)\(tag)]")
        }
    }

    /// How many of each tile happened on the day of `now`.
    public static func counts(_ entries: [LogEntry], on now: Int64, calendar: Calendar) -> [String: Int] {
        let today = date(now)
        return entries.reduce(into: [:]) { out, e in
            if calendar.isDate(date(e.startMs), inSameDayAs: today) { out[e.tileID, default: 0] += 1 }
        }
    }

    /// The entry that keeps a tile locked at `now`, if it was tapped in the last two minutes.
    public static func coolingDown(_ entries: [LogEntry], tileID: String, now: Int64) -> LogEntry? {
        entries.filter { $0.tileID == tileID && (0..<cooldownMs).contains(now - $0.tappedMs) }
            .max { $0.tappedMs < $1.tappedMs }
    }

    /// The entry to confirm on the widget at `now`: the newest one, for 15 seconds.
    public static func toConfirm(_ entries: [LogEntry], now: Int64) -> LogEntry? {
        guard let last = entries.max(by: { $0.tappedMs < $1.tappedMs }),
              (0..<confirmMs).contains(now - last.tappedMs) else { return nil }
        return last
    }

    /// When the widget next looks different with no new taps: the "logged" line
    /// goes, a tile unlocks, or today's counts reset at midnight.
    public static func redraws(_ entries: [LogEntry], after now: Int64, calendar: Calendar) -> [Int64] {
        var times = Set<Int64>()
        for e in entries {
            times.insert(e.tappedMs + confirmMs)
            times.insert(e.tappedMs + cooldownMs)
        }
        if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date(now))) {
            times.insert(Int64(midnight.timeIntervalSince1970 * 1000))
        }
        return times.filter { $0 > now }.sorted()
    }

    /// A new entry for `tile`, logged at `now`.
    public static func entry(_ tile: Tile, now: Int64, startMs: Int64? = nil, minutes: Int = defaultMinutes, note: String = "") -> LogEntry {
        LogEntry(id: newID(now), tileID: tile.id, label: tile.label, emoji: tile.emoji,
                 startMs: startMs ?? now, minutes: minutes, note: note, tappedMs: now)
    }

    /// The tap time in base 36 plus four random characters.
    static func newID(_ now: Int64) -> String {
        let random = String(Int.random(in: 0..<1_679_616), radix: 36)
        return String(now, radix: 36) + String(repeating: "0", count: 4 - random.count) + random
    }

    private static func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(ms) / 1000) }
}
