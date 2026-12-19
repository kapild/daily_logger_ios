import Foundation
import XCTest
@testable import LoggerCore

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = la
    return c
}()

private func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(ms) / 1000) }

final class QuickLogTests: XCTestCase {
    private func entry(_ id: String, _ tile: String, start: Int64, tapped: Int64? = nil, note: String = "") -> LogEntry {
        LogEntry(id: id, tileID: tile, label: tile.capitalized, emoji: "", startMs: start, note: note, tappedMs: tapped ?? start)
    }

    func testAnEntryBecomesAFifteenMinuteEvent() {
        let e = QuickLog.events([entry("abc", "coffee", start: at(3, 39), note: " Oat latte\n")], tz: la)[0]
        XCTAssertEqual(e.tag, "iql:abc")
        XCTAssertEqual(e.endMs, at(3, 54))
        XCTAssertEqual(e.title, "Coffee | At: 3:39 am")
        XCTAssertEqual(e.notes, "Oat latte\nLogged with Quick log\n\n[hc:iql:abc]")
        XCTAssertEqual(Format.tag(in: e.notes), "iql:abc")
    }

    /// The Android app deletes events tagged "ql:" that it didn't write.
    func testTagsStayClearOfTheAndroidApps() {
        XCTAssertFalse(QuickLog.tag("abc").hasPrefix("ql:"))
    }

    func testCountsOnlyToday() {
        let entries = [
            entry("a", "coffee", start: at(8)), entry("b", "coffee", start: at(14)),
            entry("c", "coffee", start: at(14, day: 12)), entry("d", "water", start: at(9)),
        ]
        XCTAssertEqual(QuickLog.counts(entries, on: at(20), calendar: cal), ["coffee": 2, "water": 1])
    }

    func testATileStaysLockedForTwoMinutes() {
        let t0 = at(8)
        let entries = [entry("a", "coffee", start: t0)]
        XCTAssertEqual(QuickLog.coolingDown(entries, tileID: "coffee", now: t0 + 119_000)?.id, "a")
        XCTAssertNil(QuickLog.coolingDown(entries, tileID: "coffee", now: t0 + 120_000))
        XCTAssertNil(QuickLog.coolingDown(entries, tileID: "water", now: t0 + 1_000))
    }

    func testTheLoggedLineShowsForFifteenSeconds() {
        let t0 = at(8)
        let entries = [entry("a", "coffee", start: t0 - 60_000), entry("b", "snack", start: t0)]
        XCTAssertEqual(QuickLog.toConfirm(entries, now: t0 + 14_000)?.tileID, "snack")
        XCTAssertNil(QuickLog.toConfirm(entries, now: t0 + 15_000))
        XCTAssertNil(QuickLog.toConfirm([], now: t0))
    }

    func testRedrawsWhenTheLineGoesTheTileUnlocksAndAtMidnight() {
        let t0 = at(8)
        let entries = [entry("a", "coffee", start: t0), entry("old", "water", start: at(6))]
        XCTAssertEqual(QuickLog.redraws(entries, after: t0, calendar: cal), [t0 + 15_000, t0 + 120_000, at(0, day: 14)])
    }

    func testIdsAreDifferentForTapsAtTheSameMoment() {
        let ids = Set((0..<20).map { _ in QuickLog.newID(at(8)) })
        XCTAssertGreaterThan(ids.count, 15)
    }

    func testNineDefaultTiles() {
        XCTAssertEqual(QuickLog.defaultTiles.count, QuickLog.maxTiles)
        XCTAssertEqual(Set(QuickLog.defaultTiles.map(\.id)).count, 9)
    }
}

final class NextUpBoardTests: XCTestCase {
    private let day = [
        FeedEvent(title: "Lunch", begin: at(12, 30), end: at(13, 15)),
        FeedEvent(title: "4:11 PM @ Ardenwood", begin: at(16, 11), end: at(16, 41)),
        FeedEvent(title: "Newark @ 4:55 pm", begin: at(16, 55), end: at(17, 25)),
        FeedEvent(title: "5:55 pm @ Newark", begin: at(17, 55), end: at(18, 25)),
        FeedEvent(title: "Check car", begin: at(18, 0), end: at(18, 30)),
        FeedEvent(title: "Dinner", begin: at(19, 30), end: at(20, 30)),
        FeedEvent(title: "Holiday", begin: at(0, day: 14), end: at(0, day: 15), allDay: true),
    ]

