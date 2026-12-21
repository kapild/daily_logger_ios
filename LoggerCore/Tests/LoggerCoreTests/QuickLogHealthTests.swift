import Foundation
import XCTest
@testable import LoggerCore

final class QuickLogHealthTests: XCTestCase {
    private func entry(_ id: String, _ tile: String, start: Int64, saved: Int64? = nil) -> LogEntry {
        LogEntry(id: id, tileID: tile, label: tile.capitalized, emoji: "", startMs: start, tappedMs: start, savedMs: saved)
    }

    func testOnlyCoffeeAlcoholAndIntimateGoToHealth() {
        XCTAssertEqual(QuickLogHealth.kind(for: "coffee")?.kind, .caffeine)
        XCTAssertEqual(QuickLogHealth.kind(for: "coffee")?.amount, 128) // two espresso shots
        XCTAssertEqual(QuickLogHealth.kind(for: "alcohol")?.amount, 1)
        XCTAssertEqual(QuickLogHealth.kind(for: "intimate")?.kind, .sexualActivity)
        for tile in ["meal", "snack", "water", "meds", "nap", "mood", "custom-1"] {
            XCTAssertNil(QuickLogHealth.kind(for: tile), tile)
        }
        XCTAssertEqual(QuickLogHealth.label(for: "coffee"), "caffeine, 128 mg")
        XCTAssertEqual(QuickLogHealth.label(for: "alcohol"), "1 drink")
        XCTAssertNil(QuickLogHealth.label(for: "meds"))
    }

    func testEntriesCarryTheirTagTimeAndVersion() {
        let h = QuickLogHealth.entries([
            entry("a", "coffee", start: at(8)),
            entry("b", "meal", start: at(12)),
            entry("c", "alcohol", start: at(19), saved: at(20)),
        ])
        XCTAssertEqual(h.map(\.syncID), ["iql:a", "iql:c"])
        XCTAssertEqual(h[0].atMs, at(8))
        XCTAssertEqual(h[0].version, at(8)) // never edited: the tap time
        XCTAssertEqual(h[1].version, at(20))
    }

    func testPlanSavesNewAndEditedEntriesOnly() {
        let want = QuickLogHealth.entries([
            entry("new", "coffee", start: at(8)),
            entry("same", "coffee", start: at(9)),
            entry("edited", "coffee", start: at(10), saved: at(11)),
        ])
        let have = [
            SavedHealthEntry(syncID: "iql:same", version: at(9)),
            SavedHealthEntry(syncID: "iql:edited", version: at(10)),
        ]
        let plan = QuickLogHealth.plan(want: want, have: have, removed: [])
        XCTAssertEqual(plan.save.map(\.syncID), ["iql:new", "iql:edited"])
        XCTAssertEqual(plan.delete, [])
    }

    /// A copy whose entry is merely missing (say, after a reinstall) is kept.
    func testPlanDeletesOnlyEntriesYouDeleted() {
        let have = [
            SavedHealthEntry(syncID: "iql:gone", version: 1),
            SavedHealthEntry(syncID: "iql:unknown", version: 1),
        ]
        let plan = QuickLogHealth.plan(want: [], have: have, removed: ["iql:gone", "iql:never-saved"])
        XCTAssertEqual(plan.delete, ["iql:gone"])
        XCTAssertEqual(plan.save, [])
    }

    func testEntriesSavedBeforeThisVersionStillLoad() throws {
        let old = #"{"id":"a","tileID":"coffee","label":"Coffee","emoji":"☕","startMs":1,"minutes":15,"note":"","tappedMs":1}"#
        let e = try JSONDecoder().decode(LogEntry.self, from: Data(old.utf8))
        XCTAssertNil(e.savedMs)
        XCTAssertEqual(e.version, 1)
    }
}
