import Foundation

// MARK: - Stored data

/// How heavy the bleeding was on a day. Spotting doesn't start or extend a period.
public enum Flow: String, Codable, CaseIterable, Sendable {
    case spotting, light, medium, heavy

    public var countsAsPeriod: Bool { self != .spotting }

    public var label: String {
        switch self {
        case .spotting: return "Spotting"
        case .light: return "Light"
        case .medium: return "Medium"
        case .heavy: return "Heavy"
        }
    }
}

public enum CycleSymptom: String, Codable, CaseIterable, Sendable {
    case cramps, headache, bloating, tenderBreasts, acne, backache, tired, moody, nausea, cravings

    public var label: String {
        switch self {
        case .cramps: return "Cramps"
        case .headache: return "Headache"
        case .bloating: return "Bloating"
        case .tenderBreasts: return "Tender breasts"
        case .acne: return "Acne"
        case .backache: return "Backache"
        case .tired: return "Tired"
        case .moody: return "Mood swings"
        case .nausea: return "Nausea"
        case .cravings: return "Cravings"
        }
    }
}

/// Where a day's flow came from.
public enum CycleSource: String, Codable, Sendable {
    case app, health
}

/// An ovulation (LH) test result.
public enum LHTest: String, Codable, CaseIterable, Sendable {
    case negative, positive

    public var label: String { self == .positive ? "Positive" : "Negative" }
}

/// One logged day.
public struct CycleDay: Codable, Hashable, Sendable {
    /// "yyyy-MM-dd", see `DayKey`.
    public var day: String
    public var flow: Flow?
    public var symptoms: Set<CycleSymptom>
    public var note: String?
    public var source: CycleSource
    /// An ovulation test taken that day.
    public var lhTest: LHTest?
    /// Basal body temperature taken on waking, in °C.
    public var temperature: Double?

    public init(day: String, flow: Flow? = nil, symptoms: Set<CycleSymptom> = [], note: String? = nil,
                source: CycleSource = .app, lhTest: LHTest? = nil, temperature: Double? = nil) {
        self.day = day
        self.flow = flow
        self.symptoms = symptoms
        self.note = note
        self.source = source
        self.lhTest = lhTest
        self.temperature = temperature
    }

    public var isEmpty: Bool {
        flow == nil && symptoms.isEmpty && (note ?? "").isEmpty && lhTest == nil && temperature == nil
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        flow = try c.decodeIfPresent(Flow.self, forKey: .flow)
        symptoms = try c.decodeIfPresent(Set<CycleSymptom>.self, forKey: .symptoms) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note)
        source = try c.decodeIfPresent(CycleSource.self, forKey: .source) ?? .app
        lhTest = try c.decodeIfPresent(LHTest.self, forKey: .lhTest)
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature)
    }
}

