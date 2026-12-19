import Foundation

/// A calendar event as the Next Up widget needs it.
public struct FeedEvent: Codable, Equatable, Sendable {
    public var title: String
    public var begin: Int64
    public var end: Int64
    public var allDay: Bool
    /// Its calendar's colour, as 0xRRGGBB.
    public var color: UInt32?

    public init(title: String, begin: Int64, end: Int64, allDay: Bool = false, color: UInt32? = nil) {
        self.title = title
        self.begin = begin
        self.end = end
        self.allDay = allDay
        self.color = color
    }
}

/// One tile on the Next Up widget.
public struct BoardTile: Equatable, Sendable {
    public enum State: Sendable { case done, now, next }
    public var event: FeedEvent
    public var state: State
    /// "22 min ago", "in 8 min", "ends in 12 min".
    public var relative: String
    /// "5:55 – 6:25 PM", "Fri 10:00 AM – 5:00 PM".
    public var times: String
    /// How full the bar is, 0 to 100.
    public var bar: Int
}

/// The two events that just ended and the next few (an event in progress counts as next).
public struct Board: Equatable, Sendable {
    public var done: [BoardTile]
    public var next: [BoardTile]
}

/// Builds the Next Up widget from calendar events. Bars use a two-hour scale:
/// an upcoming event's bar fills as it gets closer, a finished event's bar
/// shrinks as it recedes, and an event in progress shows the share still to go.
public enum NextUpBoard {
    static let scaleMin: Int64 = 120
    private static let min: Int64 = 60_000

    public static func build(_ events: [FeedEvent], now: Int64, calendar: Calendar, nextCount: Int = 2) -> Board {
        let clock = Clock(calendar)
        var seen = Set<String>()
        let timed = events.filter { e in
            !e.allDay && e.end > e.begin && seen.insert("\(e.begin)|\(e.end)|\(e.title)").inserted
        }
        let done = timed.filter { $0.end <= now }
            .sorted { $0.end < $1.end }
            .suffix(2) // older first
            .map { e -> BoardTile in
                let ago = (now - e.end) / min
                return BoardTile(event: e, state: .done, relative: agoText(ago), times: clock.times(e, now: now),
                                 bar: bar(scaleMin - ago, of: scaleMin))
            }
        let next = timed.filter { $0.end > now }
            .sorted { ($0.begin, $0.end) < ($1.begin, $1.end) }
            .prefix(nextCount)
            .map { e -> BoardTile in
                if e.begin <= now {
                    let left = ceilMinutes(e.end - now)
                    return BoardTile(event: e, state: .now, relative: "ends in \(span(left))", times: clock.times(e, now: now),
                                     bar: bar(left, of: Swift.max(1, (e.end - e.begin) / min)))
                }
                let until = ceilMinutes(e.begin - now)
                return BoardTile(event: e, state: .next,
                                 relative: until < 24 * 60 ? "in \(span(until))" : clock.day(e.begin),
                                 times: clock.times(e, now: now), bar: bar(scaleMin - until, of: scaleMin))
            }
        return Board(done: done, next: Array(next))
    }

    /// `now` and then the start of each following minute, `count` in all.
    public static func ticks(from now: Int64, count: Int) -> [Int64] {
        let first = now - now % min
        return [now] + (1..<Swift.max(count, 1)).map { first + Int64($0) * min }
    }

    /// Percent, with a sliver always showing so an empty-looking bar still reads as a bar.
    private static func bar(_ part: Int64, of whole: Int64) -> Int {
        Int(Swift.min(Swift.max(part * 100 / whole, 3), 100))
    }

    private static func ceilMinutes(_ ms: Int64) -> Int64 { (ms + min - 1) / min }

    /// "8 min", "1h 17m", "5h".
    static func span(_ m: Int64) -> String {
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }

    private static func agoText(_ m: Int64) -> String {
        if m < 1 { return "just ended" }
        if m < 5 * 60 { return "\(span(m)) ago" }
        return m < 24 * 60 ? "\(m / 60)h ago" : "yesterday"
    }

    /// Formatters made once per board; the widget draws two hours of boards at a time.
    private struct Clock {
        let calendar: Calendar
        let hour: DateFormatter
        let hourAM: DateFormatter
        let weekday: DateFormatter

        init(_ calendar: Calendar) {
            self.calendar = calendar
            hour = Format.formatter("h:mm", calendar.timeZone)
            hourAM = Format.formatter("h:mm a", calendar.timeZone)
            weekday = Format.formatter("EEE", calendar.timeZone)
        }

        func day(_ ms: Int64) -> String { weekday.string(from: Format.date(ms)) }

        /// "5:55 – 6:25 PM", with the weekday when it isn't today.
        func times(_ e: FeedEvent, now: Int64) -> String {
            let start = Format.date(e.begin), end = Format.date(e.end)
            let prefix = calendar.isDate(start, inSameDayAs: Format.date(now)) ? "" : weekday.string(from: start) + " "
            let sameHalf = calendar.isDate(start, inSameDayAs: end) &&
                (calendar.component(.hour, from: start) < 12) == (calendar.component(.hour, from: end) < 12)
            return prefix + (sameHalf ? hour : hourAM).string(from: start) + " – " + hourAM.string(from: end)
        }
    }
}
