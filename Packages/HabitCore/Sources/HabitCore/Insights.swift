import Foundation

/// The four insights on the Insights tab (Dec 30, 2026). Each one describes what was
/// logged, worked out on the phone. None gives health or dose advice or uses blaming
/// words; the goal check only offers a change, and the person decides.
public struct Insight: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case weakSpot, week, goal, medicines }
    public var kind: Kind
    public var title: String
    public var icon: String
    /// The finding, or the "not enough days yet" line.
    public var lines: [String]
    /// False until there are enough days for the finding.
    public var ready: Bool
    /// For the goal check: the habit and the goal it offers.
    public var habitID: UUID?
    public var suggestedGoal: Double?
    public var suggestedGoalText: String?
    public var id: String { kind.rawValue }
}

public enum Insights {
    /// Days needed before each one says anything.
    public static let weakSpotDays = 28     // four of each weekday
    public static let weekDays = 14         // this week and the one before
    public static let goalDays = 14
    public static let medicineDays = 7

    public static func all(_ data: AppData, index: DayIndex, today: String,
                           calendar: Calendar = .current) -> [Insight] {
        [weakSpot(data, index: index, today: today, calendar: calendar),
         week(data, index: index, today: today, calendar: calendar),
         goal(data, index: index, today: today, calendar: calendar),
         medicines(data, today: today, calendar: calendar)].compactMap { $0 }
    }

    // MARK: Helpers

    /// The first day a habit counts from: when it was added, or its first entry if older.
    static func start(of habit: Habit, index: DayIndex, calendar: Calendar) -> String {
        var s = DayKey.key(for: habit.created, calendar: calendar)
        if let first = index.firstDay(habit.id), first < s { s = first }
        return s
    }

    /// Days of history so far, for the habits shown: from the oldest start to yesterday.
    static func daysSoFar(_ habits: [Habit], index: DayIndex, today: String, calendar: Calendar) -> Int {
        guard let oldest = habits.map({ start(of: $0, index: index, calendar: calendar) }).min(),
              let a = DayKey.date(for: oldest, calendar: calendar), let b = DayKey.date(for: today, calendar: calendar)
        else { return 0 }
        return max(calendar.dateComponents([.day], from: a, to: b).day ?? 0, 0)
    }

    static func notYet(_ need: Int, have: Int, what: String) -> String {
        "Not enough days yet. This needs about \(need) days of \(what), and there \(have == 1 ? "is" : "are") \(have) so far."
    }

    /// Planned and done for one habit on one past day; nil before the habit started.
    static func day(_ habit: Habit, _ day: String, data: AppData, index: DayIndex, today: String,
                    calendar: Calendar) -> (planned: Bool, done: Bool)? {
        guard day >= start(of: habit, index: index, calendar: calendar) else { return nil }
        let done = index.status(of: habit, on: day).done
        return (data.isPlanned(habit, on: day, index: index, today: today), done)
    }

    static let weekdayNames = ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"]

    // MARK: 1. Weak spot

    static func weakSpot(_ data: AppData, index: DayIndex, today: String, calendar: Calendar) -> Insight? {
        let habits = data.activeHabits
        guard !habits.isEmpty else { return nil }
        var insight = Insight(kind: .weakSpot, title: "Weak spot", icon: "scope", lines: [], ready: false)
        let have = daysSoFar(habits, index: index, today: today, calendar: calendar)
        guard have >= weakSpotDays else {
            insight.lines = [notYet(weakSpotDays, have: have, what: "habits")]
            return insight
        }
        let days = DayKey.range(endingAt: DayKey.adding(-1, to: today, calendar: calendar), count: 56, calendar: calendar)
        struct Spot { var habit: Habit; var weekday: Int; var done: Int; var planned: Int; var otherDone: Int; var otherPlanned: Int }
        var best: Spot?
        for habit in habits {
            var byDay = [Int: (done: Int, planned: Int)]()
            for d in days {
                guard let r = day(habit, d, data: data, index: index, today: today, calendar: calendar), r.planned,
                      let date = DayKey.date(for: d, calendar: calendar) else { continue }
                let w = calendar.component(.weekday, from: date)
                byDay[w, default: (0, 0)].planned += 1
                if r.done { byDay[w, default: (0, 0)].done += 1 }
            }
            let totalDone = byDay.values.reduce(0) { $0 + $1.done }
            let totalPlanned = byDay.values.reduce(0) { $0 + $1.planned }
            for (w, v) in byDay where v.planned >= 4 {
                let otherDone = totalDone - v.done, otherPlanned = totalPlanned - v.planned
                guard otherPlanned >= 8 else { continue }
                let rate = Double(v.done) / Double(v.planned)
                let other = Double(otherDone) / Double(otherPlanned)
                // Only a clear gap counts: at least 25 points lower, and at least 3 days not done.
                guard other - rate >= 0.25, v.planned - v.done >= 3 else { continue }
                let gap = other - rate
                if best.map({ gap > Double($0.otherDone) / Double($0.otherPlanned) - Double($0.done) / Double($0.planned) }) ?? true {
                    best = Spot(habit: habit, weekday: w, done: v.done, planned: v.planned, otherDone: otherDone, otherPlanned: otherPlanned)
                }
            }
        }
        insight.ready = true
        if let b = best {
            let dayName = weekdayNames[b.weekday - 1]
            insight.lines = [
                "\(b.habit.name) is done least on \(dayName).",
                "It was done on \(b.done) of \(b.planned) planned \(dayName), and on \(b.otherDone) of \(b.otherPlanned) other planned days, over the last 8 weeks.",
            ]
        } else {
            insight.lines = ["No weekday stands out. Over the last 8 weeks your habits went about the same on every day of the week."]
        }
        return insight
    }

