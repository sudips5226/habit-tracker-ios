import Foundation

// The Pro features' logic: dev-time timer, sleep nights, the Sunday look-back and CSV export.

public extension HabitKind {
    /// Sleep and dev time come with Pro. (Unlimited custom habits too; see `canAddCustomHabit`.)
    var isPro: Bool { self == .sleep || self == .devTime }
}

// MARK: - Timer

public extension AppData {
    /// The longest a forgotten timer can add in one go.
    static let maxTimerHours: Double = 16

    func timer(for habitID: UUID) -> RunningTimer? {
        timers.first { $0.habitID == habitID }
    }

    mutating func startTimer(_ habitID: UUID, at time: Date = Date()) {
        guard timer(for: habitID) == nil else { return }
        timers.append(RunningTimer(habitID: habitID, start: time))
    }

    /// Stops the timer and logs its minutes, split at midnight so each day gets its own part.
    /// Returns the minutes logged (0 if it ran under half a minute or wasn't running).
    @discardableResult
    mutating func stopTimer(_ habitID: UUID, at end: Date = Date(), calendar: Calendar = .current) -> Double {
        guard let running = timer(for: habitID) else { return 0 }
        timers.removeAll { $0.habitID == habitID }
        let stop = min(end, running.start.addingTimeInterval(Self.maxTimerHours * 3600))
        guard stop > running.start else { return 0 }

        var total = 0.0
        var cursor = running.start
        while cursor < stop {
            let nextMidnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: cursor)) ?? stop
            let partEnd = min(nextMidnight, stop)
            let minutes = (partEnd.timeIntervalSince(cursor) / 60).rounded()
            if minutes > 0 {
                log(habitID, value: minutes, day: DayKey.key(for: cursor, calendar: calendar), at: partEnd)
                total += minutes
            }
            cursor = partEnd
        }
        return total
    }

    /// Discards a running timer without logging anything.
    mutating func cancelTimer(_ habitID: UUID) {
        timers.removeAll { $0.habitID == habitID }
    }
}

// MARK: - Sleep

public enum SleepMath {
    /// Hours asleep per night from Apple Health's sleep samples. A night belongs to the day you
    /// wake up: a sample ending before 6 PM counts for that day, a later one for the next day.
    /// Overlapping samples (iPhone and Watch both recording) are merged, so time isn't counted twice.
    public static func hoursByDay(_ asleep: [DateInterval], calendar: Calendar = .current) -> [String: Double] {
        var byDay: [String: [DateInterval]] = [:]
        for interval in asleep where interval.duration > 0 {
            let hour = calendar.component(.hour, from: interval.end)
            let wakeDay = hour < 18 ? interval.end : calendar.date(byAdding: .day, value: 1, to: interval.end) ?? interval.end
            byDay[DayKey.key(for: wakeDay, calendar: calendar), default: []].append(interval)
        }
        return byDay.mapValues { mergedSeconds($0) / 3600 }
    }

    static func mergedSeconds(_ intervals: [DateInterval]) -> Double {
        let sorted = intervals.sorted { $0.start < $1.start }
        var total = 0.0
        var current: (start: Date, end: Date)?
        for i in sorted {
            if let c = current, i.start <= c.end {
                current = (c.start, max(c.end, i.end))
            } else {
                if let c = current { total += c.end.timeIntervalSince(c.start) }
                current = (i.start, i.end)
            }
        }
        if let c = current { total += c.end.timeIntervalSince(c.start) }
        return total
    }
}

// MARK: - Sunday look-back

public struct WeekReview: Sendable {
    public struct Day: Hashable, Sendable {
        public var day: String
        public var value: Double
        public var fraction: Double
        public var done: Bool
        /// A planned day off for a habit with rest days.
        public var rest: Bool = false
    }

    public struct Row: Identifiable, Hashable, Sendable {
        public var id: UUID
        public var name: String
        public var icon: String
        public var color: String
        public var kind: HabitKind
        public var days: [Day]
        public var daysDone: Int
        public var previousDaysDone: Int
        /// How far the week got toward its plan, 0…1 (7 days, the planned weekdays, or N a week).
        public var score: Double
        /// "6 of 7 days", "3 of 3 planned days", "4 of 4 days this week".
        public var doneText: String
        /// One line: "6 of 7 days", "Average 6,420 steps a day".
        public var summary: String
        /// "2 more days than last week", "Same as last week".
        public var change: String
    }

    /// The seven days, oldest first.
    public var days: [String]
    public var rows: [Row]
    /// Days on which every habit shown was done.
    public var perfectDays: Int
    /// The look-back's first line.
    public var headline: String

