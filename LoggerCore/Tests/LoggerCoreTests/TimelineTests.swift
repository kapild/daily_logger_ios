import XCTest
@testable import LoggerCore

/// The Android app's shuttle and commute cases, run against the Swift port.
final class TimelineTests: XCTestCase {
    let geofenced: Set<Place> = [.home, .office]

    func eveningWithRestaurant(_ s: Signals) -> [Signal] {
        [
            s.make(at(9), .arrive, .office),
            s.make(at(16, 55), .leave, .office),
            s.on(at(16, 58)),
            s.off(at(17, 36)),
            s.make(at(18, 51), .arrive, .home),
        ]
    }

    func titles(_ signals: [Signal]) -> [String] {
        PlacesBuilder.build(PlaceTimeline.build(signals, geofenced: geofenced), now: at(23), tz: la).map(\.title)
    }

    func testRideRunsFromShuttleWifiOnToOff() {
        let t = PlaceTimeline.build(eveningWithRestaurant(Signals()), geofenced: geofenced)
        XCTAssertEqual(t.rides.map { [$0.start, $0.end] }, [[at(16, 58), at(17, 36)]])
        XCTAssertEqual(t.trips.map { [$0.start, $0.end] }, [[at(16, 55), at(18, 51)]])
    }

    func testBriefDropIsTheSameRide() {
        let s = Signals()
        let t = PlaceTimeline.build([s.on(at(8, 20)), s.off(at(8, 35)), s.on(at(8, 38)), s.off(at(9, 2))], geofenced: geofenced)
        XCTAssertEqual(t.rides.map { [$0.start, $0.end] }, [[at(8, 20), at(9, 2)]])
    }

    func testLongerBreakIsTwoRides() {
        let s = Signals()
        XCTAssertEqual(PlaceTimeline.build([s.on(at(8)), s.off(at(8, 20)), s.on(at(8, 45)), s.off(at(9, 5))], geofenced: geofenced).rides.count, 2)
    }

    func testEventsSplitTheRideFromTheDoorToDoorTrip() {
        let t = titles(eveningWithRestaurant(Signals()))
        XCTAssertTrue(t.contains { $0.hasPrefix("Commute home by shuttle | Dur: 38 mins |") }, "\(t)")
        XCTAssertTrue(t.contains { $0.hasPrefix("Work to home via shuttle | Dur: 1 hour 56 mins |") }, "\(t)")
        XCTAssertTrue(t.contains("Left office | At: 4:55 pm"), "\(t)")
        XCTAssertTrue(t.contains { $0.hasPrefix("At work | Dur: 7 hours 55 mins | Start: 9:00 am End: 4:55 pm") }, "\(t)")
    }

    func testCarConnectingEndsTheRide() {
        let s = Signals()
        let signals = [
            s.make(at(16, 55), .leave, .office),
            s.on(at(16, 58)),
            s.off(at(17, 38), source: "bluetooth"),
            s.make(at(17, 38), .carOn, source: "bluetooth", detail: "Tesla"),
            s.make(at(18, 30), .carOff, source: "bluetooth", detail: "Tesla"),
            s.make(at(18, 51), .arrive, .home),
        ]
        let t = titles(signals)
        XCTAssertTrue(t.contains { $0.hasPrefix("Commute home by shuttle | Dur: 40 mins |") }, "\(t)")
        XCTAssertTrue(t.contains { $0.hasPrefix("Work to home via shuttle and car | Dur: 1 hour 56 mins |") }, "\(t)")
        XCTAssertTrue(t.contains { $0.hasPrefix("Drive | Dur: 52 mins |") }, "\(t)")
    }

    func testCarCommute() {
        let s = Signals()
        let signals = [
            s.make(at(16, 55), .leave, .office),
            s.make(at(16, 56), .carOn, source: "bluetooth", detail: "Tesla"),
            s.make(at(17, 40), .carOff, source: "bluetooth", detail: "Tesla"),
            s.make(at(17, 42), .arrive, .home),
        ]
        let events = PlacesBuilder.build(PlaceTimeline.build(signals, geofenced: geofenced), now: at(23), tz: la)
        XCTAssertTrue(events.contains { $0.title.hasPrefix("Commute home by car | Dur: 47 mins |") })
        XCTAssertFalse(events.contains { $0.title.hasPrefix("Drive |") })
        let trip = events.first { $0.title.hasPrefix("Commute home") }!
        XCTAssertTrue(trip.notes.hasSuffix("[hc:pl:trip:i1]"), trip.notes)
    }

