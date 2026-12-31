import Foundation
@testable import HabitCore

// A made-up day in the life of a few phones, written as short text lines so the iPhone's and the
// Android code can act out the same story and be compared line by line. android/interop uses this
// file too, and android/core/src/test/kotlin/…/SyncScenario.kt is its twin.
//
//   <phone> <what happens> [details, divided by |]

/// A drive that is a folder, so two programs can share it.
final class FolderDrive: SyncDrive {
    let folder: URL
    init(_ folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    private func remote(_ id: String, _ d: Data) -> SyncRemoteFile {
        SyncRemoteFile(id: id, name: String(id.split(separator: "~")[0]), md5: syncHash(d))
    }
    func list() async throws -> [SyncRemoteFile] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted().map { remote($0, try Data(contentsOf: folder.appendingPathComponent($0))) }
    }
    func read(_ id: String) async throws -> Data {
        guard let d = try? Data(contentsOf: folder.appendingPathComponent(id)) else { throw SyncFailure.notFound }
        return d
    }
    func create(name: String, _ data: Data) async throws -> SyncRemoteFile {
        let id = "\(name)~\(UUID().uuidString.prefix(8))"
        try data.write(to: folder.appendingPathComponent(id))
        return remote(id, data)
    }
    func replace(_ id: String, _ data: Data) async throws -> SyncRemoteFile {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(id).path) else { throw SyncFailure.notFound }
        try data.write(to: folder.appendingPathComponent(id))
        return remote(id, data)
    }
    func delete(_ id: String) async throws {
        do { try FileManager.default.removeItem(at: folder.appendingPathComponent(id)) } catch { throw SyncFailure.notFound }
    }
}

final class ScenarioPhone {
    static let skews: [Double] = [0, 7201, -3598]
    let folder: URL
    let number: Int
    var data: AppData
    var state: SyncState
    /// Seconds since the story began; every line takes ten.
    var step: Int

    struct Extra: Codable { var step: Int; var backup: String? }
    var backup: String?

    init(_ folder: URL, _ number: Int) throws {
        self.folder = folder
        self.number = number
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        data = HabitFileStore(directory: folder).load()
        let saved = try? JSONDecoder().decode(SyncState.self, from: Data(contentsOf: folder.appendingPathComponent("sync.json")))
        state = saved ?? SyncState(account: "a", accountName: "", device: "phone000000\(number)")
        if saved == nil { state.includePrivate = true }
        let extra = try? JSONDecoder().decode(Extra.self, from: Data(contentsOf: folder.appendingPathComponent("extra.json")))
        step = extra?.step ?? 0
        backup = extra?.backup
    }

    func save() throws {
        try HabitFileStore(directory: folder).save(data)
        try JSONEncoder().encode(state).write(to: folder.appendingPathComponent("sync.json"))
        try JSONEncoder().encode(Extra(step: step, backup: backup)).write(to: folder.appendingPathComponent("extra.json"))
    }

    var now: Date { Date(timeIntervalSince1970: 1_798_700_000 + Double(step) * 10 + Self.skews[number]) }

    func habit(_ name: String) -> Habit? {
        if let kind = HabitKind(rawValue: name), kind != .custom { return data.habit(kind) }
        return data.habits.first { $0.kind == .custom && $0.name.hasPrefix(name) }
    }
    func medicine(_ name: String) -> Medicine? { data.medicines.medicines.first { $0.name.hasPrefix(name) } }
    private func edit(_ name: String, _ change: (inout Habit) -> Void) {
        guard let h = habit(name), let i = data.habits.firstIndex(where: { $0.id == h.id }) else { return }
        change(&data.habits[i])
    }