    public init(_ data: AppData, endingAt last: String, calendar: Calendar = .current) {
        let index = DayIndex(data)
        let days = DayKey.range(endingAt: last, count: 7, calendar: calendar)
        let previous = DayKey.range(endingAt: DayKey.adding(-7, to: last, calendar: calendar), count: 7, calendar: calendar)
        self.days = days

        let rows: [Row] = data.activeHabits.map { habit in
            let statuses = days.map { index.status(of: habit, on: $0) }
            let schedule = habit.schedule.effective
            let rests = days.map {
                schedule.kind == .weekdays
                    && !schedule.weekdays.contains(DayIndex.weekday(of: $0, calendar: calendar))
            }
            let done = statuses.filter(\.done).count
            let before = previous.filter { index.status(of: habit, on: $0).done }.count
            let average = statuses.map(\.value).reduce(0, +) / Double(max(days.count, 1))

            var summary: String
            switch habit.kind {
            case .steps:
                summary = "Average \(Format.whole(average)) steps a day, goal met \(done) of 7 days"
            case .water:
                summary = "Average \(data.waterAmount(average)) \(data.waterUnitName) a day, goal met \(done) of 7 days"
            case .sleep:
                summary = "Average \(Format.compact((average * 10).rounded() / 10)) h a night, goal met \(done) of 7 nights"
            case .devTime:
                summary = "\(Format.whole(average * 7)) min in all, goal met \(done) of 7 days"
            default:
                summary = "\(done) of 7 days"
            }

            let score: Double
            let doneText: String
            switch schedule.kind {
            case .daily:
                score = Double(done) / 7
                doneText = "\(done) of 7 days"
            case .weekdays:
                let planned = rests.filter { !$0 }.count
                let donePlanned = zip(statuses, rests).filter { $0.0.done && !$0.1 }.count
                score = planned == 0 ? 1 : Double(donePlanned) / Double(planned)
                doneText = "\(donePlanned) of \(planned) planned days"
                summary = kindHasNumbers(habit.kind) ? "\(summary), \(doneText)" : doneText
            case .perWeek:
                let n = schedule.timesPerWeek
                score = min(Double(done) / Double(n), 1)
                doneText = "\(done) days, aiming for \(n)"
                let tail = done >= n ? "goal of \(n) a week met" : "goal is \(n) a week"
                summary = kindHasNumbers(habit.kind) ? "\(summary), \(tail)" : "\(done) of 7 days, \(tail)"
            }

            let diff = done - before
            let change: String
            switch diff {
            case 0: change = "Same as the week before"
            case 1: change = "1 more day than the week before"
            case -1: change = "1 day fewer than the week before"
            case let d where d > 0: change = "\(d) more days than the week before"
            default: change = "\(-diff) days fewer than the week before"
            }

            return Row(id: habit.id, name: habit.name, icon: habit.icon, color: habit.color, kind: habit.kind,
                       days: days.indices.map { Day(day: days[$0], value: statuses[$0].value, fraction: statuses[$0].fraction,
                                                     done: statuses[$0].done, rest: rests[$0]) },
                       daysDone: done, previousDaysDone: before, score: score, doneText: doneText,
                       summary: summary, change: change)
        }

        self.rows = rows
        perfectDays = rows.isEmpty ? 0 : days.indices.filter { i in
            rows.allSatisfy { $0.days[i].done || $0.days[i].rest }
        }.count

        if rows.isEmpty {
            headline = "No habits to look back on yet."
        } else if let best = rows.max(by: { $0.score < $1.score }),
                  let worst = rows.min(by: { $0.score < $1.score }), best.score != worst.score {
            headline = "\(best.name) went best, \(best.doneText). \(worst.name) needs the most help, \(worst.doneText)."
        } else if rows.contains(where: { !habitIsDaily($0, data) }) {
            headline = "Every habit went about the same this week."
        } else {
            let d = rows[0].daysDone
            headline = "Every habit was done on \(d) of 7 days."
        }
    }
}

private func kindHasNumbers(_ kind: HabitKind) -> Bool {
    [.steps, .water, .sleep, .devTime].contains(kind)
}

private func habitIsDaily(_ row: WeekReview.Row, _ data: AppData) -> Bool {
    data.habits.first { $0.id == row.id }?.schedule.isDaily ?? true
}

// MARK: - CSV export

public enum CSVExport {
    public static let header = "date,habit,kind,value,unit,goal,done,note"

    /// One row per habit per day that has anything logged or read from Apple Health,
    /// oldest day first. Archived habits are included so history isn't lost.
    public static func make(_ data: AppData) -> String {
        let index = DayIndex(data)
        var daysByHabit: [UUID: Set<String>] = [:]
        for log in data.logs { daysByHabit[log.habitID, default: []].insert(log.day) }
        for snap in data.snapshots { daysByHabit[snap.habitID, default: []].insert(snap.day) }

        var rows: [(day: String, order: Int, line: String)] = []
        for habit in data.habits {
            for day in daysByHabit[habit.id] ?? [] {
                let s = index.status(of: habit, on: day)
                let note = data.note(habit.id, day: day) ?? ""
                if s.value == 0 && !s.done && note.isEmpty { continue }
                let unit = habit.kind == .water ? "ml" : habit.unit
                let line = [day, habit.name, habit.kind.rawValue, Format.compact(s.value), unit,
                            Format.compact(s.goal), s.done ? "yes" : "no", note].map(escape).joined(separator: ",")
                rows.append((day, habit.order, line))
            }
        }
        rows.sort { $0.day != $1.day ? $0.day < $1.day : $0.order < $1.order }
        return ([header] + rows.map(\.line)).joined(separator: "\n") + "\n"
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
