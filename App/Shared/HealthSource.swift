import HealthKit
import LoggerCore

/// Reads sleep, workouts, steps and calories from Apple Health. Quick log's
/// own saves are in `HealthWriter`.
final class HealthSource {
    static let shared = HealthSource()
    let store = HKHealthStore()
    let sleepType = HKCategoryType(.sleepAnalysis)
    let workoutType = HKObjectType.workoutType()
    private var readTypes: Set<HKObjectType> {
        [sleepType, workoutType, HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned), HKQuantityType(.basalEnergyBurned)]
    }

    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAccess() async throws {
        try await store.requestAuthorization(toShare: HealthWriter.shareTypes, read: readTypes)
    }

    /// Whether Health has something to ask you: never asked, or a newer version reads or saves more.
    func shouldAsk() async -> Bool {
        (try? await store.statusForAuthorizationRequest(toShare: HealthWriter.shareTypes, read: readTypes)) == .shouldRequest
    }

    func sleepSamples(from: Date, to: Date) async throws -> [SleepSample] {
        let samples = try await samples(sleepType, from: from, to: to)
        return samples.compactMap { s -> SleepSample? in
            guard let c = s as? HKCategorySample, let stage = Self.stage(c.value) else { return nil }
            return SleepSample(
                uuid: c.uuid.uuidString,
                start: Int64(c.startDate.timeIntervalSince1970 * 1000),
                end: Int64(c.endDate.timeIntervalSince1970 * 1000),
                stage: stage,
                source: c.sourceRevision.source.name)
        }
    }

    func workouts(from: Date, to: Date) async throws -> [WorkoutInfo] {
        let samples = try await samples(workoutType, from: from, to: to)
        return samples.compactMap { s -> WorkoutInfo? in
            guard let w = s as? HKWorkout else { return nil }
            return WorkoutInfo(
                uuid: w.uuid.uuidString,
                name: Self.name(w.workoutActivityType),
                start: Int64(w.startDate.timeIntervalSince1970 * 1000),
                end: Int64(w.endDate.timeIntervalSince1970 * 1000),
                source: w.sourceRevision.source.name)
        }
    }

    /// Daily totals of `ids` added together, keyed by the start of the day. Health
    /// counts each step once even when the phone and a watch both recorded it.
    /// Nil if there is nothing, which usually means it isn't allowed.
    func daily(_ ids: [HKQuantityTypeIdentifier], _ unit: HKUnit, from first: Date, to end: Date,
               _ calendar: Calendar) async -> [Date: Int64]? {
        var out: [Date: Double] = [:]
        for id in ids {
            for (day, value) in (try? await daily(id, unit, from: first, to: end, calendar)) ?? [:] {
                out[day, default: 0] += value
            }
        }
        return out.isEmpty ? nil : out.mapValues { Int64($0.rounded()) }
    }

    private func daily(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, from first: Date, to end: Date,
                       _ calendar: Calendar) async throws -> [Date: Double] {
        try await withCheckedThrowingContinuation { cont in
            let q = HKStatisticsCollectionQuery(
                quantityType: HKQuantityType(id),
                quantitySamplePredicate: HKQuery.predicateForSamples(withStart: first, end: end, options: []),
                options: .cumulativeSum, anchorDate: first, intervalComponents: DateComponents(day: 1))
            q.initialResultsHandler = { _, results, error in
                if let error { cont.resume(throwing: error); return }
                var out: [Date: Double] = [:]
                results?.enumerateStatistics(from: first, to: end) { s, _ in
                    if let sum = s.sumQuantity() { out[calendar.startOfDay(for: s.startDate)] = sum.doubleValue(for: unit) }
                }
                cont.resume(returning: out)
            }
            store.execute(q)
        }
    }

    private func samples(_ type: HKSampleType, from: Date, to: Date) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { cont in
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let q = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, results, error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: results ?? []) }
            }
            store.execute(q)
        }
    }

    private static func stage(_ value: Int) -> SleepSample.Stage? {
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .inBed: return .inBed
        case .asleepUnspecified: return .asleep
        case .asleepCore: return .core
        case .asleepDeep: return .deep
        case .asleepREM: return .rem
        case .awake: return .awake
        default: return nil
        }
    }

    /// Names as the Android app writes them, so calendar titles match.
    static func name(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .badminton: return "Badminton"
        case .baseball: return "Baseball"
        case .basketball: return "Basketball"
        case .cycling: return "Bike ride"
        case .boxing: return "Boxing"
        case .cricket: return "Cricket"
        case .socialDance, .cardioDance: return "Dance"
        case .elliptical: return "Elliptical"
        case .golf: return "Golf"
        case .highIntensityIntervalTraining: return "HIIT"
        case .hiking: return "Hike"
        case .martialArts: return "Martial arts"
        case .pilates: return "Pilates"
        case .climbing: return "Climbing"
        case .rowing: return "Rowing"
        case .running: return "Run"
        case .downhillSkiing, .crossCountrySkiing: return "Skiing"
        case .snowboarding: return "Snowboarding"
        case .soccer: return "Soccer"
        case .squash: return "Squash"
        case .stairClimbing, .stairs: return "Stair climb"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength training"
        case .flexibility: return "Stretching"
        case .surfingSports: return "Surfing"
        case .swimming: return "Swim"
        case .tableTennis: return "Table tennis"
        case .tennis: return "Tennis"
        case .volleyball: return "Volleyball"
        case .walking: return "Walk"
        case .yoga: return "Yoga"
        case .coreTraining: return "Core training"
        case .mixedCardio: return "Cardio"
        default: return "Workout"
        }
    }
}