    func act(_ what: String, _ a: [String], step: Int, drive: some SyncDrive) async throws {
        self.step = step
        let known = Set(data.logs.map(\.id))
        switch what {
        case "sync":
            let incoming = try await SyncEngine.fetch(state, drive)
            _ = SyncEngine.join(incoming, state: &state, data: &data, now: now)
            try await SyncEngine.send(&state, drive)
        case "glass": data.logGlassOfWater(day: a[0], source: .app)
        case "undo": if let h = habit(a[0]) { data.undoLast(h.id, day: a[1]) }
        case "tick": if let h = habit(a[0]) { data.toggleTick(h.id, day: a[1]) }
        case "add": if let h = habit(a[0]) { data.log(h.id, value: Double(a[2])!, day: a[1]) }
        case "total": if let h = habit(a[0]) { data.setTotal(h.id, day: a[1], value: Double(a[2])!) }
        case "note": if let h = habit(a[0]) { data.setNote(h.id, day: a[1], note: a[2]) }
        case "goal": edit(a[0]) { $0.goal = Double(a[1])! }
        case "rename": edit(a[0]) { $0.name = a[1] }
        case "enable": edit(a[0]) { $0.enabled = a[1] == "on" }
        case "days": edit(a[0]) { $0.schedule = .on(Set(a[1].split(separator: ",").map { Int($0)! })) }
        case "week": edit(a[0]) { $0.schedule = .perWeek(Int(a[1])!) }
        case "glassML": data.settings.glassML = Double(a[0])!
        case "habit":
            data.settings.proUnlocked = true
            if let h = data.addCustomHabit(name: a[0], icon: "star.fill", color: .teal, input: InputType(rawValue: a[1])!, goal: 10, unit: "x") {
                data.habits[data.habits.firstIndex { $0.id == h.id }!].created = now
            }
        case "delete": if let h = habit(a[0]) { data.deleteHabit(h.id) }
        case "archive": if let h = habit(a[0]) { data.archiveHabit(h.id) }
        case "unarchive": if let h = habit(a[0]) { data.unarchiveHabit(h.id) }
        case "steps": if let h = habit("steps") { data.setSnapshot(h.id, day: a[0], total: Double(a[1])!, at: now) }
        case "medicine":
            data.medicines.medicines.append(Medicine(name: a[0], times: [TimeOfDay(20, 30), TimeOfDay(8)], startDay: "2026-12-01",
                                                     perDose: 0.5, stock: Double(a[1]), created: now))
        case "taken", "skipped":
            if let m = medicine(a[0]) { data.medicines.mark(m.id, day: a[1], slot: TimeOfDay(minutes: Int(a[2])!), as: DoseMark(rawValue: what)!, at: now) }
        case "unmark": if let m = medicine(a[0]) { data.medicines.undo(m.id, day: a[1], slot: TimeOfDay(minutes: Int(a[2])!)) }
        case "refill": if let m = medicine(a[0]) { data.medicines.refill(m.id, adding: Double(a[1])!) }
        case "course":
            if let m = medicine(a[0]) { data.medicines.medicines[data.medicines.medicines.firstIndex { $0.id == m.id }!].courseDays = Int(a[1]) }
        case "deleteMedicine":
            if let m = medicine(a[0]) {
                data.medicines.medicines.removeAll { $0.id == m.id }
                data.medicines.doses.removeAll { $0.medicineID == m.id }
            }
        case "cycle": data.cycle.enabled = a[0] == "on"
        case "period": data.cycle.startPeriod(on: a[0], through: "2027-12-31")
        case "noPeriod": _ = data.cycle.removePeriod(containing: a[0])
        case "cycleDay":
            var e = data.cycle.entry(a[0]) ?? CycleDay(day: a[0])
            e.symptoms = Set(a[1].split(separator: ",").compactMap { CycleSymptom(rawValue: String($0)) })
            e.temperature = Double(a[2])
            e.note = a[3].isEmpty ? nil : a[3]
            data.cycle.set(e)
        case "backup": backup = String(decoding: try Backup.make(data, now: now), as: UTF8.self)
        case "restore":
            if let backup {
                _ = SyncEngine.join(SyncEngine.Incoming(), state: &state, data: &data, now: now)
                data = Backup.restore(try Backup.read(Data(backup.utf8)), over: data)
            }
        case "lose":
            _ = SyncEngine.join(SyncEngine.Incoming(), state: &state, data: &data, now: now)
            data = Defaults.newData()
        case "older": data.syncLink = nil
        default: fatalError("Unknown line: \(what)")
        }
        guard what != "sync", what != "restore", what != "lose" else { return }
        for i in data.logs.indices where !known.contains(data.logs[i].id) { data.logs[i].time = now }
    }

    /// Everything that should be the same on every phone, without the random ids.
    func summary() -> [String] {
        func n(_ d: Double) -> String { String(format: "%.4f", d) }
        let index = DayIndex(data)
        var out: [String] = ["glass \(n(data.settings.glassML)) \(data.settings.waterUnit.rawValue)"]
        for h in data.habits.sorted(by: { ($0.kind.rawValue, $0.name, $0.created) < ($1.kind.rawValue, $1.name, $1.created) }) {
            out.append("habit \(h.kind.rawValue) \(h.name) \(n(h.goal)) \(h.enabled) \(h.archived) \(h.order) \(h.schedule.kind.rawValue) \(h.schedule.weekdays.sorted()) \(h.schedule.timesPerWeek)")
            if h.kind == .steps || h.kind == .sleep { continue }
            for d in Set(data.logs.filter { $0.habitID == h.id && ($0.value > 0 || $0.note != nil) }.map(\.day)).sorted() {
                out.append("  \(d) \(n(index.manualTotal(h.id, d))) \(data.logs.filter { $0.habitID == h.id && $0.day == d && $0.value > 0 }.count) \(data.note(h.id, day: d)?.replacingOccurrences(of: "\n", with: "/") ?? "-")")
            }
        }
        for m in data.medicines.medicines.sorted(by: { ($0.name, $0.created) < ($1.name, $1.created) }) {
            out.append("medicine \(m.name) \(m.times.map(\.minutes)) \(m.stock.map(n) ?? "-") \(m.courseDays.map(String.init) ?? "-") \(m.weekdays.sorted())")
            for d in data.medicines.doses.filter({ $0.medicineID == m.id }).sorted(by: { ($0.day, $0.slot) < ($1.day, $1.slot) }) {
                out.append("  \(d.day) \(d.slot.minutes) \(d.mark.rawValue) \(Int(d.at.timeIntervalSince1970)) \(n(d.stockUsed))")
            }
        }
        out.append("cycle \(data.cycle.enabled)")
        for d in data.cycle.days {
            out.append("  \(d.day) \(d.flow?.rawValue ?? "-") \(d.symptoms.map(\.rawValue).sorted()) \(d.temperature.map(n) ?? "-") \(d.note?.replacingOccurrences(of: "\n", with: "/") ?? "-")")
        }
        return out
    }
}