    // MARK: 2. This week against last

    static func week(_ data: AppData, index: DayIndex, today: String, calendar: Calendar) -> Insight? {
        let habits = data.activeHabits
        guard !habits.isEmpty else { return nil }
        var insight = Insight(kind: .week, title: "This week against last", icon: "arrow.left.arrow.right", lines: [], ready: false)
        let have = daysSoFar(habits, index: index, today: today, calendar: calendar)
        guard have >= weekDays else {
            insight.lines = [notYet(weekDays, have: have, what: "habits")]
            return insight
        }
        let yesterday = DayKey.adding(-1, to: today, calendar: calendar)
        let this = DayKey.range(endingAt: yesterday, count: 7, calendar: calendar)
        let last = DayKey.range(endingAt: DayKey.adding(-7, to: yesterday, calendar: calendar), count: 7, calendar: calendar)
        func count(_ habit: Habit, _ days: [String]) -> (done: Int, planned: Int) {
            var done = 0, planned = 0
            for d in days {
                guard let r = day(habit, d, data: data, index: index, today: today, calendar: calendar) else { continue }
                if r.planned { planned += 1 }
                if r.done { done += 1 }
            }
            return (done, planned)
        }
        var thisDone = 0, thisPlanned = 0, lastDone = 0, lastPlanned = 0
        var changes: [(name: String, now: Int, before: Int)] = []
        for habit in habits {
            let a = count(habit, this), b = count(habit, last)
            thisDone += a.done; thisPlanned += a.planned; lastDone += b.done; lastPlanned += b.planned
            if b.planned > 0 { changes.append((habit.name, a.done, b.done)) }
        }
        insight.ready = true
        var lines = ["Last 7 days: \(thisDone) of \(thisPlanned) planned habit days done. The 7 days before: \(lastDone) of \(lastPlanned)."]
        if let up = changes.filter({ $0.now > $0.before }).max(by: { $0.now - $0.before < $1.now - $1.before }) {
            lines.append("Up the most: \(up.name), \(up.now) days against \(up.before).")
        }
        if let down = changes.filter({ $0.now < $0.before }).max(by: { $0.before - $0.now < $1.before - $1.now }) {
            lines.append("Down the most: \(down.name), \(down.now) days against \(down.before).")
        }
        if changes.allSatisfy({ $0.now == $0.before }) { lines.append("Every habit came out the same as the week before.") }
        insight.lines = lines
        return insight
    }

    // MARK: 3. Goal check

    static func goal(_ data: AppData, index: DayIndex, today: String, calendar: Calendar) -> Insight? {
        let habits = data.activeHabits.filter { $0.input != .tick || $0.kind == .steps || $0.kind == .sleep || $0.kind == .water }
            .filter { $0.goal > 1 }
        guard !habits.isEmpty else { return nil }
        var insight = Insight(kind: .goal, title: "Goal check", icon: "target", lines: [], ready: false)
        let have = daysSoFar(habits, index: index, today: today, calendar: calendar)
        guard have >= goalDays else {
            insight.lines = [notYet(goalDays, have: have, what: "habits with a goal")]
            return insight
        }
        insight.ready = true
        let days = DayKey.range(endingAt: DayKey.adding(-1, to: today, calendar: calendar), count: 14, calendar: calendar)
        var pick: (habit: Habit, reached: Int, planned: Int, typical: Double)?
        for habit in habits {
            var values: [Double] = [], reached = 0
            for d in days {
                guard let r = day(habit, d, data: data, index: index, today: today, calendar: calendar), r.planned else { continue }
                let s = index.status(of: habit, on: d)
                if s.value > 0 { values.append(s.value) }
                if r.done { reached += 1 }
            }
            let planned = days.filter { day(habit, $0, data: data, index: index, today: today, calendar: calendar)?.planned == true }.count
            // Reached on fewer than a third of planned days, with a week of numbers to go on.
            guard planned >= 10, values.count >= 7, Double(reached) < Double(planned) / 3 else { continue }
            let sorted = values.sorted()
            let typical = sorted[sorted.count * 3 / 4]       // reached on about a quarter of days
            if pick.map({ Double(reached) / Double(planned) < Double($0.reached) / Double($0.planned) }) ?? true {
                pick = (habit, reached, planned, typical)
            }
        }
        guard let p = pick else {
            insight.lines = ["Your goals fit what you've been doing over the last 2 weeks."]
            return insight
        }
        let new = niceGoal(p.typical, for: p.habit, data: data)
        guard new < p.habit.goal else {
            insight.lines = ["Your goals fit what you've been doing over the last 2 weeks."]
            return insight
        }
        let goalText = amount(p.habit.goal, for: p.habit, data: data)
        let newText = amount(new, for: p.habit, data: data)
        insight.lines = [
            "\(p.habit.name) reached \(goalText) on \(p.reached) of the last \(p.planned) planned days.",
            "A goal of \(newText) is about what you reached on your better days. You can keep the goal as it is or change it.",
        ]
        insight.habitID = p.habit.id
        insight.suggestedGoal = new
        insight.suggestedGoalText = newText
        return insight
    }

