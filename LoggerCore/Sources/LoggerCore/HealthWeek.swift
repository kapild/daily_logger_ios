import Foundation

/// A sleep session as the Health widget needs it. Times are epoch millis.
public struct SleepSpan: Equatable, Sendable {
    public var start: Int64
    public var end: Int64
    public var asleepMin: Int64

    public init(start: Int64, end: Int64, asleepMin: Int64) {
        self.start = start
        self.end = end
        self.asleepMin = asleepMin
    }
}

/// One night, filed under the date you woke up.
public struct Night: Codable, Equatable, Sendable {
    public var asleepMin: Int64
    public var bedMs: Int64
    public var wakeMs: Int64
    var inBedMin: Int64 { (wakeMs - bedMs) / 60_000 }
}

/// Seven days ending today, oldest first: what the widget shows. A nil entry
/// means no data for that day; a nil list means nothing could be read at all
/// (usually a missing permission).
public struct Week: Codable, Equatable, Sendable {
    /// The start of each day.
    public var days: [Date]
    public var sleep: [Night?]
    public var workoutMin: [Int64]
    public var workoutNames: [String]
    public var steps: [Int64?]?
    public var calories: [Int64?]?

    public var todayIndex: Int { days.count - 1 }

    /// Nothing at all, which on a real phone means Health couldn't be read.
    public var isEmpty: Bool {
        steps == nil && calories == nil && sleep.allSatisfy { $0 == nil } && workoutMin.allSatisfy { $0 == 0 }
    }
}

public enum Metric: String, CaseIterable, Sendable {
    case sleep, workouts, steps, calories
    public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// Turns Apple Health records into a `Week`.
public enum WeekBuilder {
    public static func days(endingOn today: Date, calendar: Calendar) -> [Date] {
        let start = calendar.startOfDay(for: today)
        return (0..<7).reversed().map { calendar.date(byAdding: .day, value: -$0, to: start)! }
    }

    /// `steps` and `calories` are keyed by the start of the day.
    public static func build(
        today: Date, calendar: Calendar, sleeps: [SleepSpan], workouts: [WorkoutInfo],
        steps: [Date: Int64]?, calories: [Date: Int64]?
    ) -> Week {
        let days = Self.days(endingOn: today, calendar: calendar)
        let day = { (ms: Int64) in calendar.startOfDay(for: Format.date(ms)) }
        // The longest sleep that ended on a day is that day's night, so a nap never replaces it.
        let nights = Dictionary(grouping: sleeps) { day($0.end) }.compactMapValues { spans in
            spans.max { $0.asleepMin < $1.asleepMin }.map { Night(asleepMin: $0.asleepMin, bedMs: $0.start, wakeMs: $0.end) }
        }
        let byDay = Dictionary(grouping: workouts) { day($0.start) }
        return Week(
            days: days,
            sleep: days.map { nights[$0] },
            workoutMin: days.map { d in (byDay[d] ?? []).reduce(0) { $0 + ($1.end - $1.start) / 60_000 } },
            workoutNames: days.map { d in
                var seen = Set<String>()
                return (byDay[d] ?? []).sorted { $0.start < $1.start }.map(\.name)
                    .filter { seen.insert($0).inserted }.joined(separator: ", ")
            },
            steps: steps.map { m in days.map { m[$0] } },
            calories: calories.map { m in days.map { m[$0] } })
    }

    /// A saved week moved along so it ends on `today`. Health can't be read
    /// while the phone is locked, so the widget may be drawing yesterday's copy.
    public static func rolled(_ w: Week, to today: Date, calendar: Calendar) -> Week {
        let days = Self.days(endingOn: today, calendar: calendar)
        guard days != w.days else { return w }
        let index = Dictionary(w.days.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        func pick<T>(_ values: [T], or empty: T) -> [T] {
            days.map { d in index[d].map { values[$0] } ?? empty }
        }
        return Week(
            days: days,
            sleep: pick(w.sleep, or: nil),
            workoutMin: pick(w.workoutMin, or: 0),
            workoutNames: pick(w.workoutNames, or: ""),
            steps: w.steps.map { pick($0, or: nil) },
            calories: w.calories.map { pick($0, or: nil) })
    }
}

/// Every piece of text the Health widget shows.
public enum WeekText {
    public static func hm(_ min: Int64) -> String {
        min < 60 ? "\(min)m" : "\(min / 60)h \(min % 60)m"
    }

    private static func count(_ n: Int64) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    public static func dayLetter(_ d: Date, _ tz: TimeZone) -> String { Format.formatter("EEEEE", tz).string(from: d) }

    public static func dayName(_ w: Week, _ i: Int, _ tz: TimeZone) -> String {
        let name = Format.formatter("EEE", tz).string(from: w.days[i])
        return i == w.todayIndex ? "\(name) · today" : name
    }

    /// The big number for one day.
    public static func value(_ metric: Metric, _ w: Week, _ i: Int) -> String {
        switch metric {
        case .sleep: return w.sleep[i].map { hm($0.asleepMin) } ?? "—"
        case .workouts: return w.workoutMin[i] > 0 ? "\(w.workoutMin[i]) min" : "Rest"
        case .steps: return w.steps?[i].map { count($0) } ?? "—"
        case .calories: return w.calories?[i].map { "\(count($0)) cal" } ?? "—"
        }
    }

    /// The line under the big number.
    public static func detail(_ metric: Metric, _ w: Week, _ i: Int, _ tz: TimeZone) -> String {
        let day = dayName(w, i, tz)
        switch metric {
        case .sleep:
            guard let n = w.sleep[i] else { return "\(day) · no sleep logged" }
            let efficiency = n.inBedMin > 0 ? " · \(n.asleepMin * 100 / n.inBedMin)% efficient" : ""
            return "\(day) · \(Format.clock(n.bedMs, tz)) – \(Format.clock(n.wakeMs, tz))\(efficiency)"
        case .workouts:
            return w.workoutNames[i].isEmpty ? day : "\(day) · \(w.workoutNames[i])"
        case .steps, .calories:
            if (metric == .steps ? w.steps : w.calories) == nil { return "Allow \(metric.rawValue) in Daily Logger" }
            return i == w.todayIndex ? "\(day) · so far" : day
        }
    }

    /// The week in one line.
    public static func summary(_ metric: Metric, _ w: Week) -> String {
        switch metric {
        case .sleep:
            let nights = w.sleep.compactMap { $0?.asleepMin }
            return nights.isEmpty ? "No sleep logged this week" : "Avg \(hm(nights.reduce(0, +) / Int64(nights.count)))"
        case .workouts:
            return "\(w.workoutMin.filter { $0 > 0 }.count) of 7 days"
        case .steps:
            guard let s = w.steps else { return "No access" }
            return "\(count(s.reduce(0) { $0 + ($1 ?? 0) })) this week"
        case .calories:
            guard let c = w.calories else { return "No access" }
            // Today is still going, so leave it out of the average when there are other days.
            let past = c.dropLast().compactMap { $0 }
            let full = past.isEmpty ? c.compactMap { $0 } : past
            return full.isEmpty ? "No data" : "Avg \(count(full.reduce(0, +) / Int64(full.count))) a day"
        }
    }

    /// Bar height, in any unit; only the ratios matter.
    public static func barValue(_ metric: Metric, _ w: Week, _ i: Int) -> Double {
        switch metric {
        case .sleep: return Double(w.sleep[i]?.asleepMin ?? 0)
        case .workouts: return Double(w.workoutMin[i])
        case .steps: return Double(w.steps?[i] ?? 0)
        case .calories: return Double(w.calories?[i] ?? 0)
        }
    }
}
