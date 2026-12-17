import Foundation

/// Where one habit stands on one day.
public struct HabitDayStatus: Hashable, Sendable {
    /// Steps, exercise minutes, ml of water, a count, or 1/0 for a tick.
    public var value: Double
    public var goal: Double
    public var done: Bool

    public init(value: Double, goal: Double, done: Bool) {
        self.value = value
        self.goal = goal
        self.done = done
    }

    /// 0…1 for progress rings.
    public var fraction: Double {
        if done { return 1 }
        guard goal > 0 else { return 0 }
        return min(max(value / goal, 0), 1)
    }

    /// How much is left to reach the goal (0 when done).
    public var remaining: Double { done ? 0 : max(goal - value, 0) }
}

/// Day totals for every habit, built once from the stored data so that
/// history and streaks don't scan all logs for every day.
public struct DayIndex: Sendable {
    private var manual: [UUID: [String: Double]] = [:]
    private var snaps: [UUID: [String: DaySnapshot]] = [:]
    private var first: [UUID: String] = [:]

    public init(_ data: AppData) {
        for e in data.logs {
            manual[e.habitID, default: [:]][e.day, default: 0] += e.value
            if first[e.habitID].map({ e.day < $0 }) ?? true { first[e.habitID] = e.day }
        }
        for s in data.snapshots {
            snaps[s.habitID, default: [:]][s.day] = s
            if first[s.habitID].map({ s.day < $0 }) ?? true { first[s.habitID] = s.day }
        }
    }

    /// The earliest day with anything logged or read from Health for the habit.
    public func firstDay(_ habitID: UUID) -> String? {
        first[habitID]
    }

    public func manualTotal(_ habitID: UUID, _ day: String) -> Double {
        manual[habitID]?[day] ?? 0
    }

    public func snapshot(_ habitID: UUID, _ day: String) -> DaySnapshot? {
        snaps[habitID]?[day]
    }

    public func status(of habit: Habit, on day: String) -> HabitDayStatus {
        let logged = manualTotal(habit.id, day)
        switch habit.kind {
        case .steps:
            // Steps from Health; typed in by hand when Health isn't connected.
            let value = habit.source == .health ? (snapshot(habit.id, day)?.total ?? 0) : logged
            return HabitDayStatus(value: value, goal: habit.goal, done: habit.goal > 0 && value >= habit.goal)

        case .exercise:
            // Done when Health shows the minutes goal or any workout, or when ticked by hand.
            let snap = habit.source == .health ? snapshot(habit.id, day) : nil
            let minutes = snap?.total ?? 0
            let fromHealth = snap.map { $0.workout || (habit.goal > 0 && $0.total >= habit.goal) } ?? false
            let ticked = logged > 0
            return HabitDayStatus(value: minutes, goal: habit.goal, done: fromHealth || ticked)

        case .sleep:
            let value = habit.source == .health ? (snapshot(habit.id, day)?.total ?? 0) : logged
            return HabitDayStatus(value: value, goal: habit.goal, done: habit.goal > 0 && value >= habit.goal)

        case .diet, .water, .devTime, .custom:
            switch habit.input {
            case .tick:
                return HabitDayStatus(value: logged > 0 ? 1 : 0, goal: 1, done: logged > 0)
            case .count, .duration:
                return HabitDayStatus(value: logged, goal: habit.goal, done: habit.goal > 0 && logged >= habit.goal)
            }
        }
    }

    /// Days in a row the habit was done. If today isn't done yet, the streak
    /// counts back from yesterday, so it isn't "lost" until the day is over.
    public func streak(of habit: Habit, today: String, calendar: Calendar = .current, limit: Int = 3650) -> Int {
        var day = status(of: habit, on: today).done ? today : DayKey.adding(-1, to: today, calendar: calendar)
        var count = 0
        while count < limit, status(of: habit, on: day).done {
            count += 1
            day = DayKey.adding(-1, to: day, calendar: calendar)
        }
        return count
    }
}