enum SyncScenario {
    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let x = (state ^ (state >> 33)) &* 0xff51afd7ed558ccd
            return x ^ (x >> 33)
        }
    }

    /// `rough`: also restores backups, loses the saved data and goes back to an older version.
    static func make(seed: Int, lines: Int, phones: Int, rough: Bool) -> [String] {
        var r = Random(state: UInt64(seed) &* 7919 &+ 17)
        func pick<T>(_ l: [T]) -> T { l[Int(r.next() % UInt64(l.count))] }
        let days = ["2026-11-29", "2026-12-30", "2026-12-31", "2027-01-01"]
        let names = ["Read", "Yoga", "Walk the dog", "Café, \"late\""]
        let meds = ["Dolo", "Pan"]
        let slots = ["480", "1230"]
        var out: [String] = (0..<phones).map { "\($0) sync" }
        var made: Set<String> = []
        for _ in 0..<lines {
            let p = Int(r.next() % UInt64(phones))
            let day = pick(days), any = pick(names + ["water", "exercise"])
            let line: String
            switch r.next() % (rough ? 34 : 31) {
            case 0...4: line = "sync"
            case 5...7: line = "glass \(day)"
            case 8: line = "undo water|\(day)"
            case 9: line = "undo \(any)|\(day)"
            case 10...12: line = "tick \(pick(["exercise", "Yoga", "Walk the dog"]))|\(day)"
            case 13: line = "add \(pick(["Read", "water"]))|\(day)|\(pick(["1", "2.5", "250"]))"
            case 14: line = "total \(pick(["Read", "Café, \"late\""]))|\(day)|\(pick(["0", "5", "12", "20"]))"
            case 15, 16: line = "note \(any)|\(day)|\(pick(["", "good", "slow day", "knee, \"left\"", "रोज़ 5 km"]))"
            case 17: line = "goal \(any)|\(pick(["3", "8", "2500"]))"
            case 18: line = pick(["enable \(any)|off", "enable \(any)|on", "days \(any)|2,4,6", "week \(any)|3"])
            case 19: line = pick(["glassML 300", "glassML 250", "steps \(day)|\(pick(["100", "9000"]))"])
            case 20, 21:
                let n = pick(names)
                // Each name is made once, so a line means the same habit on every phone.
                guard made.insert(n).inserted else { continue }
                line = "habit \(n)|\(n == "Read" || n.hasPrefix("Caf") ? "count" : "tick")"
            case 22: line = pick(["archive \(pick(names))", "unarchive \(pick(names))", "delete \(pick(names))", "rename \(pick(names.filter { $0 != any }))|X"]).replacingOccurrences(of: "|X", with: "|Read 2")
            case 23:
                let m = pick(meds)
                guard made.insert(m).inserted else { continue }
                line = "medicine \(m)|\(pick(["10", "0.5", "none"]))"
            case 24, 25: line = "\(pick(["taken", "taken", "skipped"])) \(pick(meds))|\(day)|\(pick(slots))"
            case 26: line = "unmark \(pick(meds))|\(day)|\(pick(slots))"
            case 27: line = pick(["refill \(pick(meds))|10", "course \(pick(meds))|7", "course \(pick(meds))|none", "deleteMedicine \(pick(meds))"])
            case 28: line = pick(["cycle on", "cycle off", "period \(day)", "noPeriod \(day)"])
            case 29, 30: line = "cycleDay \(day)|\(pick(["", "tired", "acne,tired"]))|\(pick(["", "36.55"]))|\(pick(["", "heavy", "fine"]))"
            case 31: line = "backup"
            case 32: line = "restore"
            default: line = pick(["lose", "older"])
            }
            if line.hasPrefix("rename") && made.contains("Read 2") { continue }
            out.append("\(p) \(line)")
        }
        for _ in 0..<2 { out += (0..<phones).map { "\($0) sync" } }
        return out
    }

    static func parse(_ line: String) -> (phone: Int, what: String, details: [String]) {
        let p = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        return (Int(p[0])!, p[1], p.count > 2 ? p[2].components(separatedBy: "|") : [])
    }
}
