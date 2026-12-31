import Foundation
import HabitCore

// interop make <folder>    writes files with the iPhone app's code, and what it works out from them
// interop check <folder>   reads files the Android app wrote and compares what both work out
// interop story <seed>-<lines>-<phones>-<rough>          prints a made-up sync story
// interop act <folder>     acts out lines from standard input on the phones and drive in the folder
// interop show <folder>    prints what each phone there shows

setenv("TZ", "Asia/Kolkata", 1)
NSTimeZone.default = TimeZone(identifier: "Asia/Kolkata")!
var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
let args = CommandLine.arguments
guard args.count == 3 else { fatalError("interop make|check <folder>") }
let folder = URL(fileURLWithPath: args[2], isDirectory: true)

/// Everything the apps show that is worked out from the data, as plain text lines.
func answers(_ data: AppData, today: String, hour: Int) -> [String] {
    let now = cal.date(bySettingHour: hour, minute: 10, second: 0, of: DayKey.date(for: today, calendar: cal)!)!
    let index = DayIndex(data)
    let week = data.settings.weekStartsOn
    var out: [String] = []
    func n(_ d: Double) -> String { String(format: "%.4f", d) }

    for h in data.habits.sorted(by: { $0.order < $1.order }) {
        let s = index.status(of: h, on: today)
        let sd = index.scheduleDay(of: h, on: today, today: today, weekStartsOn: week, calendar: cal)
        out.append("habit \(h.name) | \(h.kind.rawValue) | \(h.schedule.describe(calendar: cal, weekStartsOn: week)) | \(n(s.value))/\(n(s.goal)) \(s.done)")
        out.append("  \(data.detail(for: h, s, index: index, day: today, today: today)) | rest \(sd.isRest) | streak \(index.streak(of: h, today: today, weekStartsOn: week, calendar: cal))")
        let days = DayKey.range(endingAt: today, count: 30, calendar: cal)
        out.append("  " + days.map { d in
            switch index.activity(h, day: d, today: today, weekStartsOn: week, calendar: cal) {
            case .done: return "x"; case .open: return "o"; case .rest: return "-"; case .beforeStart: return "."
            }
        }.joined())
    }
    let g = Glance(data, day: today, now: now, calendar: cal)
    out.append("glance \(g.water?.text ?? "-") | \(g.steps?.text ?? "-") | \(g.habitsText) | \(g.nextDose.map { "\($0.name) \($0.time) \($0.overdue)" } ?? "-")")
    for d in DayKey.range(endingAt: today, count: 12, calendar: cal) {
        out.append("note \(d) \(ProgressNote.note(for: data, today: d, calendar: cal) ?? "-")")
    }
    for i in Insights.all(data, index: index, today: today, calendar: cal) {
        out.append("insight \(i.kind.rawValue) \(i.ready) \(i.suggestedGoalText ?? "-")")
        out += i.lines.map { "  \($0)" }
    }
    let r = WeekReview(data, endingAt: today, calendar: cal)
    out.append("review \(r.headline) | \(r.perfectDays)")
    for row in r.rows { out.append("  \(row.name) | \(row.summary) | \(row.change) | \(row.doneText) | \(n(row.score))") }
    for month in [String(today.prefix(7)), String(DayKey.adding(-31, to: today, calendar: cal).prefix(7))] {
        let m = MonthReport(data, month: month, today: today, now: now, calendar: cal)
        out.append("month \(m.title) | \(m.headline)")
        for row in m.rows {
            out.append("  \(row.name) | \(row.doneText) | \(row.bestRun) | \(row.average ?? "-") | " + row.cells.map { String($0.rawValue.prefix(1)) }.joined())
        }
        for med in m.medicines { out.append("  \(med.name): \(med.text)") }
    }
    var o = DoctorReport.Options(from: DayKey.adding(-9, to: today, calendar: cal), through: today)
    o.habits = true
    o.cycle = true
    o.name = "Test"
    let doc = DoctorReport(data, options: o, today: today, now: now, calendar: cal)
    out.append("doctor \(doc.title) | \(doc.subtitle)")
    for t in doc.tables {
        out.append("  \(t.title) | \(t.note ?? "-") | \(t.columns.joined(separator: ","))")
        out += t.rows.map { "    " + $0.joined(separator: " | ") }
    }
    for m in data.medicines.medicines {
        out.append("medicine \(m.name) | \(m.publicName) | \(m.courseText(on: today, calendar: cal) ?? "-") | \(m.lastDay(calendar: cal) ?? "-") | \(data.medicines.stockText(m) ?? "-") | low \(data.medicines.isRunningLow(m, today: today, calendar: cal)) | finished \(m.isFinished(today: today, calendar: cal))")
    }
    let iso = ISO8601DateFormatter()
    for p in data.medicines.plannedNotifications(now: now, daysAhead: 2, calendar: cal) {
        out.append("dose \(iso.string(from: p.date)) | \(p.title) | \(p.body) | \(p.id)")
    }
    let c = CycleStats(data.cycle, today: today, calendar: cal)
    out.append("cycle \(c.headline) | \(c.subline ?? "-") | \(c.nextStart ?? "-") \(c.nextEarliest ?? "-") \(c.nextLatest ?? "-") | \(c.ovulationDay ?? "-") \(c.ovulationBasis.rawValue) | \(c.averageCycle) \(c.averagePeriod) \(c.lutealLength) | \(c.basisText ?? "-")")
    out.append("  periods " + c.periods.map { "\($0.start)..\($0.end)" }.joined(separator: " "))
    return out
}