/// Period tracking: off until turned on in Settings, kept on this iPhone.
public struct CycleData: Codable, Hashable, Sendable {
    public var enabled = false
    /// Used until there are two logged periods to learn from.
    public var typicalCycleLength = 28
    public var typicalPeriodLength = 5
    /// Read periods from Apple Health and save the ones logged here to it.
    public var syncHealth = false
    /// Ask for Face ID before showing the Cycle tab.
    public var requireFaceID = false
    /// Show the fertile window estimate on the calendar.
    public var showFertileWindow = true
    /// A notification at 9 AM, `remindDaysBefore` days before the next period.
    public var remindBeforePeriod = false
    public var remindDaysBefore = 2
    public var days: [CycleDay] = []
    /// Read from Apple Health when sync is on: a temperature per day (basal body
    /// temperature, or Apple Watch's overnight wrist temperature when there's none).
    public var healthTemperatures: [String: Double] = [:]
    /// Days with a positive ovulation test in Apple Health.
    public var healthPositiveLH: [String] = []
    /// Period days from Apple Health that were cleared here. Habits can't delete what another app
    /// saved to Health, so it remembers them and doesn't bring them back on the next sync.
    public var hiddenHealthDays: Set<String> = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        typicalCycleLength = try c.decodeIfPresent(Int.self, forKey: .typicalCycleLength) ?? 28
        typicalPeriodLength = try c.decodeIfPresent(Int.self, forKey: .typicalPeriodLength) ?? 5
        syncHealth = try c.decodeIfPresent(Bool.self, forKey: .syncHealth) ?? false
        requireFaceID = try c.decodeIfPresent(Bool.self, forKey: .requireFaceID) ?? false
        showFertileWindow = try c.decodeIfPresent(Bool.self, forKey: .showFertileWindow) ?? true
        remindBeforePeriod = try c.decodeIfPresent(Bool.self, forKey: .remindBeforePeriod) ?? false
        remindDaysBefore = try c.decodeIfPresent(Int.self, forKey: .remindDaysBefore) ?? 2
        days = try c.decodeIfPresent([CycleDay].self, forKey: .days) ?? []
        healthTemperatures = try c.decodeIfPresent([String: Double].self, forKey: .healthTemperatures) ?? [:]
        healthPositiveLH = try c.decodeIfPresent([String].self, forKey: .healthPositiveLH) ?? []
        hiddenHealthDays = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenHealthDays) ?? []
    }

    public func entry(_ day: String) -> CycleDay? {
        days.first { $0.day == day }
    }

    /// Replaces a day's entry; an empty entry removes the day. Clearing flow from a day that came
    /// from Apple Health hides that day from later syncs; logging flow on it again shows it.
    /// Sync itself passes `fromHealth: true` so it never hides anything.
    public mutating func set(_ entry: CycleDay, fromHealth: Bool = false) {
        if !fromHealth {
            let old = self.entry(entry.day)
            if entry.flow != nil {
                hiddenHealthDays.remove(entry.day)
            } else if old?.flow != nil, old?.source == .health {
                hiddenHealthDays.insert(entry.day)
            }
        }
        days.removeAll { $0.day == entry.day }
        if !entry.isEmpty { days.append(entry) }
        days.sort { $0.day < $1.day }
    }

    /// Logs a period starting on `day`: the typical number of days with flow,
    /// medium for the first two and light after, without touching days already logged.
    /// Returns what it changed, so it can be undone.
    @discardableResult
    public mutating func startPeriod(on day: String, through today: String, calendar: Calendar = .current) -> CycleChange {
        var change = CycleChange(hiddenBefore: hiddenHealthDays)
        for i in 0..<max(typicalPeriodLength, 1) {
            let d = DayKey.adding(i, to: day, calendar: calendar)
            guard d <= today else { break }
            if entry(d)?.flow != nil { continue }
            change.record(d, entry(d))
            var e = entry(d) ?? CycleDay(day: d)
            e.flow = i < 2 ? .medium : .light
            e.source = .app
            set(e)
        }
        return change
    }

    /// The logged period that includes `day`, if any.
    public func period(containing day: String, calendar: Calendar = .current) -> Period? {
        let latest = max(day, days.last?.day ?? day)
        return CycleStats(self, today: latest, calendar: calendar).periods.first { $0.contains(day) }
    }

    /// Clears flow from every day of the period that includes `day`. Symptoms, notes,
    /// tests and temperatures stay. Returns what it changed, or nil when `day` isn't in a period.
    public mutating func removePeriod(containing day: String, calendar: Calendar = .current) -> CycleChange? {
        guard let p = period(containing: day, calendar: calendar) else { return nil }
        var change = CycleChange(hiddenBefore: hiddenHealthDays)
        for e in days where e.day >= p.start && e.day <= p.end && e.flow != nil {
            change.record(e.day, e)
            var cleared = e
            cleared.flow = nil
            cleared.source = .app
            if e.source == .health { hiddenHealthDays.insert(e.day) }
            set(cleared, fromHealth: true)
        }
        return change.days.isEmpty ? nil : change
    }

    /// Puts back exactly the days a change touched, as they were before it.
    public mutating func undo(_ change: CycleChange) {
        let touched = Set(change.days)
        days.removeAll { touched.contains($0.day) }
        days.append(contentsOf: change.before)
        days.sort { $0.day < $1.day }
        hiddenHealthDays = change.hiddenBefore
    }

    /// Ends the period that's running on `day`: removes flow logged after it.
    public mutating func endPeriod(on day: String, calendar: Calendar = .current) {
        let latest = max(day, days.last?.day ?? day)
        let stats = CycleStats(self, today: latest, calendar: calendar)
        guard let current = stats.periods.first(where: { $0.contains(day) }) else { return }
        for i in days.indices where days[i].day > day && days[i].day <= current.end && days[i].flow?.countsAsPeriod == true {
            if days[i].source == .health { hiddenHealthDays.insert(days[i].day) }
            days[i].flow = nil
        }
        days.removeAll { $0.isEmpty }
    }
}

