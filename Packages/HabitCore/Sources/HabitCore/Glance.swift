import Foundation

/// What the widgets, Control Center and Siri show: today's water and steps,
/// worked out from the saved data so every surface reads the same numbers.
public struct Glance: Hashable, Sendable {
    public struct Item: Hashable, Sendable, Codable {
        public var value: Double
        public var goal: Double
        public var done: Bool
        public var fraction: Double
        /// "3 of 8 glasses", "5,230 of 8,000 steps".
        public var text: String
        /// Just the number: "3", "5,230".
        public var amount: String
        /// The goal as a number: "8", "8,000".
        public var goalAmount: String
        /// "glasses", "ml", "steps".
        public var unit: String
    }

    public var day: String
    public var water: Item?
    public var steps: Item?
    /// When the step count was last read from Apple Health, if it came from there.
    public var stepsUpdated: Date?
    /// Habits done today and habits planned today (rest days left out).
    public var habitsDone: Int = 0
    public var habitsPlanned: Int = 0
    /// The next dose still to mark today, if any.
    public var nextDose: NextDose?

    public struct NextDose: Hashable, Sendable {
        /// "9:00 PM".
        public var time: String
        /// The medicine's name, or "Medicine" when its name is hidden or names are off for widgets.
        public var name: String
        public var overdue: Bool
        public var at: Date?
    }

    public init(_ data: AppData, day: String, now: Date = Date(), calendar: Calendar = .current) {
        self.day = day
        let index = DayIndex(data)

        if let habit = data.habit(.water), habit.enabled, !habit.archived {
            let s = index.status(of: habit, on: day)
            water = Item(value: s.value, goal: s.goal, done: s.done, fraction: s.fraction,
                         text: data.waterProgress(s), amount: data.waterAmount(s.value),
                         goalAmount: data.waterAmount(s.goal), unit: data.waterUnitName)
        }
        if let habit = data.habit(.steps), habit.enabled, !habit.archived {
            let s = index.status(of: habit, on: day)
            steps = Item(value: s.value, goal: s.goal, done: s.done, fraction: s.fraction,
                         text: "\(Format.whole(s.value)) of \(Format.whole(s.goal)) steps",
                         amount: Format.whole(s.value), goalAmount: Format.whole(s.goal), unit: "steps")
            if habit.source == .health {
                stepsUpdated = data.snapshots.first { $0.habitID == habit.id && $0.day == day }?.updated
            }
        }

        for habit in data.activeHabits {
            let done = index.status(of: habit, on: day).done
            let rest = index.scheduleDay(of: habit, on: day, today: day, weekStartsOn: data.settings.weekStartsOn,
                                         calendar: calendar).isRest
            if done { habitsDone += 1; habitsPlanned += 1 } else if !rest { habitsPlanned += 1 }
        }

        let open = data.medicines.doses(on: day, now: now, calendar: calendar).filter {
            switch $0.state { case .upcoming, .overdue: return true; default: return false }
        }
        if let dose = open.first {
            let showName = data.settings.widgetMedicineNames && !dose.medicine.hideName
            var overdue = false
            if case .overdue = dose.state { overdue = true }
            let at = DayKey.date(for: day, calendar: calendar).flatMap {
                calendar.date(bySettingHour: dose.slot.hour, minute: dose.slot.minute, second: 0, of: $0)
            }
            nextDose = NextDose(time: MedicineData.clock(dose.slot),
                                name: showName ? dose.medicine.name : "Medicine",
                                overdue: overdue, at: at)
        }
    }

    /// "3 of 5 habits done".
    public var habitsText: String {
        habitsPlanned == 0 ? "Nothing planned today" : "\(habitsDone) of \(habitsPlanned) habits done"
    }

    /// What Siri says after logging a glass.
    public var waterSpoken: String {
        guard let water else { return "Water isn't one of your habits. Turn it on in the app's Settings." }
        if water.done { return "Logged. That's \(water.text) today, goal reached." }
        return "Logged. That's \(water.text) today."
    }

    /// What Siri says when asked for today's steps.
    public var stepsSpoken: String {
        guard let steps else { return "Steps aren't one of your habits. Turn them on in the app's Settings." }
        if steps.done { return "You've walked \(steps.amount) steps today. Goal reached." }
        let left = Format.whole(max(steps.goal - steps.value, 0))
        return "You've walked \(steps.amount) steps today, \(left) to go to reach \(Format.whole(steps.goal))."
    }
}