func write(_ text: String, _ name: String) throws { try Data(text.utf8).write(to: folder.appendingPathComponent(name)) }

/// A person with a long, uneven history: every kind of habit, rest days, archived and
/// Health-read habits, medicines with a course and a hidden name, and logged ovulation signs.
func busy(today: String) -> AppData {
    var data = Defaults.newData()
    data.settings.onboarded = true
    data.settings.proUnlocked = true
    data.settings.waterUnit = .millilitres
    data.settings.glassML = 300
    data.settings.dailyLineStart = "2026-12-02"
    let started = DayKey.date(for: DayKey.adding(-80, to: today, calendar: cal), calendar: cal)!
    var gym = data.addCustomHabit(name: "Gym", icon: "dumbbell.fill", color: .red, input: .tick, goal: 1, unit: "")!
    gym.schedule = .on([2, 4, 6])
    data.habits[data.habits.firstIndex { $0.id == gym.id }!] = gym
    var pages = data.addCustomHabit(name: "Read, slowly", icon: "book.fill", color: .teal, input: .count, goal: 10, unit: "pages")!
    pages.schedule = .perWeek(5)
    data.habits[data.habits.firstIndex { $0.id == pages.id }!] = pages
    let old = data.addCustomHabit(name: "Old \"one\"", icon: "star.fill", color: .pink, input: .tick, goal: 1, unit: "")!
    for i in data.habits.indices {
        data.habits[i].created = started
        if [.steps, .exercise, .sleep].contains(data.habits[i].kind) { data.habits[i].source = .health }
        if data.habits[i].kind == .sleep { data.habits[i].enabled = true }
    }
    let steps = data.habit(.steps)!.id, ex = data.habit(.exercise)!.id, sleep = data.habit(.sleep)!.id, water = data.habit(.water)!.id
    let at = cal.date(bySettingHour: 20, minute: 0, second: 0, of: started)!
    for n in 0..<75 {
        let day = DayKey.adding(-n, to: today, calendar: cal)
        let w = cal.component(.weekday, from: DayKey.date(for: day, calendar: cal)!)
        data.setSnapshot(steps, day: day, total: Double((n * 1237) % 9000 + 1500), at: at)
        data.setSnapshot(ex, day: day, total: Double((n * 13) % 40), workout: n % 11 == 0, at: at)
        data.setSnapshot(sleep, day: day, total: 5.5 + Double((n * 7) % 30) / 10, at: at)
        if w != 1 { data.log(water, value: Double(1000 + (n * 370) % 1500), day: day, source: n % 2 == 0 ? .widget : .siri, at: at) }
        if [2, 4, 6].contains(w), n % 9 != 0 { data.toggleTick(gym.id, day: day, source: .watch) }
        if n % 4 != 1 { data.log(pages.id, value: Double((n * 3) % 14) + 0.5, day: day, at: at) }
        if n > 40, n % 3 == 0 { data.toggleTick(old.id, day: day) }
    }
    data.setNote(gym.id, day: today, note: "Legs, then \"core\"\nand a walk")
    data.archiveHabit(old.id)
    for i in data.reminders.indices { data.reminders[i].isOn = i % 2 == 0 }

    var course = Medicine(name: "Amoxicillin 500 mg", times: [TimeOfDay(20), TimeOfDay(8), TimeOfDay(14, 30)],
                          startDay: DayKey.adding(-4, to: today, calendar: cal), perDose: 1, unit: "capsules", stock: 6,
                          created: started)
    course.courseDays = 7
    course.expiry = "05/2027"
    let hidden = Medicine(name: "Private one", times: [TimeOfDay(9)], weekdays: [2, 3, 5, 7], startDay: "2026-10-01",
                          perDose: 2.5, unit: "ml", stock: 40, hideName: true, followUpMinutes: 45, created: started)
    var ended = Medicine(name: "Ended", times: [TimeOfDay(7)], startDay: DayKey.adding(-30, to: today, calendar: cal), created: started)
    ended.courseDays = 5
    data.medicines.medicines = [course, hidden, ended]
    for n in 0..<30 {
        let day = DayKey.adding(-n, to: today, calendar: cal)
        for m in data.medicines.medicines where m.isPlanned(on: day, calendar: cal) {
            for (k, slot) in m.times.enumerated() where (n + k) % 4 != 1 && !(n == 0 && slot.hour > 8) {
                let due = cal.date(bySettingHour: slot.hour, minute: slot.minute, second: 0, of: DayKey.date(for: day, calendar: cal)!)!
                data.medicines.mark(m.id, day: day, slot: slot, as: (n + k) % 7 == 0 ? .skipped : .taken,
                                    at: due.addingTimeInterval(Double((n * 11) % 50) * 60))
            }
        }
    }
    data.cycle.enabled = true
    data.cycle.requireFaceID = true
    data.cycle.remindBeforePeriod = true
    for (start, length) in [(-88, 5), (-61, 6), (-31, 4), (-3, 3)] {
        for d in 0..<length {
            data.cycle.set(CycleDay(day: DayKey.adding(start + d, to: today, calendar: cal), flow: d < 2 ? .heavy : .light,
                                    symptoms: d == 0 ? [.cramps, .tired, .moody] : [], note: d == 1 ? "héavy, slept" : nil))
        }
    }
    data.cycle.set(CycleDay(day: DayKey.adding(-44, to: today, calendar: cal), lhTest: .positive, temperature: 36.45))
    data.cycle.healthTemperatures = [DayKey.adding(-20, to: today, calendar: cal): 36.4]
    data.cycle.hiddenHealthDays = [DayKey.adding(-10, to: today, calendar: cal)]
    data.buddy.displayName = "Asha"
    data.buddy.sharedHabits = [gym.id]
    return data
}

