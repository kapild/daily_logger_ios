import HealthKit

/// Asks Health to wake the app when new sleep or workouts are saved (for
/// example when Withings or your watch syncs a night).
extension HealthSource {
    /// Sets up the wake-ups. Must run at every launch, before the app finishes launching.
    func startObserving() {
        guard available else { return }
        for type in [sleepType, workoutType] as [HKSampleType] {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                guard error == nil else { completion(); return }
                Task {
                    await SyncCoordinator.shared.syncHealth(reason: "New data in Apple Health")
                    completion()
                }
            }
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
        }
    }
}
