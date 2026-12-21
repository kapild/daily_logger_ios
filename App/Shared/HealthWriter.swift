import Foundation
import HealthKit
import LoggerCore

/// Saves Coffee, Alcohol and Intimate quick logs to Apple Health, one copy per
/// entry. Each copy carries the entry's tag as Health's sync identifier, so an
/// edit replaces it and a deleted entry's copy can be found and removed.
enum HealthWriter {
    private static var store: HKHealthStore { HealthSource.shared.store }

    private static let types: [HealthKind: HKSampleType] = [
        .caffeine: HKQuantityType(.dietaryCaffeine),
        .alcohol: HKQuantityType(.numberOfAlcoholicBeverages),
        .sexualActivity: HKCategoryType(.sexualActivity),
    ]

    static var shareTypes: Set<HKSampleType> { Set(types.values) }

    /// Makes Health match `entries` between `from` and `to`, for the kinds
    /// you've allowed. Nil when there was nothing to do.
    static func apply(_ entries: [LogEntry], removed: Set<String>, from: Date, to: Date) async -> String? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        let want = QuickLogHealth.entries(entries)
        var saved = 0, deleted = 0, failure: String?
        for kind in HealthKind.allCases {
            guard let type = types[kind], store.authorizationStatus(for: type) == .sharingAuthorized else { continue }
            do {
                let plan = QuickLogHealth.plan(
                    want: want.filter { $0.kind == kind },
                    have: try await existing(type, from: from, to: to), removed: removed)
                if !plan.save.isEmpty {
                    try await save(plan.save.map { sample($0, type) })
                    saved += plan.save.count
                }
                if !plan.delete.isEmpty { deleted += try await delete(plan.delete, type) }
            } catch {
                failure = error.localizedDescription
            }
        }
        if let failure { return "Health: \(failure)" }
        guard saved + deleted > 0 else { return nil }
        return "Health: \([saved > 0 ? "\(saved) saved" : nil, deleted > 0 ? "\(deleted) removed" : nil].compactMap { $0 }.joined(separator: ", "))."
    }

    private static func sample(_ e: HealthEntry, _ type: HKSampleType) -> HKSample {
        let at = Date(ms: e.atMs)
        let metadata: [String: Any] = [HKMetadataKeySyncIdentifier: e.syncID, HKMetadataKeySyncVersion: NSNumber(value: e.version)]
        switch e.kind {
        case .caffeine:
            return HKQuantitySample(type: type as! HKQuantityType, quantity: HKQuantity(unit: .gramUnit(with: .milli), doubleValue: e.amount),
                                    start: at, end: at, metadata: metadata)
        case .alcohol:
            return HKQuantitySample(type: type as! HKQuantityType, quantity: HKQuantity(unit: .count(), doubleValue: e.amount),
                                    start: at, end: at, metadata: metadata)
        case .sexualActivity:
            return HKCategorySample(type: type as! HKCategoryType, value: HKCategoryValue.notApplicable.rawValue,
                                    start: at, end: at, metadata: metadata)
        }
    }

    /// Daily Logger's own Quick log copies of `type` between the two dates.
    private static func existing(_ type: HKSampleType, from: Date, to: Date) async throws -> [SavedHealthEntry] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: from, end: to, options: []),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier),
        ])
        return try await withCheckedThrowingContinuation { cont in
            store.execute(HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error { return cont.resume(throwing: error) }
                cont.resume(returning: (samples ?? []).compactMap { s in
                    guard let id = s.metadata?[HKMetadataKeySyncIdentifier] as? String, id.hasPrefix(QuickLog.tagRoot) else { return nil }
                    return SavedHealthEntry(syncID: id, version: (s.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.int64Value ?? 0)
                })
            })
        }
    }

    private static func save(_ samples: [HKSample]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            store.save(samples) { _, error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
    }

    private static func delete(_ syncIDs: [String], _ type: HKSampleType) async throws -> Int {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: syncIDs),
        ])
        return try await withCheckedThrowingContinuation { cont in
            store.deleteObjects(of: type, predicate: predicate) { _, count, error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: count) }
            }
        }
    }
}
