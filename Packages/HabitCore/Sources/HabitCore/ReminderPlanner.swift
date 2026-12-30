import Foundation

/// One local notification to schedule.
public struct PlannedNotification: Hashable, Sendable {
    /// Stable per reminder, day and time, so rescheduling replaces rather than duplicates.
    public var id: String
    public var date: Date
    public var title: String
    public var body: String
    public var kind: ReminderKind
    /// Ring as an alarm instead of showing a notification.
    public var alarm: Bool

    public init(id: String, date: Date, title: String, body: String, kind: ReminderKind, alarm: Bool = false) {
        self.id = id
        self.date = date
        self.title = title
        self.body = body
        self.kind = kind
        self.alarm = alarm
    }
}

/// Works out which notifications to schedule.
///
/// iOS can't run a check at exactly 7 PM, so the app schedules a few days of
/// notifications ahead and re-plans whenever it opens or Apple Health wakes it
/// in the background. Today's reminders are left out once their habit is done,
/// and today's texts carry the latest numbers.
public struct ReminderPlanner {
    /// iOS keeps at most 64 pending notifications per app; stay under it.
    public static let maxPending = 60

    public struct TodayState {
        /// nil when the steps habit is turned off.
        public var steps: HabitDayStatus?
        /// nil when the water habit is turned off.
        public var water: HabitDayStatus?
        /// For custom-habit reminders: enabled habits, with today's done state.
        public var habits: [UUID: (name: String, done: Bool)]
        /// Text for today's water progress, e.g. "3 of 8 glasses".
        public var waterProgress: String?
        public var proUnlocked: Bool
        /// Habits planned only on some weekdays: their reminders skip the other days.
        public var habitWeekdays: [UUID: Set<Int>]
        /// The same for the steps habit.
        public var stepsWeekdays: Set<Int>?
        /// The day to send the "period soon" notification on, and how many days ahead it is.
        public var periodSoon: (day: String, daysBefore: Int)?
        /// The progress note for each day ahead it can be worked out for (day key → text).
        public var dailyNotes: [String: String] = [:]

        public init(steps: HabitDayStatus? = nil, water: HabitDayStatus? = nil,
                    habits: [UUID: (name: String, done: Bool)] = [:],
                    waterProgress: String? = nil, proUnlocked: Bool = false,
                    habitWeekdays: [UUID: Set<Int>] = [:], stepsWeekdays: Set<Int>? = nil,
                    periodSoon: (day: String, daysBefore: Int)? = nil) {
            self.periodSoon = periodSoon
            self.steps = steps
            self.water = water
            self.habits = habits
            self.waterProgress = waterProgress
            self.proUnlocked = proUnlocked
            self.habitWeekdays = habitWeekdays
            self.stepsWeekdays = stepsWeekdays
        }
    }

    public var calendar: Calendar
    /// Today plus this many following days.
    public var daysAhead: Int

    public init(calendar: Calendar = .current, daysAhead: Int = 3) {
        self.calendar = calendar
        self.daysAhead = max(daysAhead, 1)
    }