let cases: [(name: String, today: String, hour: Int)] = [("demo", "2026-12-30", 18), ("busy", "2026-12-31", 12), ("fresh", "2027-01-05", 9)]
let packs: [[PackReader.Line]] = [
    [.init("Rx", height: 0.03), .init("DOLO-650", height: 0.12), .init("Paracetamol Tablets IP", height: 0.05),
     .init("Each uncoated tablet contains:", height: 0.02), .init("Paracetamol IP 650 mg", height: 0.02), .init("15 Tablets", height: 0.03),
     .init("Micro Labs Limited", height: 0.02), .init("B.No. DOBS3456 Mfg. 05/2026 Exp. 04/2029", height: 0.02)],
    [.init("Pan 40", height: 0.1), .init("Each gastro-resistant tablet contains: Pantoprazole Sodium IP", height: 0.03),
     .init("eq. to Pantoprazole 40mg", height: 0.03), .init("EXP.DT. OCT.2027", height: 0.02), .init("MRP Rs 155.00", height: 0.02)],
    [.init("SHELCAL 500", height: 0.1), .init("Calcium & Vitamin D3 Tablets", height: 0.06),
     .init("Each film coated tablet contains: Calcium Carbonate 1250 mg", height: 0.03), .init("Vitamin D3 250 IU", height: 0.03),
     .init("10 x 15 tablets", height: 0.03), .init("Use before", height: 0.02), .init("03/28", height: 0.02)],
    [.init("Calpol", height: 0.1), .init("Paracetamol Oral Suspension IP", height: 0.04),
     .init("Each 5 ml contains: Paracetamol IP 250 mg", height: 0.02), .init("60 ml", height: 0.03)],
    [.init("OTRIVIN ADULT", height: 0.09), .init("Xylometazoline 0.1% w/v", height: 0.04), .init("Nasal drops", height: 0.04), .init("10 ml", height: 0.02)],
]
func reading(_ r: PackReader.Reading) -> String {
    "\(r.name ?? "-") | \(r.otherNames.joined(separator: "; ")) | \(r.strength ?? "-") | \(r.unit ?? "-") | \(r.packCount.map(String.init) ?? "-") | \(r.expiry ?? "-") | \(r.linesRead)"
}

/// The stories the Android tests act out too, with what every phone shows at the end.
let stories = (0..<24).map { (seed: 500 + $0, lines: 120, phones: 2 + $0 % 2, rough: $0 % 4 > 1) }