    func testBackWithinTenMinutesNeverLeft() {
        let s = Signals()
        let t = PlaceTimeline.build([
            s.make(at(9), .arrive, .office),
            s.make(at(12), .leave, .office),
            s.make(at(12, 5), .arrive, .office),
            s.make(at(17), .leave, .office),
        ], geofenced: geofenced)
        XCTAssertEqual(t.visits.count, 1)
        XCTAssertEqual(t.visits[0].end, at(17))
    }

    func testAFreshExitWaits() {
        let s = Signals()
        let signals = [s.make(at(9), .arrive, .office), s.make(at(17), .leave, .office)]
        let early = PlacesBuilder.build(PlaceTimeline.build(signals, geofenced: geofenced), now: at(17, 5), tz: la)
        XCTAssertFalse(early.contains { $0.title.hasPrefix("Left office") })
        let later = PlacesBuilder.build(PlaceTimeline.build(signals, geofenced: geofenced), now: at(17, 20), tz: la)
        XCTAssertTrue(later.contains { $0.title.hasPrefix("Left office") })
    }
}

/// Drives on 24 Dec 2026, from the motion sensor, while working at home.
final class DrivesAtHomeTests: XCTestCase {
    let geofenced: Set<Place> = [.home, .office]

    private func drive(_ s: Signals, _ from: Int64, _ to: Int64, detail: String = "Driving") -> [Signal] {
        [s.make(from, .carOn, source: "motion", detail: detail), s.make(to, .carOff, source: "motion", detail: detail)]
    }

    private func day(_ s: Signals) -> [Signal] {
        var out: [Signal] = [s.make(at(8), .arrive, .home)]
        out += drive(s, at(10, 49), at(10, 52))
        out.append(s.make(at(10, 58), .leave, .home))
        out += drive(s, at(11, 49), at(12, 6))
        out.append(s.make(at(12), .arrive, .home))
        out += drive(s, at(13, 45), at(14, 13))
        out += drive(s, at(14, 23), at(15, 8))
        out += drive(s, at(15, 25), at(15, 32))
        out += drive(s, at(16, 7), at(16, 21))
        out.append(s.make(at(16, 9), .leave, .home))
        out += drive(s, at(17, 30), at(18, 3))
        out.append(s.make(at(17, 45), .arrive, .home))
        return out
    }

    private func drives(_ signals: [Signal]) -> [[Int64]] {
        PlaceTimeline.build(signals.sorted { $0.ts < $1.ts }, geofenced: geofenced).drives.map { [$0.start, $0.end] }
    }

    func testDrivesWhileHomeAreDroppedAndOnesThatRanOnAreCut() {
        XCTAssertEqual(drives(day(Signals())), [
            [at(10, 49), at(10, 52)], // just before the exit was seen: leaving
            [at(11, 49), at(12, 2)],  // cut 2 minutes after arriving home
            [at(16, 7), at(16, 21)],  // started at home, left at 4:09
            [at(17, 30), at(17, 47)],
        ])
    }

    func testNoDriveEventsWhileHome() {
        let s = Signals()
        let signals = [s.make(at(12), .arrive, .home)] + drive(s, at(13, 45), at(14, 13)) + drive(s, at(14, 23), at(15, 8))
        let events = PlacesBuilder.build(PlaceTimeline.build(signals, geofenced: geofenced), now: at(23), tz: la)
        XCTAssertFalse(events.contains { $0.title.hasPrefix("Drive |") }, "\(events.map(\.title))")
    }

    func testStillHomeNow() {
        let s = Signals()
        XCTAssertEqual(drives([s.make(at(8), .arrive, .home)] + drive(s, at(9), at(9, 30))), [])
    }

    func testCarBluetoothAtHomeToo() {
        let s = Signals()
        let signals = [s.make(at(8), .arrive, .home)] + drive(s, at(9), at(9, 20), detail: "Tesla")
        XCTAssertEqual(drives(signals), [])
    }

    /// With no exit seen, the stay ends at the last time you got in the car, not the first.
    func testGettingInAndOutDoesNotMoveWhenYouLeft() {
        let s = Signals()
        var signals: [Signal] = [s.make(at(8), .arrive, .home)]
        signals += drive(s, at(13, 45), at(14, 13))
        signals.append(s.make(at(16, 7), .carOn, source: "motion", detail: "Driving"))
        signals.append(s.make(at(16, 50), .carOff, source: "motion", detail: "Driving"))
        signals.append(s.make(at(16, 52), .arrive, .office))
        let t = PlaceTimeline.build(signals, geofenced: geofenced)
        XCTAssertEqual(t.visits[0].end, at(16, 7))
        XCTAssertEqual(t.trips.map { [$0.start, $0.end] }, [[at(16, 7), at(16, 52)]])
        XCTAssertEqual(t.drives.map(\.start), [at(16, 7)])
    }
}