    func testLastTwoDoneOlderFirstAndNextTwo() {
        let b = NextUpBoard.build(day, now: at(17, 47), calendar: cal)
        XCTAssertEqual(b.done.map(\.event.title), ["4:11 PM @ Ardenwood", "Newark @ 4:55 pm"])
        XCTAssertEqual(b.done.map(\.relative), ["1h 6m ago", "22 min ago"])
        XCTAssertEqual(b.next.map(\.event.title), ["5:55 pm @ Newark", "Check car"])
        XCTAssertEqual(b.next.map(\.relative), ["in 8 min", "in 13 min"])
        XCTAssertEqual(b.next[0].times, "5:55 – 6:25 PM")
        XCTAssertEqual(NextUpBoard.build(day, now: at(17, 47), calendar: cal, nextCount: 3).next.last?.event.title, "Dinner")
    }

    func testBarsFillAsEventsGetCloserAndShrinkAsTheyRecede() {
        let b = NextUpBoard.build(day, now: at(17, 47), calendar: cal)
        XCTAssertEqual(b.next[0].bar, 93) // 8 of 120 minutes away
        XCTAssertEqual(b.done.map(\.bar), [45, 81]) // 66 and 22 of 120 minutes ago
    }

    func testAnEventInProgressCountsDownToItsEnd() {
        let b = NextUpBoard.build(day, now: at(18, 13), calendar: cal)
        XCTAssertEqual(b.next.map(\.state), [.now, .now])
        XCTAssertEqual(b.next.map(\.relative), ["ends in 12 min", "ends in 17 min"])
        XCTAssertEqual(b.next[0].bar, 40) // 12 of 30 minutes left
    }

    func testAllDayEventsAndCopiesAreLeftOut() {
        XCTAssertEqual(NextUpBoard.build(day, now: at(21), calendar: cal).next, [])
        let twice = [day[5], day[5]] // the same event in two calendars
        XCTAssertEqual(NextUpBoard.build(twice, now: at(17, 47), calendar: cal).next.count, 1)
    }

    func testOtherDaysShowTheWeekday() {
        let focus = [FeedEvent(title: "Focus block", begin: at(10, day: 14), end: at(17, day: 14))]
        let b = NextUpBoard.build(focus, now: at(17, 47), calendar: cal)
        XCTAssertEqual(b.next[0].relative, "in 16h 13m")
        XCTAssertEqual(b.next[0].times, "Wed 10:00 AM – 5:00 PM")
        XCTAssertEqual(NextUpBoard.build(focus, now: at(9, day: 12), calendar: cal).next[0].relative, "Wed")
    }

    func testTicksFallOnTheMinute() {
        XCTAssertEqual(NextUpBoard.ticks(from: at(8) + 20_000, count: 3), [at(8) + 20_000, at(8, 1), at(8, 2)])
        XCTAssertEqual(NextUpBoard.ticks(from: at(8), count: 1), [at(8)])
    }
}

final class HealthWeekTests: XCTestCase {
    private let today = date(at(15, day: 16)) // a Friday
    private func day(_ d: Int) -> Date { date(at(0, day: d)) }
    private func week(sleeps: [SleepSpan] = [], workouts: [WorkoutInfo] = [],
                      steps: [Date: Int64]? = [:], calories: [Date: Int64]? = [:]) -> Week {
        WeekBuilder.build(today: today, calendar: cal, sleeps: sleeps, workouts: workouts, steps: steps, calories: calories)
    }
    private func workout(_ name: String, _ start: Int64, minutes: Int64) -> WorkoutInfo {
        WorkoutInfo(uuid: UUID().uuidString, name: name, start: start, end: start + minutes * 60_000, source: "Watch")
    }

    func testSevenDaysEndingToday() {
        XCTAssertEqual(week().days, (10...16).map(day))
        XCTAssertEqual(week().todayIndex, 6)
    }