/// Carries a story's lines out, one phone and one drive per folder.
func act(_ lines: [(Int, String)], in root: URL) async throws {
    // The folder, or the local Supabase when both.py --server made an account there for this story.
    let env = ProcessInfo.processInfo.environment
    if let url = env["STORY_SERVER"], let text = env["STORY_SESSION"] {
        let session = try JSONDecoder().decode(SyncSession.self, from: Data(text.utf8))
        let client = SyncClient(SyncServer(url: URL(string: url)!, key: "test"), session: session)
        return try await act(lines, in: root, drive: LockedDrive(client, lock: SyncLock(code: "7KQ2M4XW9PC0DE5TART1", user: session.user)))
    }
    try await act(lines, in: root, drive: try FolderDrive(root.appendingPathComponent("drive")))
}
func act(_ lines: [(Int, String)], in root: URL, drive: some SyncDrive) async throws {
    var phones: [Int: ScenarioPhone] = [:]
    for (step, line) in lines {
        let (n, what, details) = SyncScenario.parse(line)
        if phones[n] == nil { phones[n] = try ScenarioPhone(root.appendingPathComponent("phone\(n)"), n) }
        try await phones[n]!.act(what, details, step: step, drive: drive)
        try phones[n]!.save()
        phones[n] = nil     // read back from its files each time, like an app that was closed
    }
}
func show(_ root: URL) throws -> [String] {
    try (0..<3).flatMap { n -> [String] in
        let f = root.appendingPathComponent("phone\(n)")
        return FileManager.default.fileExists(atPath: f.path) ? ["phone \(n)"] + (try ScenarioPhone(f, n).summary()) : []
    }
}

switch args[1] {
case "story":
    let p = args[2].split(separator: "-").map { Int($0)! }
    print(SyncScenario.make(seed: p[0], lines: p[1], phones: p[2], rough: p[3] == 1).joined(separator: "\n"))

case "act":
    var lines: [(Int, String)] = []
    while let line = readLine() {
        let p = line.split(separator: "\t", maxSplits: 1).map(String.init)
        lines.append((Int(p[0])!, p[1]))
    }
    try await act(lines, in: folder)

case "show":
    print(try show(folder).joined(separator: "\n"))

case "make":
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for c in cases {
        let data = c.name == "demo" ? Demo.data(today: c.today, calendar: cal) : c.name == "busy" ? busy(today: c.today) : Defaults.newData()
        let raw = try Backup.make(data, now: cal.date(bySettingHour: c.hour, minute: 0, second: 0, of: DayKey.date(for: c.today, calendar: cal)!)!)
        try raw.write(to: folder.appendingPathComponent("\(c.name)-backup.json"))
        // Worked out from the file as it reads back, since dates are saved to the second.
        let back = try Backup.read(raw)
        try write(answers(back, today: c.today, hour: c.hour).joined(separator: "\n") + "\n", "\(c.name)-answers.txt")
        try write(CSVExport.make(back), "\(c.name)-export.csv")
        if !back.medicines.medicines.isEmpty {
            try MedicineShare.data(for: back.medicines.medicines, now: Date(timeIntervalSince1970: 1_798_700_000))
                .write(to: folder.appendingPathComponent("\(c.name)-medicines.tinystride"))
        }
    }
    try write(packs.map { reading(PackReader.read($0, year: 2026)) }.joined(separator: "\n") + "\n", "packs-answers.txt")
    try await withThrowingTaskGroup(of: (Int, String).self) { group in
        for (i, s) in stories.enumerated() {
            group.addTask {
                let root = FileManager.default.temporaryDirectory.appendingPathComponent("story-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: root) }
                let lines = SyncScenario.make(seed: s.seed, lines: s.lines, phones: s.phones, rough: s.rough)
                try await act(Array(lines.enumerated()).map { ($0.offset, $0.element) }, in: root)
                return (i, "story \(s.phones)\n" + lines.joined(separator: "\n") + "\nends\n" + (try show(root)).joined(separator: "\n") + "\n")
            }
        }
        var out: [Int: String] = [:]
        for try await (i, text) in group { out[i] = text }
        try write(out.keys.sorted().map { out[$0]! }.joined(), "sync-stories.txt")
    }
    print("made \(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted())")

case "check":
    var bad = 0
    for c in cases {
        let raw = try Data(contentsOf: folder.appendingPathComponent("\(c.name)-backup.json"))
        let mine = answers(try Backup.read(raw), today: c.today, hour: c.hour)
        let theirs = try String(contentsOf: folder.appendingPathComponent("\(c.name)-answers.txt"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
        for (i, line) in mine.enumerated() where i >= theirs.count || theirs[i] != line {
            bad += 1
            print("\(c.name) line \(i + 1)\n  iPhone:  \(line)\n  Android: \(i < theirs.count ? theirs[i] : "(none)")")
        }
        if theirs.count != mine.count { bad += 1; print("\(c.name): \(mine.count) lines here, \(theirs.count) there") }
        let share = folder.appendingPathComponent("\(c.name)-medicines.tinystride")
        if let file = try? Data(contentsOf: share) {
            let read = try MedicineShare.read(file, today: c.today, calendar: cal)
            print("\(c.name): opened \(read.count) shared medicines: \(read.map(\.name))")
        }
        print("\(c.name): \(mine.count) lines compared")
    }
    if bad > 0 { print("\(bad) differences"); exit(1) }
    print("The iPhone code reads the Android files and works out the same answers.")
default:
    fatalError("make or check")
}
