import Foundation
import HealthKit
import HabitCore

/// Reads steps, exercise minutes and workouts from Apple Health. Read only.
///
/// iOS never tells an app whether the user refused read access (for privacy);
/// a refusal just looks like zero steps. So the app also lets the user switch
/// steps and exercise to manual in Settings.
final class HealthService {
    let store = HKHealthStore()
    private var observing = false

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var stepType: HKQuantityType { HKQuantityType(.stepCount) }
    private var exerciseType: HKQuantityType { HKQuantityType(.appleExerciseTime) }

    private var readTypes: Set<HKObjectType> {
        [stepType, exerciseType, HKObjectType.workoutType()]
    }

    /// Shows Apple Health's permission sheet (once; later calls return at once).
    /// Throws when this build has no HealthKit entitlement, as can happen with sideloading.
    func requestAccess() async throws {
        guard isAvailable else { throw HealthError.notAvailable }
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    enum HealthError: LocalizedError {
        case notAvailable
        var errorDescription: String? { "Apple Health isn't available on this device." }
    }

    struct DayReading {
        var steps: Double
        var exerciseMinutes: Double
        var workout: Bool
    }

    /// Daily totals for the last `days` days including today, keyed by day.
    func readings(days: Int, calendar: Calendar = .current, now: Date = Date()) async throws -> [String: DayReading] {
        let end = now
        let todayStart = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(max(days, 1) - 1), to: todayStart) else { return [:] }

        let steps = try await dailySums(stepType, unit: .count(), start: start, end: end)
        let minutes = try await dailySums(exerciseType, unit: .minute(), start: start, end: end)
        let workoutDays = try await workoutDays(start: start, end: end, calendar: calendar)

        var out: [String: DayReading] = [:]
        for key in DayKey.range(endingAt: DayKey.key(for: now, calendar: calendar), count: days, calendar: calendar) {
            out[key] = DayReading(steps: steps[key] ?? 0, exerciseMinutes: minutes[key] ?? 0,
                                  workout: workoutDays.contains(key))
        }
        return out
    }

    private func dailySums(_ type: HKQuantityType, unit: HKUnit, start: Date, end: Date) async throws -> [String: Double] {
        let predicate = HKSamplePredicate.quantitySample(
            type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end))
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: .cumulativeSum, anchorDate: start,
            intervalComponents: DateComponents(day: 1))
        let collection = try await descriptor.result(for: store)
        var out: [String: Double] = [:]
        for stats in collection.statistics() {
            out[DayKey.key(for: stats.startDate)] = stats.sumQuantity()?.doubleValue(for: unit) ?? 0
        }
        return out
    }

    private func workoutDays(start: Date, end: Date, calendar: Calendar) async throws -> Set<String> {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\HKWorkout.startDate)])
        let workouts = try await descriptor.result(for: store)
        return Set(workouts.map { DayKey.key(for: $0.startDate, calendar: calendar) })
    }

    /// Asks Health to wake the app (about once an hour) when new steps arrive,
    /// so the evening steps reminder can be updated or removed in the background.
    /// Must run at every launch, background launches included.
    func observeSteps(_ onChange: @escaping () async -> Void) {
        guard isAvailable, !observing else { return }
        observing = true
        let query = HKObserverQuery(sampleType: stepType, predicate: nil) { _, completion, error in
            if error != nil {
                completion()
                return
            }
            Task {
                await onChange()
                completion()
            }
        }
        store.execute(query)
        store.enableBackgroundDelivery(for: stepType, frequency: .hourly) { _, _ in }
    }
}