    public func plan(reminders: [Reminder], today: TodayState, now: Date) -> [PlannedNotification] {
        var out: [PlannedNotification] = []
        let todayStart = calendar.startOfDay(for: now)

        for offset in 0..<daysAhead {
            guard let dayStart = calendar.date(byAdding: .day, value: offset, to: todayStart) else { continue }
            let isToday = offset == 0
            let weekday = calendar.component(.weekday, from: dayStart)
            let dayKey = DayKey.key(for: dayStart, calendar: calendar)

            for reminder in reminders where reminder.isOn && reminder.weekdays.contains(weekday) {
                if reminder.kind == .habit, let id = reminder.habitID,
                   let planned = today.habitWeekdays[id], !planned.contains(weekday) { continue }
                if reminder.kind == .stepsBehind, let planned = today.stepsWeekdays,
                   !planned.contains(weekday) { continue }
                guard let text = texts(for: reminder, today: today, isToday: isToday, day: dayKey) else { continue }
                for minutes in times(of: reminder) {
                    guard let date = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60,
                                                   second: 0, of: dayStart),
                          date > now else { continue }
                    let hhmm = String(format: "%02d%02d", minutes / 60, minutes % 60)
                    out.append(PlannedNotification(id: "\(reminder.id.uuidString)-\(dayKey)-\(hhmm)",
                                                   date: date, title: text.title, body: text.body,
                                                   kind: reminder.kind,
                                                   alarm: reminder.ringsAsAlarm && reminder.canRingAsAlarm))
                }
            }
        }
        if let soon = today.periodSoon, let dayStart = DayKey.date(for: soon.day, calendar: calendar),
           let date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: dayStart), date > now,
           let last = calendar.date(byAdding: .day, value: daysAhead, to: todayStart), date < last {
            let body = soon.daysBefore <= 1 ? "Your period may start tomorrow." : "Your period may start in about \(soon.daysBefore) days."
            out.append(PlannedNotification(id: "period-\(soon.day)", date: date, title: "Cycle",
                                           body: body, kind: .period))
        }
        out.sort { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
        return Array(out.prefix(Self.maxPending))
    }

    /// Minutes after midnight at which the reminder fires on a day it runs.
    public func times(of reminder: Reminder) -> [Int] {
        guard reminder.repeatsInWindow else { return [reminder.time.minutes] }
        let start = reminder.windowStart.minutes
        let end = reminder.windowEnd.minutes
        guard end >= start else { return [start] }
        let step = max(reminder.intervalMinutes, 15)
        return Array(stride(from: start, through: end, by: step))
    }

    /// The title and text, or nil when the reminder should be skipped that day.
    private func texts(for reminder: Reminder, today: TodayState, isToday: Bool, day: String) -> (title: String, body: String)? {
        switch reminder.kind {
        case .stepsBehind:
            guard let steps = today.steps else { return nil }
            if isToday {
                if steps.done { return nil }
                let left = Format.whole(steps.remaining)
                let now = Format.whole(steps.value)
                let goal = Format.whole(steps.goal)
                return ("Steps", "You're at \(now) steps, \(left) to go to reach \(goal). A short walk gets you there.")
            }
            return ("Steps", "Evening check on your steps. If you're short of your goal, a short walk now gets you there.")

        case .water:
            guard let water = today.water else { return nil }
            if isToday {
                if water.done { return nil }
                if let progress = today.waterProgress {
                    return ("Water", "Time for a glass of water. \(progress) so far today.")
                }
            }
            return ("Water", "Time for a glass of water.")

        case .moveBreak:
            return ("Move break", "Stand up and move for a couple of minutes.")

        case .bedtime:
            return ("Bedtime", "Time to wind down for bed.")

        case .weeklyReview:
            guard today.proUnlocked else { return nil }
            return ("Your week", "Your weekly look-back is ready.")

        case .period:
            return nil   // planned from `periodSoon`, not from a stored reminder

        case .medicine:
            return nil   // planned from the medicines, not from a stored reminder

        case .dailyNote:
            // Only a day whose note is known; nothing is sent on a day with nothing to say.
            guard let note = today.dailyNotes[day] else { return nil }
            return ("Today", note)

        case .habit:
            guard let id = reminder.habitID, let habit = today.habits[id] else { return nil }
            if isToday && habit.done { return nil }
            return (habit.name, "Still to do today: \(habit.name).")
        }
    }
}

/// Small number formatting that behaves the same on every platform.
public enum Format {
    /// 8000 → "8,000".
    public static func whole(_ value: Double) -> String {
        let n = Int(value.rounded())
        let digits = String(abs(n))
        var out = ""
        for (i, ch) in digits.reversed().enumerated() {
            if i > 0 && i % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return (n < 0 ? "-" : "") + String(out.reversed())
    }

    /// 1.5 → "1.5", 2.0 → "2".
    public static func compact(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        return String(format: "%.1f", value)
    }

    /// For small spaces: 950 → "950", 5230 → "5.2k", 12400 → "12k".
    public static func compactThousands(_ value: Double) -> String {
        let n = max(value, 0).rounded()
        if n < 1000 { return String(Int(n)) }
        let k = n / 1000
        if k < 10 { return compact((k * 10).rounded(.down) / 10) + "k" }
        return String(Int(k.rounded(.down))) + "k"
    }
}