/// What one action did to the cycle log, so it can be undone.
public struct CycleChange: Hashable, Sendable {
    /// Every day the action touched.
    public var days: [String] = []
    /// Those days as they were before; a day missing here had no entry.
    public var before: [CycleDay] = []
    public var hiddenBefore: Set<String> = []

    public init(hiddenBefore: Set<String> = []) {
        self.hiddenBefore = hiddenBefore
    }

    mutating func record(_ day: String, _ entry: CycleDay?) {
        guard !days.contains(day) else { return }
        days.append(day)
        if let entry { before.append(entry) }
    }
}

// MARK: - Working out cycles

/// One period: the first and last day with flow.
public struct Period: Hashable, Sendable {
    public var start: String
    public var end: String

    public func contains(_ day: String) -> Bool { day >= start && day <= end }

    public func length(calendar: Calendar = .current) -> Int {
        DayKey.days(from: start, to: end, calendar: calendar) + 1
    }
}

/// How the ovulation day was worked out.
public enum OvulationBasis: String, Sendable {
    /// Counted back from the expected next period.
    case estimate
    /// A rise in temperature that stayed up (basal or Apple Watch wrist temperature).
    case temperature
    /// The day after a positive ovulation test.
    case lhTest
}

/// Periods, cycle lengths, ovulation and the next period, worked out from the whole history:
/// logged days, plus what Apple Health adds when sync is on.
public struct CycleStats: Sendable {
    /// Oldest first.
    public var periods: [Period]
    /// Days from one period's start to the next, oldest first, outliers left out.
    public var cycleLengths: [Int]
    /// Weighted toward recent cycles (up to the last 12), or the usual length until there are any.
    public var averageCycle: Int
    public var averagePeriod: Int
    /// True when the averages come from logged periods, not the usual lengths.
    public var learned: Bool
    /// How much cycle length moves around (standard deviation in days), from 3 cycles on.
    public var variation: Int?
    /// Cycles that vary by more than about 4 days either way.
    public var isIrregular: Bool
    public var nextStart: String?
    /// The range the next period is likely to start in.
    public var nextEarliest: String?
    public var nextLatest: String?
    /// The day of the current cycle, 1 = the first day of the last period.
    public var cycleDay: Int?
    /// Days until the next period (negative when it's late).
    public var daysUntilNext: Int?
    /// This cycle's ovulation day: found from tests or temperature, or estimated.
    public var ovulationDay: String?
    public var ovulationBasis: OvulationBasis
    /// Days from ovulation to the next period: learned from past cycles, else 14.
    public var lutealLength: Int
    public var lutealLearned: Bool
    /// Ovulation days found in past and current cycles, from tests or temperature.
    public var foundOvulations: [String: OvulationBasis]
    public var today: String

    /// Cycles shorter or longer than this are left out of the average (a missed log or two periods logged as one).
    public static let plausibleCycle = 15...60
    public static let plausibleLuteal = 9...18

