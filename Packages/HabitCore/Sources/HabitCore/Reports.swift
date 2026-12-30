import Foundation

// MARK: - Monthly report

/// A month at a glance, from what was logged. Rest days are left out of the
/// counts, days before a habit existed don't count, and nothing is called missed.
public struct MonthReport: Sendable {
    public enum Cell: String, Hashable, Sendable { case done, open, rest, none, future }

    public struct Row: Identifiable, Hashable, Sendable {
        public var id: UUID
        public var name: String
        public var icon: String
        public var color: String
        /// One per day of the month.
        public var cells: [Cell]
        public var done: Int
        public var planned: Int
        public var bestRun: Int
        /// "Average 6,420 steps a day" for habits with amounts, nil for ticks.
        public var average: String?
        public var doneText: String { "\(done) of \(planned) planned days" }
        public var share: Double { planned > 0 ? Double(done) / Double(planned) : 0 }
    }

    public struct MedicineRow: Identifiable, Hashable, Sendable {
        public var id: UUID
        public var name: String
        public var taken: Int
        public var skipped: Int
        public var notMarked: Int
        public var text: String {
            var parts = ["\(taken) taken"]
            if skipped > 0 { parts.append("\(skipped) skipped") }
            if notMarked > 0 { parts.append("\(notMarked) not marked") }
            return parts.joined(separator: ", ")
        }
    }

    /// "2026-12".
    public var month: String
    public var title: String
    public var days: [String]
    public var rows: [Row]
    public var medicines: [MedicineRow]
    public var headline: String

    public init(_ data: AppData, month: String, today: String, now: Date = Date(), calendar: Calendar = .current) {
        self.month = month
        let first = month + "-01"
        let firstDate = DayKey.date(for: first, calendar: calendar) ?? Date()
        let count = calendar.range(of: .day, in: .month, for: firstDate)?.count ?? 30
        let days = (0..<count).map { DayKey.adding($0, to: first, calendar: calendar) }
        self.days = days
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "LLLL yyyy"
        title = f.string(from: firstDate)

        let index = DayIndex(data)
        let week = data.settings.weekStartsOn
        rows = data.activeHabits.map { habit in
            var created = DayKey.key(for: habit.created, calendar: calendar)
            if let firstLog = index.firstDay(habit.id), firstLog < created { created = firstLog }
            var cells: [Cell] = []
            var run = 0, best = 0, total = 0.0, counted = 0
            for day in days {
                let cell: Cell
                if day > today { cell = .future }
                else if index.status(of: habit, on: day).done { cell = .done }
                else if day < created { cell = .none }
                else if index.scheduleDay(of: habit, on: day, today: today, weekStartsOn: week, calendar: calendar).isRest { cell = .rest }
                else if day == today { cell = .future }   // today isn't over yet
                else { cell = .open }
                cells.append(cell)
                if cell == .done { run += 1; best = max(best, run) } else if cell == .open { run = 0 }
                if day <= today, day >= created { total += index.status(of: habit, on: day).value; counted += 1 }
            }
            let done = cells.filter { $0 == .done }.count
            let planned = done + cells.filter { $0 == .open }.count
            var average: String?
            if habit.input != .tick || habit.kind == .steps || habit.kind == .sleep, counted > 0, total > 0 {
                let avg = total / Double(counted)
                switch habit.kind {
                case .steps: average = "Average \(Format.whole(avg)) steps a day"
                case .sleep: average = "Average \(Format.compact((avg * 10).rounded() / 10)) h a night"
                case .water:
                    if data.settings.waterUnit == .glasses {
                        average = "Average \(Format.compact((avg / max(data.settings.glassML, 1) * 10).rounded() / 10)) glasses a day"
                    } else {
                        average = "Average \(Format.whole(avg)) ml a day"
                    }
                default:
                    average = habit.unit.isEmpty ? nil : "Average \(Format.compact((avg * 10).rounded() / 10)) \(habit.unit) a day"
                }
            }
            return Row(id: habit.id, name: habit.name, icon: habit.icon, color: habit.color, cells: cells,
                       done: done, planned: planned, bestRun: best, average: average)
        }

        var meds: [MedicineRow] = []
        for medicine in data.medicines.active {
            var taken = 0, skipped = 0, notMarked = 0
            for day in days where day <= today {
                for dose in data.medicines.doses(on: day, now: now, calendar: calendar) where dose.medicine.id == medicine.id {
                    switch dose.state {
                    case .taken: taken += 1
                    case .skipped: skipped += 1
                    case .notMarked: notMarked += 1
                    case .upcoming, .overdue: break     // still today
                    }
                }
            }
            if taken + skipped + notMarked > 0 {
                meds.append(MedicineRow(id: medicine.id, name: medicine.name, taken: taken, skipped: skipped, notMarked: notMarked))
            }
        }
        medicines = meds

        let done = rows.reduce(0) { $0 + $1.done }
        let planned = rows.reduce(0) { $0 + $1.planned }
        if planned == 0 {
            headline = "Nothing logged in \(title) yet."
        } else {
            headline = "\(done) of \(planned) planned habit days done in \(title)."
        }
    }
}

