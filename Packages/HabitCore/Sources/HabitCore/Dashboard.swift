import Foundation

/// Today and widget totals deliberately use the same active list and rest rules.
public struct DashboardProgress: Equatable, Sendable {
    public private(set) var planned = 0
    public private(set) var done = 0
    public private(set) var resting = 0
    public var fraction: Double { planned == 0 ? 0 : Double(done) / Double(planned) }

    public init(_ data: AppData, index: DayIndex, day: String, calendar: Calendar = .current) {
        for habit in data.activeHabits {
            if index.status(of: habit, on: day).done {
                done += 1
                planned += 1
            } else if index.scheduleDay(of: habit, on: day, today: day,
                                        weekStartsOn: data.settings.weekStartsOn, calendar: calendar).isRest {
                resting += 1
            } else {
                planned += 1
            }
        }
    }

    /// Only draw individual glasses when the goal fits and represents whole glasses.
    /// A partial entry, for example 375 ml in 250 ml glasses, fills part of one glass.
    public static func glasses(_ status: HabitDayStatus, glassML: Double) -> [Double]? {
        guard glassML > 0 else { return nil }
        let count = status.goal / glassML
        guard (1...10).contains(count), count.rounded() == count else { return nil }
        return (0..<Int(count)).map { min(1, max(0, status.value / glassML - Double($0))) }
    }
}

public extension DayIndex {
    enum Activity: Sendable, Equatable {
        case done, open, rest, beforeStart
    }

    /// Leave pre-creation dates blank, including for recently added custom habits.
    /// Imported history can predate the habit record.
    func activity(_ habit: Habit, day: String, today: String, weekStartsOn: Int,
                  calendar: Calendar = .current) -> Activity {
        let created = DayKey.key(for: habit.created, calendar: calendar)
        guard day >= min(created, firstDay(habit.id) ?? created) else { return .beforeStart }
        if status(of: habit, on: day).done { return .done }
        let schedule = scheduleDay(of: habit, on: day, today: today,
                                   weekStartsOn: weekStartsOn, calendar: calendar)
        return schedule.isRest ? .rest : .open
    }
}
