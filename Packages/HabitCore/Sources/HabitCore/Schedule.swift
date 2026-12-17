import Foundation

/// Which days a habit is meant for. Days it isn't meant for are rest days:
/// they don't break a streak, and a tick on one still counts.
public struct HabitSchedule: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Every day (the default).
        case daily
        /// Only on the chosen weekdays, e.g. Mon, Wed, Fri.
        case weekdays
        /// Any days, a number of times each week, e.g. 4 days a week.
        case perWeek
    }

    public var kind: Kind
    /// For `.weekdays`: 1 = Sunday … 7 = Saturday.
    public var weekdays: Set<Int>
    /// For `.perWeek`: 1…6.
    public var timesPerWeek: Int

    public init(kind: Kind = .daily, weekdays: Set<Int> = Set(1...7), timesPerWeek: Int = 4) {
        self.kind = kind
        self.weekdays = weekdays
        self.timesPerWeek = timesPerWeek
    }

    public static let daily = HabitSchedule()

    public static func on(_ weekdays: Set<Int>) -> HabitSchedule {
        HabitSchedule(kind: .weekdays, weekdays: weekdays)
    }

    public static func perWeek(_ times: Int) -> HabitSchedule {
        HabitSchedule(kind: .perWeek, timesPerWeek: times)
    }

    /// What's actually in force: an empty weekday set or 7 times a week is every day.
    public var effective: HabitSchedule {
        switch kind {
        case .daily: return .daily
        case .weekdays:
            let days = weekdays.filter { (1...7).contains($0) }
            return days.isEmpty || days.count == 7 ? .daily : .on(days)
        case .perWeek:
            let n = min(max(timesPerWeek, 1), 7)
            return n == 7 ? .daily : .perWeek(n)
        }
    }

    public var isDaily: Bool { effective.kind == .daily }

    /// The weekdays it's planned on, for reminders. Nil for daily and per-week habits.
    public var plannedWeekdays: Set<Int>? {
        let e = effective
        return e.kind == .weekdays ? e.weekdays : nil
    }

    /// "Every day", "Mon, Wed, Fri", "Weekdays", "4 days a week".
    public func describe(calendar: Calendar = .current, weekStartsOn: Int = 2) -> String {
        let e = effective
        switch e.kind {
        case .daily: return "Every day"
        case .perWeek: return e.timesPerWeek == 1 ? "Once a week" : "\(e.timesPerWeek) days a week"
        case .weekdays:
            if e.weekdays == Set(2...6) { return "Weekdays" }
            if e.weekdays == [1, 7] { return "Weekends" }
            let symbols = calendar.shortWeekdaySymbols
            return HabitSchedule.ordered(e.weekdays, weekStartsOn: weekStartsOn)
                .map { symbols[$0 - 1] }.joined(separator: ", ")
        }
    }

    /// Weekdays in the order the user's week runs.
    public static func ordered(_ days: Set<Int>, weekStartsOn: Int) -> [Int] {
        days.sorted { (($0 - weekStartsOn + 7) % 7) < (($1 - weekStartsOn + 7) % 7) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .daily
        weekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? Set(1...7)
        timesPerWeek = try c.decodeIfPresent(Int.self, forKey: .timesPerWeek) ?? 4
    }
}

/// Where a habit stands in its week, for habits with rest days.
public struct ScheduleDay: Hashable, Sendable {
    /// True when the day is a rest day: not a planned weekday, or a per-week
    /// habit whose count for the week is already met.
    public var isRest: Bool
    /// Per-week habits: days done so far this week, and the target.
    public var doneThisWeek: Int?
    public var timesPerWeek: Int?

    public init(isRest: Bool, doneThisWeek: Int? = nil, timesPerWeek: Int? = nil) {
        self.isRest = isRest
        self.doneThisWeek = doneThisWeek
        self.timesPerWeek = timesPerWeek
    }
}

