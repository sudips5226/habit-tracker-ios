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

/// One logged day.
public struct CycleDay: Codable, Hashable, Sendable {
    /// "yyyy-MM-dd", see `DayKey`.
    public var day: String
    public var flow: Flow?
    public var symptoms: Set<CycleSymptom>
    public var note: String?
    public var source: CycleSource

    public init(day: String, flow: Flow? = nil, symptoms: Set<CycleSymptom> = [], note: String? = nil,
                source: CycleSource = .app) {
        self.day = day
        self.flow = flow
        self.symptoms = symptoms
        self.note = note
        self.source = source
    }

    public var isEmpty: Bool { flow == nil && symptoms.isEmpty && (note ?? "").isEmpty }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        flow = try c.decodeIfPresent(Flow.self, forKey: .flow)
        symptoms = try c.decodeIfPresent(Set<CycleSymptom>.self, forKey: .symptoms) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note)
        source = try c.decodeIfPresent(CycleSource.self, forKey: .source) ?? .app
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
    }

    public func entry(_ day: String) -> CycleDay? {
        days.first { $0.day == day }
    }

    /// Replaces a day's entry; an empty entry removes the day.
    public mutating func set(_ entry: CycleDay) {
        days.removeAll { $0.day == entry.day }
        if !entry.isEmpty { days.append(entry) }
        days.sort { $0.day < $1.day }
    }

    /// Logs a period starting on `day`: the typical number of days with flow,
    /// medium for the first two and light after, without touching days already logged.
    public mutating func startPeriod(on day: String, through today: String, calendar: Calendar = .current) {
        for i in 0..<max(typicalPeriodLength, 1) {
            let d = DayKey.adding(i, to: day, calendar: calendar)
            guard d <= today else { break }
            if entry(d)?.flow != nil { continue }
            var e = entry(d) ?? CycleDay(day: d)
            e.flow = i < 2 ? .medium : .light
            e.source = .app
            set(e)
        }
    }

    /// Ends the period that's running on `day`: removes flow logged after it.
    public mutating func endPeriod(on day: String, calendar: Calendar = .current) {
        let latest = max(day, days.last?.day ?? day)
        let stats = CycleStats(self, today: latest, calendar: calendar)
        guard let current = stats.periods.first(where: { $0.contains(day) }) else { return }
        for i in days.indices where days[i].day > day && days[i].day <= current.end && days[i].flow?.countsAsPeriod == true {
            days[i].flow = nil
        }
        days.removeAll { $0.isEmpty }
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

/// Periods, cycle lengths and the next period, worked out from logged days.
public struct CycleStats: Sendable {
    /// Oldest first.
    public var periods: [Period]
    /// Days from one period's start to the next, oldest first, outliers left out.
    public var cycleLengths: [Int]
    /// From the last six cycles, or the typical length until there are any.
    public var averageCycle: Int
    public var averagePeriod: Int
    /// True when the averages come from logged periods, not the typical lengths.
    public var learned: Bool
    public var nextStart: String?
    /// The day of the current cycle, 1 = the first day of the last period.
    public var cycleDay: Int?
    /// Days until the next period (negative when it's late).
    public var daysUntilNext: Int?
    public var today: String

    /// Cycles shorter or longer than this are left out of the average (a missed log or two periods logged as one).
    public static let plausibleCycle = 15...60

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

        var lengths: [Int] = []
        for i in periods.indices.dropFirst() {
            let n = DayKey.days(from: periods[i - 1].start, to: periods[i].start, calendar: calendar)
            if Self.plausibleCycle.contains(n) { lengths.append(n) }
        }
        cycleLengths = lengths

        let recent = lengths.suffix(6)
        learned = !recent.isEmpty
        averageCycle = recent.isEmpty
            ? min(max(data.typicalCycleLength, 20), 45)
            : Int((Double(recent.reduce(0, +)) / Double(recent.count)).rounded())
        // Only finished periods: one still running would pull the average down.
        let yesterday = DayKey.adding(-1, to: today, calendar: calendar)
        let periodLengths = periods.filter { $0.end < yesterday }.suffix(6)
            .map { $0.length(calendar: calendar) }.filter { $0 <= 10 }
        averagePeriod = periodLengths.isEmpty
            ? min(max(data.typicalPeriodLength, 2), 10)
            : Int((Double(periodLengths.reduce(0, +)) / Double(periodLengths.count)).rounded())

        if let last = periods.last {
            let day = DayKey.days(from: last.start, to: today, calendar: calendar) + 1
            cycleDay = day
            var next = DayKey.adding(averageCycle, to: last.start, calendar: calendar)
            // Past the last period's expected next start by a whole cycle: show the cycle after.
            if !last.contains(today) {
                while DayKey.days(from: next, to: today, calendar: calendar) > averageCycle {
                    next = DayKey.adding(averageCycle, to: next, calendar: calendar)
                }
            }
            nextStart = next
            daysUntilNext = DayKey.days(from: today, to: next, calendar: calendar)
        } else {
            cycleDay = nil
            nextStart = nil
            daysUntilNext = nil
        }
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

    /// An estimate only: ovulation is taken as 14 days before the next period,
    /// and the window as the five days before it and the day after.
    public func fertileWindow(calendar: Calendar = .current) -> [String] {
        guard let next = nextStart else { return [] }
        let ovulation = DayKey.adding(-14, to: next, calendar: calendar)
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

    /// The line under it: "Day 12 of about 29".
    public var subline: String? {
        guard let day = cycleDay else { return nil }
        let about = learned ? "about \(averageCycle)" : "about \(averageCycle), until it learns your cycle"
        return "Cycle day \(day) of \(about)"
    }
}

public extension DayKey {
    /// Whole days from one key to another (negative when `to` is earlier).
    static func days(from: String, to: String, calendar: Calendar = .current) -> Int {
        guard let a = date(for: from, calendar: calendar), let b = date(for: to, calendar: calendar) else { return 0 }
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }
}