// MARK: - Doctor summary

/// What goes into the summary for a doctor. Only the sections the person ticks,
/// for the dates they pick. It lists what was logged, writes "not logged" for
/// days with nothing, says "not marked" for doses with no mark, labels any
/// predicted date as an estimate, and draws no conclusions.
public struct DoctorReport: Sendable {
    public struct Options: Hashable, Sendable {
        public var from: String
        public var through: String
        public var medicines = true
        public var water = true
        public var habits = false
        /// Off until the person ticks it.
        public var cycle = false
        public var name = ""
        public init(from: String, through: String) {
            self.from = from
            self.through = through
        }
    }

    public struct Table: Hashable, Sendable {
        public var title: String
        public var note: String?
        public var columns: [String]
        public var rows: [[String]]
    }

    public var title: String
    public var subtitle: String
    public var tables: [Table]
    public var footer: String

    public init(_ data: AppData, options o: Options, today: String, now: Date = Date(), calendar: Calendar = .current) {
        let through = min(o.through, today)
        let count = max(DayKey.days(from: o.from, to: through, calendar: calendar) + 1, 0)
        let days = (0..<count).map { DayKey.adding($0, to: o.from, calendar: calendar) }
        let index = DayIndex(data)
        title = o.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Health log" : "Health log: \(o.name)"
        subtitle = "\(Self.pretty(o.from, calendar)) to \(Self.pretty(through, calendar)) · made with Tinystride on \(Self.pretty(today, calendar))"
        var tables: [Table] = []

        if o.medicines {
            var rows: [[String]] = []
            for day in days {
                for dose in data.medicines.doses(on: day, now: now, calendar: calendar) {
                    let what = [dose.medicine.name, dose.medicine.strength].filter { !$0.isEmpty }.joined(separator: " ")
                    let state: String
                    switch dose.state {
                    case .taken(let at): state = "Taken \(Self.time(at, calendar))"
                    case .skipped: state = "Skipped"
                    case .notMarked: state = "Not marked"
                    case .upcoming, .overdue: state = "Not marked yet"
                    }
                    rows.append([Self.pretty(day, calendar), MedicineData.clock(dose.slot), what, state])
                }
            }
            tables.append(Table(title: "Medicines", note: rows.isEmpty ? "No medicines planned in these dates." :
                                    "As marked in the app. \"Not marked\" means nothing was recorded, not that a dose was missed.",
                                columns: ["Date", "Planned", "Medicine", "Recorded"], rows: rows))
        }

        if o.water, let water = data.habit(.water) {
            let glasses = data.settings.waterUnit == .glasses
            let rows = days.map { day -> [String] in
                let ml = index.status(of: water, on: day).value
                let value: String
                if ml <= 0 { value = "Not logged" }
                else if glasses { value = "\(Format.compact((ml / max(data.settings.glassML, 1) * 10).rounded() / 10)) glasses (\(Format.whole(ml)) ml)" }
                else { value = "\(Format.whole(ml)) ml" }
                return [Self.pretty(day, calendar), value]
            }
            tables.append(Table(title: "Water", note: "Totals as logged.", columns: ["Date", "Water"], rows: rows))
        }

        if o.habits {
            let habits = data.activeHabits.filter { $0.kind != .water }
            let rows = habits.map { habit -> [String] in
                let done = days.filter { index.status(of: habit, on: $0).done }.count
                return [habit.name, "\(done) of \(days.count) days"]
            }
            tables.append(Table(title: "Habits", note: "Days marked done in the app.", columns: ["Habit", "Done"], rows: rows))
        }

        if o.cycle, data.cycle.enabled {
            let byDay = Dictionary(data.cycle.days.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
            var rows: [[String]] = []
            for day in days {
                guard let entry = byDay[day], !entry.isEmpty else { continue }
                var parts: [String] = []
                if let flow = entry.flow { parts.append(flow.label) }
                if !entry.symptoms.isEmpty { parts.append(entry.symptoms.map(\.label).sorted().joined(separator: ", ")) }
                if let lh = entry.lhTest { parts.append("LH test \(lh.label.lowercased())") }
                if let t = entry.temperature { parts.append("\(Format.compact((t * 100).rounded() / 100)) °C") }
                rows.append([Self.pretty(day, calendar), parts.joined(separator: "; ")])
            }
            let stats = CycleStats(data.cycle, today: today, calendar: calendar)
            var note = "Days with nothing logged are left out."
            if let next = stats.nextStart {
                note += " Next period, estimated from past cycles (an estimate, not a medical prediction): around \(Self.pretty(next, calendar))."
            }
            tables.append(Table(title: "Cycle", note: note, columns: ["Date", "Logged"], rows: rows))
        }

        self.tables = tables
        footer = "Recorded by the user in Tinystride. Not a medical record and not checked by Tinystride."
    }

    static func pretty(_ day: String, _ calendar: Calendar) -> String {
        guard let date = DayKey.date(for: day, calendar: calendar) else { return day }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE d MMM yyyy"
        return f.string(from: date)
    }

    static func time(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return MedicineData.clock(TimeOfDay(c.hour ?? 0, c.minute ?? 0))
    }
}