public extension DayIndex {
    /// The first day of the week that holds `day`.
    static func weekStart(of day: String, weekStartsOn: Int, calendar: Calendar = .current) -> String {
        guard let date = DayKey.date(for: day, calendar: calendar) else { return day }
        let weekday = calendar.component(.weekday, from: date)
        let back = (weekday - weekStartsOn + 7) % 7
        return DayKey.adding(-back, to: day, calendar: calendar)
    }

    static func weekday(of day: String, calendar: Calendar = .current) -> Int {
        guard let date = DayKey.date(for: day, calendar: calendar) else { return 1 }
        return calendar.component(.weekday, from: date)
    }

    /// Days done in the week that holds `day`, counting only up to `through`.
    func doneInWeek(of habit: Habit, day: String, through: String, weekStartsOn: Int,
                    calendar: Calendar = .current) -> Int {
        let start = Self.weekStart(of: day, weekStartsOn: weekStartsOn, calendar: calendar)
        return DayKey.range(endingAt: DayKey.adding(6, to: start, calendar: calendar), count: 7, calendar: calendar)
            .filter { $0 <= through && status(of: habit, on: $0).done }.count
    }

    /// Whether `day` is planned for the habit, seen from `today`.
    func scheduleDay(of habit: Habit, on day: String, today: String, weekStartsOn: Int,
                     calendar: Calendar = .current) -> ScheduleDay {
        let s = habit.schedule.effective
        switch s.kind {
        case .daily:
            return ScheduleDay(isRest: false)
        case .weekdays:
            return ScheduleDay(isRest: !s.weekdays.contains(Self.weekday(of: day, calendar: calendar)))
        case .perWeek:
            // Count the week up to the day itself (or today, for the current week).
            let through = min(today, DayKey.adding(6, to: Self.weekStart(of: day, weekStartsOn: weekStartsOn,
                                                                          calendar: calendar), calendar: calendar))
            let done = doneInWeek(of: habit, day: day, through: through, weekStartsOn: weekStartsOn, calendar: calendar)
            let doneBefore = doneInWeek(of: habit, day: day, through: DayKey.adding(-1, to: day, calendar: calendar),
                                        weekStartsOn: weekStartsOn, calendar: calendar)
            // A rest day once the week's target was met before this day.
            return ScheduleDay(isRest: doneBefore >= s.timesPerWeek, doneThisWeek: done,
                               timesPerWeek: s.timesPerWeek)
        }
    }

    /// The streak, in days, for a habit with rest days.
    ///
    /// Done days add one. Rest days are skipped: planned-off weekdays, and for
    /// "N days a week" habits up to 7 − N missed days in each week. Today not
    /// being done yet never breaks it.
    func streak(of habit: Habit, today: String, weekStartsOn: Int, calendar: Calendar = .current,
                limit: Int = 3650) -> Int {
        let s = habit.schedule.effective
        if s.kind == .daily { return streak(of: habit, today: today, calendar: calendar, limit: limit) }

        // Before the habit existed (or its first entry, for restored history) nothing was missed.
        var created = DayKey.key(for: habit.created, calendar: calendar)
        if let first = firstDay(habit.id), first < created { created = first }
        var count = 0
        var day = today
        var steps = 0

        while steps < limit {
            steps += 1
            let done = status(of: habit, on: day).done
            if done {
                count += 1
            } else if day == today {
                // Not done yet today: doesn't count, doesn't break.
            } else if day < created {
                break
            } else {
                switch s.kind {
                case .weekdays:
                    if s.weekdays.contains(Self.weekday(of: day, calendar: calendar)) { return count }
                case .perWeek:
                    let start = Self.weekStart(of: day, weekStartsOn: weekStartsOn, calendar: calendar)
                    let allowed = 7 - s.timesPerWeek
                    // Missed days earlier in the week are the rest days; a miss
                    // breaks the streak once there are more than the week allows.
                    let earlier = DayKey.range(endingAt: day, count: 7, calendar: calendar)
                        .filter { $0 >= start && $0 >= created && !status(of: habit, on: $0).done }.count
                    if earlier > allowed { return count }
                case .daily:
                    return count
                }
            }
            day = DayKey.adding(-1, to: day, calendar: calendar)
        }
        return count
    }
}