    func testSleepIsFiledUnderTheWakeDayAndANapDoesNotReplaceIt() {
        let night = SleepSpan(start: at(23, 57, day: 15), end: at(6, 58, day: 16), asleepMin: 400)
        let nap = SleepSpan(start: at(14, day: 16), end: at(14, 30, day: 16), asleepMin: 30)
        let w = week(sleeps: [nap, night])
        XCTAssertEqual(w.sleep[6]?.asleepMin, 400)
        XCTAssertNil(w.sleep[5])
        XCTAssertEqual(WeekText.value(.sleep, w, 6), "6h 40m")
        XCTAssertEqual(WeekText.detail(.sleep, w, 6, la), "Fri · today · 11:57 PM – 6:58 AM · 95% efficient")
        XCTAssertEqual(WeekText.value(.sleep, w, 5), "—")
        XCTAssertEqual(WeekText.summary(.sleep, w), "Avg 6h 40m")
    }

    func testWorkoutsAddUpPerDay() {
        let w = week(workouts: [
            workout("Run", at(7, day: 14), minutes: 45),
            workout("Strength training", at(18, day: 14), minutes: 30),
            workout("Run", at(7, day: 12), minutes: 20),
        ])
        XCTAssertEqual(WeekText.value(.workouts, w, 4), "75 min")
        XCTAssertEqual(WeekText.detail(.workouts, w, 4, la), "Wed · Run, Strength training")
        XCTAssertEqual(WeekText.value(.workouts, w, 5), "Rest")
        XCTAssertEqual(WeekText.summary(.workouts, w), "2 of 7 days")
    }

    func testStepsAndCalories() {
        let w = week(steps: [day(16): 4210, day(15): 10_500], calories: [day(16): 900, day(15): 2400, day(14): 2200])
        XCTAssertEqual(WeekText.value(.steps, w, 6), "4,210")
        XCTAssertEqual(WeekText.detail(.steps, w, 6, la), "Fri · today · so far")
        XCTAssertEqual(WeekText.summary(.steps, w), "14,710 this week")
        XCTAssertEqual(WeekText.value(.calories, w, 5), "2,400 cal")
        XCTAssertEqual(WeekText.summary(.calories, w), "Avg 2,300 a day") // today is partial
        XCTAssertEqual(WeekText.barValue(.steps, w, 5), 10_500)
        XCTAssertEqual(WeekText.barValue(.steps, w, 0), 0)
    }

    func testNoAccessSaysSo() {
        let w = week(steps: nil, calories: nil)
        XCTAssertTrue(w.isEmpty)
        XCTAssertEqual(WeekText.value(.steps, w, 6), "—")
        XCTAssertEqual(WeekText.detail(.steps, w, 6, la), "Allow steps in Daily Logger")
        XCTAssertEqual(WeekText.summary(.calories, w), "No access")
    }

    func testASavedWeekMovesAlongWithTheDate() {
        let w = week(sleeps: [SleepSpan(start: at(23, day: 15), end: at(6, day: 16), asleepMin: 400)], steps: [day(16): 4210])
        let next = WeekBuilder.rolled(w, to: date(at(1, day: 17)), calendar: cal)
        XCTAssertEqual(next.days, (11...17).map(day))
        XCTAssertNil(next.sleep[6])
        XCTAssertEqual(next.sleep[5]?.asleepMin, 400)
        XCTAssertEqual(next.steps?[5], 4210)
        XCTAssertEqual(WeekBuilder.rolled(w, to: today, calendar: cal), w)
    }

    func testAWeekSurvivesSaving() throws {
        let w = week(sleeps: [SleepSpan(start: at(23, day: 15), end: at(6, day: 16), asleepMin: 400)], steps: [day(16): 4210], calories: nil)
        XCTAssertEqual(try JSONDecoder().decode(Week.self, from: JSONEncoder().encode(w)), w)
    }

    func testShortDurationsAndLetters() {
        XCTAssertEqual(WeekText.hm(45), "45m")
        XCTAssertEqual(WeekText.hm(425), "7h 5m")
        XCTAssertEqual(WeekText.dayLetter(today, la), "F")
    }
}
