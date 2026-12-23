import Foundation
import HealthKit

/// Reads sleep from Apple Health. Google Health (Fitbit), Apple Watch and other apps all
/// write there. BrushStreak only reads, and nothing leaves the phone.
@MainActor
final class SleepService {
    private let store = HKHealthStore()
    private var observer: HKObserverQuery?

    private var sleepType: HKCategoryType { HKCategoryType(.sleepAnalysis) }

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Shows Apple's permission screen the first time. Apple never tells an app whether reading
    /// was allowed, so an empty result later may mean "not allowed" or "no data".
    func requestAccess() async throws {
        #if DEBUG
        if let nights = Demo.sleepToSeed {
            try await store.requestAuthorization(toShare: [sleepType], read: [sleepType])
            try await store.save(nights.map {
                HKCategorySample(type: sleepType, value: HKCategoryValueSleepAnalysis.asleepCore.rawValue, start: $0.start, end: $0.end)
            })
            return
        }
        #endif
        try await store.requestAuthorization(toShare: [], read: [sleepType])
    }

    /// Starts background updates. Must run at every launch, because iOS starts the app in the
    /// background when new sleep data arrives.
    func startUpdates(_ onChange: @escaping @MainActor () async -> Void) {
        guard Self.isAvailable, observer == nil else { return }
        let query = HKObserverQuery(sampleType: sleepType, predicate: nil) { _, completion, error in
            Task { @MainActor in
                if error == nil { await onChange() }
                // Without this call HealthKit stops waking the app after three attempts.
                completion()
            }
        }
        observer = query
        store.execute(query)
        store.enableBackgroundDelivery(for: sleepType, frequency: .immediate) { _, _ in }
    }

    func samples(since start: Date) async throws -> [SleepSample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil)
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let results = try await query.result(for: store)
        return results.compactMap { sample -> SleepSample? in
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
            if HKCategoryValueSleepAnalysis.allAsleepValues.contains(value) {
                return SleepSample(start: sample.startDate, end: sample.endDate, kind: .asleep)
            }
            return value == .inBed ? SleepSample(start: sample.startDate, end: sample.endDate, kind: .inBed) : nil
        }
    }
}
