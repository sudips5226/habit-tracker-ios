import Foundation

/// Short texts for cards, widgets and notifications, shared so they read the same everywhere.
public extension AppData {
    /// Water in the user's unit: "3" glasses or "750" ml.
    func waterAmount(_ ml: Double) -> String {
        switch settings.waterUnit {
        case .glasses: return Format.compact((ml / max(settings.glassML, 1) * 10).rounded() / 10)
        case .millilitres: return Format.whole(ml)
        }
    }

    var waterUnitName: String {
        settings.waterUnit == .glasses ? "glasses" : "ml"
    }

    /// "3 of 8 glasses", "750 of 2,000 ml".
    func waterProgress(_ status: HabitDayStatus) -> String {
        "\(waterAmount(status.value)) of \(waterAmount(status.goal)) \(waterUnitName)"
    }

    /// The line under a habit's name on the Today screen.
    func detail(for habit: Habit, _ s: HabitDayStatus) -> String {
        switch habit.kind {
        case .steps:
            return "\(Format.whole(s.value)) of \(Format.whole(s.goal)) steps"
        case .exercise:
            if habit.source == .health {
                if s.done && s.value < s.goal { return "Done" }
                return "\(Format.whole(s.value)) of \(Format.whole(s.goal)) min"
            }
            return s.done ? "Done" : "Tap when you've exercised"
        case .water:
            return waterProgress(s)
        case .sleep:
            return "\(Format.compact(s.value)) of \(Format.compact(s.goal)) h"
        case .diet, .devTime, .custom:
            switch habit.input {
            case .tick:
                return s.done ? "Done" : (habit.kind == .diet ? "Tap when you've eaten well" : "Not done yet")
            case .count, .duration:
                let unit = habit.unit.isEmpty ? "" : " \(habit.unit)"
                return "\(Format.compact(s.value)) of \(Format.compact(s.goal))\(unit)"
            }
        }
    }

    /// The detail line with the habit's week in it: "Rest day", or
    /// "Done · 2 of 4 this week" for a habit with a weekly target.
    func detail(for habit: Habit, _ s: HabitDayStatus, index: DayIndex, day: String, today: String) -> String {
        let base = detail(for: habit, s)
        let sd = index.scheduleDay(of: habit, on: day, today: today, weekStartsOn: settings.weekStartsOn)
        var parts: [String] = []
        if sd.isRest && !s.done {
            parts.append(s.value > 0 ? base : "Rest day")
            if s.value > 0 { parts.append("rest day") }
        } else {
            parts.append(base)
        }
        if let done = sd.doneThisWeek, let n = sd.timesPerWeek {
            parts.append("\(done) of \(n) this week")
        }
        return parts.joined(separator: " · ")
    }

    /// True when the habit is planned for `day`: not a rest day, or already done anyway.
    func isPlanned(_ habit: Habit, on day: String, index: DayIndex, today: String) -> Bool {
        index.status(of: habit, on: day).done
            || !index.scheduleDay(of: habit, on: day, today: today, weekStartsOn: settings.weekStartsOn).isRest
    }
}
