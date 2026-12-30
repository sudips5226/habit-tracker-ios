import Foundation

public enum Defaults {
    public static let stepGoal: Double = 8000
    public static let exerciseMinutes: Double = 30
    public static let waterML: Double = 2000
    public static let sleepHours: Double = 7
    public static let devMinutes: Double = 60
    /// Custom habits in the free app. Pro removes the limit.
    public static let freeCustomHabits = 3

    /// The built-in habits, in Today-screen order.
    public static func builtInHabit(_ kind: HabitKind, order: Int) -> Habit? {
        switch kind {
        case .steps:
            return Habit(kind: .steps, name: "Steps", icon: "figure.walk", color: HabitColor.green.rawValue,
                         goal: stepGoal, unit: "steps", input: .count, order: order)
        case .exercise:
            return Habit(kind: .exercise, name: "Exercise", icon: "figure.run", color: HabitColor.orange.rawValue,
                         goal: exerciseMinutes, unit: "min", input: .tick, order: order)
        case .diet:
            return Habit(kind: .diet, name: "Ate well", icon: "fork.knife", color: HabitColor.mint.rawValue,
                         goal: 1, unit: "", input: .tick, order: order)
        case .water:
            return Habit(kind: .water, name: "Water", icon: "drop.fill", color: HabitColor.blue.rawValue,
                         goal: waterML, unit: "ml", input: .count, order: order)
        case .sleep:
            return Habit(kind: .sleep, name: "Sleep", icon: "bed.double.fill", color: HabitColor.indigo.rawValue,
                         goal: sleepHours, unit: "h", input: .duration, order: order, enabled: false)
        case .devTime:
            return Habit(kind: .devTime, name: "Dev time", icon: "laptopcomputer", color: HabitColor.purple.rawValue,
                         goal: devMinutes, unit: "min", input: .duration, order: order, enabled: false)
        case .custom:
            return nil
        }
    }

    public static func reminder(_ kind: ReminderKind, habitID: UUID? = nil) -> Reminder {
        switch kind {
        case .stepsBehind:
            return Reminder(kind: .stepsBehind, time: TimeOfDay(19))
        case .water:
            return Reminder(kind: .water, time: TimeOfDay(9), windowStart: TimeOfDay(9),
                            windowEnd: TimeOfDay(20), intervalMinutes: 120)
        case .moveBreak:
            return Reminder(kind: .moveBreak, time: TimeOfDay(10), weekdays: [2, 3, 4, 5, 6],
                            windowStart: TimeOfDay(10), windowEnd: TimeOfDay(18), intervalMinutes: 60)
        case .bedtime:
            return Reminder(kind: .bedtime, time: TimeOfDay(22, 30))
        case .weeklyReview:
            return Reminder(kind: .weeklyReview, time: TimeOfDay(19), weekdays: [1])
        case .habit:
            return Reminder(kind: .habit, habitID: habitID, time: TimeOfDay(20))
        case .period:
            return Reminder(kind: .period, time: TimeOfDay(9))
        case .dailyNote:
            return Reminder(kind: .dailyNote, time: TimeOfDay(8))
        case .medicine:
            return Reminder(kind: .medicine, time: TimeOfDay(8))
        }
    }

    /// A fresh install: the four core habits on, Pro habits off, every reminder off.
    public static func newData() -> AppData {
        var data = AppData()
        ensureBuiltIns(&data)
        return data
    }

    /// Adds any built-in habit or reminder that's missing (first run, or an
    /// update that brings a new one). Never changes or removes existing ones.
    @discardableResult
    public static func ensureBuiltIns(_ data: inout AppData) -> Bool {
        var changed = retireOldBuiltIns(&data)
        let kinds: [HabitKind] = [.steps, .exercise, .water, .sleep]
        for kind in kinds where !data.habits.contains(where: { $0.kind == kind }) {
            let order = (data.habits.map(\.order).max() ?? -1) + 1
            if let habit = builtInHabit(kind, order: order) {
                data.habits.append(habit)
                changed = true
            }
        }
        let reminderKinds: [ReminderKind] = [.stepsBehind, .water, .moveBreak, .bedtime, .weeklyReview, .dailyNote]
        for kind in reminderKinds where !data.reminders.contains(where: { $0.kind == kind }) {
            data.reminders.append(reminder(kind))
            changed = true
        }
        // One reminder per custom habit.
        for habit in data.habits where habit.kind == .custom && !habit.archived {
            if !data.reminders.contains(where: { $0.kind == .habit && $0.habitID == habit.id }) {
                data.reminders.append(reminder(.habit, habitID: habit.id))
                changed = true
            }
        }
        return changed
    }

    /// Ate well and Dev time stopped being built-in habits (Dec 30, 2026). On data
    /// from before that, one that has any history becomes an archived habit of the
    /// person's own, with every entry and note kept, so it can be restored from
    /// Settings > Archived habits. One with no history at all is removed.
    @discardableResult
    public static func retireOldBuiltIns(_ data: inout AppData) -> Bool {
        guard data.version < 2 else { return false }
        for kind in [HabitKind.diet, .devTime] {
            guard let i = data.habits.firstIndex(where: { $0.kind == kind }) else { continue }
            let id = data.habits[i].id
            let hasHistory = data.logs.contains { $0.habitID == id } || data.snapshots.contains { $0.habitID == id }
            if hasHistory {
                data.habits[i].kind = .custom
                data.habits[i].source = .manual
                if kind == .devTime {
                    data.habits[i].input = .count   // minutes, now added by hand rather than with a timer
                    data.habits[i].icon = "laptopcomputer"
                } else {
                    data.habits[i].input = .tick
                }
                data.habits[i].archived = true
                data.timers.removeAll { $0.habitID == id }
                for j in data.reminders.indices where data.reminders[j].habitID == id { data.reminders[j].isOn = false }
            } else {
                data.habits.remove(at: i)
                data.timers.removeAll { $0.habitID == id }
                data.reminders.removeAll { $0.habitID == id }
                data.buddy.sharedHabits.remove(id)
            }
        }
        data.version = 2
        return true
    }
}
