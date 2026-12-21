import Foundation

/// What a Quick log entry is saved to Apple Health as.
public enum HealthKind: String, CaseIterable, Sendable {
    case caffeine, alcohol, sexualActivity
}

/// One entry as Apple Health should hold it.
public struct HealthEntry: Equatable, Sendable {
    /// The entry's calendar tag, so Health keeps one copy per entry.
    public var syncID: String
    /// Goes up with each edit; Health replaces a copy with a newer one.
    public var version: Int64
    public var kind: HealthKind
    /// Milligrams of caffeine, or a number of drinks. Not used for sexual activity.
    public var amount: Double
    public var atMs: Int64
}

/// A copy Daily Logger saved to Health earlier.
public struct SavedHealthEntry: Equatable, Sendable {
    public var syncID: String
    public var version: Int64

    public init(syncID: String, version: Int64) {
        self.syncID = syncID
        self.version = version
    }
}

/// Coffee, Alcohol and Intimate taps are also saved to Apple Health. Every
/// other tile stays calendar-only.
public enum QuickLogHealth {
    /// One Coffee tap is two shots of espresso.
    public static let caffeinePerCoffeeMg = 128.0

    public static func kind(for tileID: String) -> (kind: HealthKind, amount: Double)? {
        switch tileID {
        case "coffee": return (.caffeine, caffeinePerCoffeeMg)
        case "alcohol": return (.alcohol, 1)
        case "intimate": return (.sexualActivity, 1)
        default: return nil
        }
    }

    /// How the Log tab describes it: "caffeine, 128 mg".
    public static func label(for tileID: String) -> String? {
        guard let k = kind(for: tileID) else { return nil }
        switch k.kind {
        case .caffeine: return "caffeine, \(Int(k.amount)) mg"
        case .alcohol: return Int(k.amount) == 1 ? "1 drink" : "\(Int(k.amount)) drinks"
        case .sexualActivity: return "sexual activity"
        }
    }

    public static func entries(_ log: [LogEntry]) -> [HealthEntry] {
        log.compactMap { e in
            kind(for: e.tileID).map {
                HealthEntry(syncID: QuickLog.tag(e.id), version: e.version, kind: $0.kind, amount: $0.amount, atMs: e.startMs)
            }
        }
    }

    /// What to save and what to delete so Health matches `want`. Only copies of
    /// entries you deleted are removed, never ones that are just missing here,
    /// so reinstalling the app leaves your Health history alone.
    public static func plan(want: [HealthEntry], have: [SavedHealthEntry], removed: Set<String>)
        -> (save: [HealthEntry], delete: [String]) {
        let saved = Dictionary(have.map { ($0.syncID, $0.version) }, uniquingKeysWith: max)
        let save = want.filter { w in
            guard let version = saved[w.syncID] else { return true }
            return version < w.version
        }
        let wanted = Set(want.map(\.syncID))
        let delete = Set(have.map(\.syncID)).intersection(removed).subtracting(wanted).sorted()
        return (save, delete)
    }
}
