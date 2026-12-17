import Foundation
import HealthKit
import HabitCore

/// Reads steps, exercise minutes, workouts and sleep from Apple Health. Read only.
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

    private var sleepType: HKCategoryType { HKCategoryType(.sleepAnalysis) }

    private var readTypes: Set<HKObjectType> {
        [stepType, exerciseType, HKObjectType.workoutType(), sleepType]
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

    /// Hours asleep per night for the last `days` days including today, keyed by the
    /// day you woke up. Overlapping iPhone and Watch samples are counted once.
    func sleepNights(days: Int, calendar: Calendar = .current, now: Date = Date()) async throws -> [String: Double] {
        let todayStart = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -max(days, 1), to: todayStart) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\HKCategorySample.startDate)])
        let samples = try await descriptor.result(for: store)
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let intervals = samples
            .filter { asleep.contains($0.value) && $0.endDate > $0.startDate }
            .map { DateInterval(start: $0.startDate, end: $0.endDate) }
        let nights = SleepMath.hoursByDay(intervals, calendar: calendar)
        var out: [String: Double] = [:]
        for key in DayKey.range(endingAt: DayKey.key(for: now, calendar: calendar), count: days, calendar: calendar) {
            out[key] = nights[key] ?? 0
        }
        return out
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

    // MARK: - Cycle tracking

    private var flowType: HKCategoryType { HKCategoryType(.menstrualFlow) }
    private var spottingType: HKCategoryType { HKCategoryType(.intermenstrualBleeding) }

    /// Asks to read and save period days. Separate from the habits' request, and
    /// only made when cycle tracking with Apple Health is turned on.
    private var ovulationTestType: HKCategoryType { HKCategoryType(.ovulationTestResult) }
    private var basalTempType: HKQuantityType { HKQuantityType(.basalBodyTemperature) }
    private var wristTempType: HKQuantityType { HKQuantityType(.appleSleepingWristTemperature) }

    /// Saves period days; reads them back with ovulation tests and temperatures,
    /// which make the ovulation and next-period estimates better.
    /// Asking again only shows a sheet for types not asked about before.
    func requestCycleAccess() async throws {
        guard isAvailable else { throw HealthError.notAvailable }
        let share: Set<HKSampleType> = [flowType, spottingType]
        let read: Set<HKObjectType> = [flowType, spottingType, ovulationTestType, basalTempType, wristTempType]
        try await store.requestAuthorization(toShare: share, read: read)
    }

    struct OvulationSigns {
        /// One temperature a day, all from one kind of reading so they compare.
        var temperatures: [String: Double] = [:]
        var positiveTests: [String] = []
    }

    /// Ovulation tests and temperatures from Apple Health for the last `days` days.
    /// Basal body temperature is used when there are enough readings, else
    /// Apple Watch's overnight wrist temperature (keyed by the morning it ends).
    func ovulationSigns(days: Int = 400, calendar: Calendar = .current, now: Date = Date()) async throws -> OvulationSigns {
        guard let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) else { return OvulationSigns() }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
        var out = OvulationSigns()

        let tests = try await HKSampleQueryDescriptor(
            predicates: [.categorySample(type: ovulationTestType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\HKCategorySample.startDate)]).result(for: store)
        out.positiveTests = Array(Set(tests
            .filter { $0.value == HKCategoryValueOvulationTestResult.luteinizingHormoneSurge.rawValue }
            .map { DayKey.key(for: $0.startDate, calendar: calendar) })).sorted()

        let celsius = HKUnit.degreeCelsius()
        let basal = try await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: basalTempType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\HKQuantitySample.startDate)]).result(for: store)
        if basal.count >= 10 {
            // The first reading of the day is the waking one.
            for s in basal {
                let day = DayKey.key(for: s.startDate, calendar: calendar)
                if out.temperatures[day] == nil { out.temperatures[day] = s.quantity.doubleValue(for: celsius) }
            }
        } else {
            let wrist = try await HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: wristTempType, predicate: predicate)],
                sortDescriptors: [SortDescriptor(\HKQuantitySample.endDate)]).result(for: store)
            for s in wrist {
                out.temperatures[DayKey.key(for: s.endDate, calendar: calendar)] = s.quantity.doubleValue(for: celsius)
            }
        }
        return out
    }

    // Raw values shared by HKCategoryValueVaginalBleeding and the older menstrual flow values.
    private static let unspecified = 1, light = 2, medium = 3, heavy = 4, none = 5

    /// Period days in Apple Health for the last `days` days, keyed by day.
    func cycleDays(days: Int = 400, calendar: Calendar = .current, now: Date = Date()) async throws -> [String: Flow] {
        guard let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
        var out: [String: Flow] = [:]

        let spotting = try await HKSampleQueryDescriptor(
            predicates: [.categorySample(type: spottingType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\HKCategorySample.startDate)]).result(for: store)
        for s in spotting { out[DayKey.key(for: s.startDate, calendar: calendar)] = .spotting }

        let flows = try await HKSampleQueryDescriptor(
            predicates: [.categorySample(type: flowType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\HKCategorySample.startDate)]).result(for: store)
        for s in flows {
            let flow: Flow?
            switch s.value {
            case Self.light: flow = .light
            case Self.medium, Self.unspecified: flow = .medium
            case Self.heavy: flow = .heavy
            default: flow = nil
            }
            if let flow { out[DayKey.key(for: s.startDate, calendar: calendar)] = flow }
        }
        return out
    }

    /// Replaces what this app saved to Apple Health for a day with `flow` (nothing when nil).
    func saveCycleDay(_ day: String, flow: Flow?, periodStart: Bool, calendar: Calendar = .current) async throws {
        guard let dayStart = DayKey.date(for: day, calendar: calendar),
              let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return }
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd, options: .strictStartDate),
        ])
        for type in [flowType, spottingType] {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                store.deleteObjects(of: type, predicate: mine) { _, _, error in
                    if let error { c.resume(throwing: error) } else { c.resume() }
                }
            }
        }
        guard let flow else { return }
        let sample: HKCategorySample
        if flow == .spotting {
            sample = HKCategorySample(type: spottingType, value: HKCategoryValue.notApplicable.rawValue,
                                      start: dayStart, end: dayEnd)
        } else {
            let value = flow == .light ? Self.light : flow == .heavy ? Self.heavy : Self.medium
            sample = HKCategorySample(type: flowType, value: value, start: dayStart, end: dayEnd,
                                      metadata: [HKMetadataKeyMenstrualCycleStart: periodStart])
        }
        try await store.save(sample)
    }
}