    public init(_ data: CycleData, today: String, calendar: Calendar = .current) {
        self.today = today
        // Days with period flow, up to today. A one-day gap doesn't split a period.
        let flowDays = data.days.filter { ($0.flow?.countsAsPeriod ?? false) && $0.day <= today }.map(\.day).sorted()
        var periods: [Period] = []
        for d in flowDays {
            if var last = periods.last, DayKey.days(from: last.end, to: d, calendar: calendar) <= 2 {
                last.end = d
                periods[periods.count - 1] = last
            } else {
                periods.append(Period(start: d, end: d))
            }
        }
        self.periods = periods

        // Cycle lengths from the whole history.
        var lengths: [Int] = []
        for i in periods.indices.dropFirst() {
            let n = DayKey.days(from: periods[i - 1].start, to: periods[i].start, calendar: calendar)
            if Self.plausibleCycle.contains(n) { lengths.append(n) }
        }
        // A cycle far longer than usual is most often a period that wasn't logged.
        if lengths.count >= 4 {
            let median = Self.median(lengths)
            let kept = lengths.filter { Double($0) <= median * 1.6 }
            if kept.count >= 2 { lengths = kept }
        }
        cycleLengths = lengths

        let recent = Array(lengths.suffix(12))
        learned = !recent.isEmpty
        if recent.isEmpty {
            averageCycle = min(max(data.typicalCycleLength, 20), 45)
        } else {
            // Newer cycles count more: each older one weighs 0.85 of the one after it.
            var total = 0.0, weights = 0.0
            for (age, n) in recent.reversed().enumerated() {
                let w = pow(0.85, Double(age))
                total += Double(n) * w
                weights += w
            }
            averageCycle = Int((total / weights).rounded())
        }
        if recent.count >= 3 {
            let mean = Double(recent.reduce(0, +)) / Double(recent.count)
            let sd = (recent.map { pow(Double($0) - mean, 2) }.reduce(0, +) / Double(recent.count - 1)).squareRoot()
            variation = Int(sd.rounded())
            isIrregular = sd > 4
        } else {
            variation = nil
            isIrregular = false
        }

        // Only finished periods: one still running would pull the average down.
        let yesterday = DayKey.adding(-1, to: today, calendar: calendar)
        let periodLengths = periods.filter { $0.end < yesterday }.suffix(12)
            .map { $0.length(calendar: calendar) }.filter { $0 <= 10 }
        averagePeriod = periodLengths.isEmpty
            ? min(max(data.typicalPeriodLength, 2), 10)
            : Int((Double(periodLengths.reduce(0, +)) / Double(periodLengths.count)).rounded())

        // Ovulation signs: tests and temperatures, logged here or read from Apple Health.
        var temps = data.healthTemperatures
        var positives = Set(data.healthPositiveLH)
        for d in data.days {
            if let t = d.temperature { temps[d.day] = t }
            if d.lhTest == .positive { positives.insert(d.day) }
        }
        var found: [String: OvulationBasis] = [:]
        var luteals: [Int] = []
        for (i, p) in periods.enumerated() {
            let last = i + 1 < periods.count
                ? DayKey.adding(-1, to: periods[i + 1].start, calendar: calendar)
                : today
            guard let ov = Self.findOvulation(cycleStart: p.start, through: last, temps: temps,
                                              positives: positives, calendar: calendar) else { continue }
            found[ov.day] = ov.basis
            if i + 1 < periods.count {
                let l = DayKey.days(from: ov.day, to: periods[i + 1].start, calendar: calendar)
                if Self.plausibleLuteal.contains(l) { luteals.append(l) }
            }
        }
        foundOvulations = found
        lutealLearned = !luteals.isEmpty
        lutealLength = luteals.isEmpty ? 14
            : Int((Double(luteals.suffix(6).reduce(0, +)) / Double(luteals.suffix(6).count)).rounded())

        if let last = periods.last {
            cycleDay = DayKey.days(from: last.start, to: today, calendar: calendar) + 1
            // Ovulation already found in this cycle sets the next period more exactly than the calendar.
            let thisCycle = found.filter { $0.key > last.end }.sorted { $0.key < $1.key }.last
            var next: String
            let spread: Int
            if let ov = thisCycle {
                next = DayKey.adding(lutealLength, to: ov.key, calendar: calendar)
                ovulationDay = ov.key
                ovulationBasis = ov.value
                spread = lutealLearned ? 1 : 2
            } else {
                next = DayKey.adding(averageCycle, to: last.start, calendar: calendar)
                // Past the expected start by a whole cycle: show the cycle after.
                if !last.contains(today) {
                    while DayKey.days(from: next, to: today, calendar: calendar) > averageCycle {
                        next = DayKey.adding(averageCycle, to: next, calendar: calendar)
                    }
                }
                ovulationDay = DayKey.adding(-lutealLength, to: next, calendar: calendar)
                ovulationBasis = .estimate
                spread = learned ? min(max(variation ?? 2, 1), 7) : 3
            }
            nextStart = next
            nextEarliest = DayKey.adding(-spread, to: next, calendar: calendar)
            nextLatest = DayKey.adding(spread, to: next, calendar: calendar)
            daysUntilNext = DayKey.days(from: today, to: next, calendar: calendar)
        } else {
            cycleDay = nil
            nextStart = nil
            nextEarliest = nil
            nextLatest = nil
            daysUntilNext = nil
            ovulationDay = nil
            ovulationBasis = .estimate
        }
    }

