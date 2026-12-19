import Foundation
import HealthKit
import LoggerCore

/// The Health widget's week, read straight from Apple Health. Health is locked
/// while the phone is, so the last good week is kept and shown until it opens.
enum HealthWeekSource {
    private static let key = "healthWeek"

    static func load(now: Date = Date()) async -> Week? {
        let calendar = Calendar.current
        if let week = await read(now, calendar), !week.isEmpty {
            Shared.save(week, key)
            return week
        }
        let saved: Week? = Shared.load(key)
        return saved.map { WeekBuilder.rolled($0, to: now, calendar: calendar) }
    }

    private static func read(_ now: Date, _ calendar: Calendar) async -> Week? {
        let health = HealthSource.shared
        let first = WeekBuilder.days(endingOn: now, calendar: calendar)[0]
        // A night that ended on the first day began the evening before.
        guard health.available,
              let samples = try? await health.sleepSamples(from: first.addingTimeInterval(-86_400), to: now),
              let workouts = try? await health.workouts(from: first, to: now) else { return nil }
        let sleeps = SleepBuilder.sessions(samples).map {
            SleepSpan(start: $0.start, end: $0.end, asleepMin: Format.minutes($0.asleepMs))
        }
        let steps = await health.daily([.stepCount], .count(), from: first, to: now, calendar)
        // Calories burned in all, as Android shows them: active plus resting.
        let calories = await health.daily(
            [.activeEnergyBurned, .basalEnergyBurned], .kilocalorie(), from: first, to: now, calendar)
        return WeekBuilder.build(today: now, calendar: calendar, sleeps: sleeps, workouts: workouts,
                                 steps: steps, calories: calories)
    }

    // What you tapped on the widget.

    static var metric: Metric {
        get { Shared.defaults.string(forKey: "healthMetric").flatMap(Metric.init(rawValue:)) ?? .sleep }
        set { Shared.defaults.set(newValue.rawValue, forKey: "healthMetric") }
    }

    /// Shows `day` until the end of today; tomorrow the widget starts on its own today again.
    static func select(day: Date) {
        Shared.defaults.set([day.timeIntervalSince1970, Date().timeIntervalSince1970], forKey: "healthDay")
    }

    static func selectedIndex(in week: Week, now: Date) -> Int {
        guard let saved = Shared.defaults.array(forKey: "healthDay") as? [Double], saved.count == 2,
              Calendar.current.isDate(Date(timeIntervalSince1970: saved[1]), inSameDayAs: now) else { return week.todayIndex }
        return week.days.firstIndex(of: Date(timeIntervalSince1970: saved[0])) ?? week.todayIndex
    }
}