    /// Rounds a suggested goal to a number people pick: 500 steps, 5 minutes, half an hour of sleep, a glass.
    static func niceGoal(_ value: Double, for habit: Habit, data: AppData) -> Double {
        let step: Double
        switch habit.kind {
        case .steps: step = 500
        case .sleep: step = 0.5
        case .water: step = data.settings.waterUnit == .glasses ? max(data.settings.glassML, 1) : 250
        default: step = habit.input == .duration ? 5 : 1
        }
        return max((value / step).rounded(.down) * step, step)
    }

    static func amount(_ value: Double, for habit: Habit, data: AppData) -> String {
        switch habit.kind {
        case .steps: return "\(Format.whole(value)) steps"
        case .sleep: return "\(Format.compact(value)) h of sleep"
        case .water: return "\(data.waterAmount(value)) \(data.waterUnitName)"
        default:
            if habit.input == .duration { return "\(Format.whole(value)) min" }
            return habit.unit.isEmpty ? Format.compact(value) : "\(Format.compact(value)) \(habit.unit)"
        }
    }

    // MARK: 4. Medicines

    static func medicines(_ data: AppData, today: String, calendar: Calendar) -> Insight? {
        let meds = data.medicines
        guard !meds.active.isEmpty else { return nil }
        var insight = Insight(kind: .medicines, title: "Medicines", icon: "pills", lines: [], ready: false)
        let days = DayKey.range(endingAt: DayKey.adding(-1, to: today, calendar: calendar), count: 14, calendar: calendar)
        guard let now = DayKey.date(for: today, calendar: calendar) else { return nil }
        var planned = 0, taken = 0, onTime = 0, daysWithDoses = Set<String>()
        var unmarkedByPart = [String: Int]()
        for d in days {
            for dose in meds.doses(on: d, now: now, calendar: calendar) {
                planned += 1; daysWithDoses.insert(d)
                switch dose.state {
                case .taken(let at):
                    taken += 1
                    if abs(at.timeIntervalSince(dose.due)) <= Double(dose.medicine.followUpMinutes * 60) { onTime += 1 }
                case .notMarked:
                    unmarkedByPart[part(of: dose.slot), default: 0] += 1
                default: break
                }
            }
        }
        var lines: [String] = []
        if daysWithDoses.count < medicineDays {
            lines.append(notYet(medicineDays, have: daysWithDoses.count, what: "doses"))
        } else {
            insight.ready = true
            lines.append("Last 14 days: \(taken) of \(planned) doses marked taken, \(onTime) of them within the follow-up time.")
            let unmarked = unmarkedByPart.values.reduce(0, +)
            if unmarked >= 2, let top = unmarkedByPart.max(by: { $0.value < $1.value }), top.value * 2 > unmarked {
                lines.append("\(top.key.prefix(1).uppercased() + top.key.dropFirst()) doses were left unmarked most: \(top.value) of \(unmarked).")
            } else if unmarked == 0 {
                lines.append("Every dose in those days was marked.")
            }
        }
        // Stock and course, which need no history.
        for m in meds.current(today: today, calendar: calendar) {
            var bits: [String] = []
            if let course = m.courseText(on: today, calendar: calendar) { bits.append(course) }
            if let stock = meds.stockText(m) { bits.append(stock) }
            if !bits.isEmpty { lines.append("\(m.name): \(bits.joined(separator: ", ")).") }
        }
        insight.lines = lines
        if !insight.ready && lines.count > 1 { insight.ready = true }
        return insight
    }

    static func part(of t: TimeOfDay) -> String {
        switch t.hour {
        case 5..<12: return "morning"
        case 12..<17: return "afternoon"
        case 17..<23: return "evening"
        default: return "night"
        }
    }
}