    /// The ovulation day in one cycle, from the first positive test (ovulation follows a day later),
    /// or else from a temperature rise: three days in a row above the highest of the six before,
    /// one of them by at least 0.2 °C ("three over six"). Ovulation is the day before the rise.
    static func findOvulation(cycleStart: String, through end: String, temps: [String: Double],
                              positives: Set<String>, calendar: Calendar) -> (day: String, basis: OvulationBasis)? {
        let length = DayKey.days(from: cycleStart, to: end, calendar: calendar) + 1
        guard length >= 8 else { return nil }
        let keys = (0..<length).map { DayKey.adding($0, to: cycleStart, calendar: calendar) }
        // Before cycle day 7 a positive test or a high reading is almost never ovulation.
        for k in keys.dropFirst(6) where positives.contains(k) {
            return (DayKey.adding(1, to: k, calendar: calendar), .lhTest)
        }
        guard keys.count >= 10 else { return nil }
        for i in 6..<(keys.count - 2) {
            let before = keys[(i - 6)..<i].compactMap { temps[$0] }
            guard before.count >= 4, let high = before.max() else { continue }
            let after = keys[i...(i + 2)].compactMap { temps[$0] }
            guard after.count == 3, after.allSatisfy({ $0 > high }), after.contains(where: { $0 >= high + 0.2 }) else { continue }
            return (keys[i - 1], .temperature)
        }
        return nil
    }

    static func median(_ xs: [Int]) -> Double {
        let s = xs.sorted()
        return s.count % 2 == 1 ? Double(s[s.count / 2]) : Double(s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// The period running today: logged today, or logged yesterday and still
    /// shorter than usual (today just isn't logged yet).
    public var currentPeriod: Period? {
        guard let last = periods.last else { return nil }
        if last.contains(today) { return last }
        if last.end == DayKey.adding(-1, to: today), DayKey.days(from: last.start, to: today) < averagePeriod {
            return Period(start: last.start, end: today)
        }
        return nil
    }

    /// Days the next period is expected on.
    public func predictedPeriod(calendar: Calendar = .current) -> [String] {
        guard let next = nextStart else { return [] }
        return (0..<averagePeriod).map { DayKey.adding($0, to: next, calendar: calendar) }
    }

    /// An estimate only: the five days before ovulation and the day after.
    public func fertileWindow(calendar: Calendar = .current) -> [String] {
        guard let ovulation = ovulationDay else { return [] }
        return (-5...1).map { DayKey.adding($0, to: ovulation, calendar: calendar) }
    }

    /// The headline on the Cycle screen.
    public var headline: String {
        if let p = currentPeriod {
            let n = DayKey.days(from: p.start, to: today) + 1
            return "Period day \(n)"
        }
        guard let until = daysUntilNext else { return "Log your period to see predictions" }
        switch until {
        case 0: return "Period expected today"
        case 1: return "Period expected tomorrow"
        case 2...: return "Period in \(until) days"
        case -1: return "Period 1 day late"
        default: return "Period \(-until) days late"
        }
    }

    /// The line under it: "Cycle day 12 of about 29".
    public var subline: String? {
        guard let day = cycleDay else { return nil }
        let about = learned ? "about \(averageCycle)" : "about \(averageCycle), until it learns your cycle"
        return "Cycle day \(day) of \(about)"
    }

    /// What the prediction rests on, in a sentence.
    public var basisText: String? {
        guard nextStart != nil else { return nil }
        var parts: [String] = []
        if learned {
            parts.append(cycleLengths.count == 1 ? "Based on 1 cycle" : "Based on \(min(cycleLengths.count, 12)) cycles")
        } else {
            parts.append("Based on your usual cycle length until you log two periods")
        }
        switch ovulationBasis {
        case .lhTest: parts.append("and this cycle's positive ovulation test")
        case .temperature: parts.append("and this cycle's temperature rise")
        case .estimate: break
        }
        var text = parts.joined(separator: " ") + "."
        if isIrregular, let v = variation {
            text += " Your cycles vary by about \(v) days, so the date could move."
        }
        return text
    }
}

public extension DayKey {
    /// Whole days from one key to another (negative when `to` is earlier).
    static func days(from: String, to: String, calendar: Calendar = .current) -> Int {
        guard let a = date(for: from, calendar: calendar), let b = date(for: to, calendar: calendar) else { return 0 }
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }
}
