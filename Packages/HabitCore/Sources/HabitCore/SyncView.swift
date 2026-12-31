import Foundation

/// What one phone's saved data (or the record) says, flattened to the record's keys.
/// Comparing the two shows what changed on this phone; writing the difference back brings in
/// what changed on the others.
public struct SyncView: Equatable, Sendable {
    /// Habits of the person's own ("h/ID"), log entries and medicines.
    var items: [String: SyncValue] = [:]
    /// The note's text by "n/DAY/HABIT" or "p/z/DAY".
    var notes: [String: String] = [:]
    var fields: [String: SyncValue] = [:]
    /// Fields this phone has nothing to say about, such as a period day read from Apple Health.
    var held: Set<String> = []

    /// `AppData.syncLink` after a backup is restored on a phone that syncs.
    public static let restored = "restored"

    /// Built-in habits are the same habit on every phone, whatever their ids.
    static let builtIns: [HabitKind] = [.steps, .exercise, .water, .sleep]

    static func habitKey(_ h: Habit) -> String? {
        h.kind == .custom ? h.id.uuidString : builtIns.contains(h.kind) ? h.kind.rawValue : nil
    }

    /// Steps and sleep are counted by each phone, so their numbers never leave it.
    static func syncsLogs(_ habitKey: String) -> Bool {
        habitKey != HabitKind.steps.rawValue && habitKey != HabitKind.sleep.rawValue
    }

    static func number(_ d: Date) -> SyncValue { .number(d.timeIntervalSince1970.rounded(.down)) }
    static func date(_ v: SyncValue?) -> Date? { v?.double.map { Date(timeIntervalSince1970: $0) } }

    // MARK: - From the saved data

    init() {}

    init(_ data: AppData, includePrivate: Bool) {
        var keys: [UUID: String] = [:]
        for h in data.habits {
            guard let k = Self.habitKey(h), keys[h.id] == nil else { continue }
            keys[h.id] = k
            let base = "h/\(k)/"
            fields[base + "goal"] = .number(h.goal)
            fields[base + "order"] = .number(Double(h.order))
            fields[base + "enabled"] = .bool(h.enabled)
            fields[base + "schedule"] = Self.value(h.schedule)
            if h.kind == .custom {
                items["h/\(k)"] = .null
                fields[base + "name"] = .string(h.name)
                fields[base + "icon"] = .string(h.icon)
                fields[base + "color"] = .string(h.color)
                fields[base + "unit"] = .string(h.unit)
                fields[base + "input"] = .string(h.input.rawValue)
                fields[base + "archived"] = .bool(h.archived)
                fields[base + "created"] = Self.number(h.created)
            }
        }
        fields["s/waterUnit"] = .string(data.settings.waterUnit.rawValue)
        fields["s/glassML"] = .number(data.settings.glassML)

        for e in data.logs {
            guard let k = keys[e.habitID] else { continue }
            if let note = e.note { notes["n/\(e.day)/\(k)"] = note }   // the last one is the day's note
            guard e.value > 0, e.source != .health, Self.syncsLogs(k) else { continue }
            var o: [String: SyncValue] = ["h": .string(k), "v": .number(e.value), "t": Self.number(e.time),
                                          "s": .string(e.source.rawValue)]
            if e.isTotal == true { o["x"] = .bool(true) }
            items["l/\(e.day)/\(e.id.uuidString)"] = .object(o)
        }
        if includePrivate {
            add(data.medicines)
            add(data.cycle)
        }
    }

    private mutating func add(_ meds: MedicineData) {
        var used: [UUID: Double] = [:]
        let known = Set(meds.medicines.map(\.id))
        for d in meds.doses where known.contains(d.medicineID) {
            used[d.medicineID, default: 0] += d.stockUsed
            fields["p/x/\(d.day)/\(d.medicineID.uuidString)/\(d.slot.minutes)"] = .object([
                "m": .string(d.mark.rawValue), "t": Self.number(d.at), "s": .string(d.source.rawValue),
                "u": .number(d.stockUsed)])
        }
        for m in meds.medicines {
            let id = m.id.uuidString, base = "p/m/\(id)/"
            items["p/m/\(id)"] = .null
            fields[base + "name"] = .string(m.name)
            fields[base + "times"] = .list(m.times.map { .number(Double($0.minutes)) })
            fields[base + "weekdays"] = Self.value(m.weekdays)
            fields[base + "startDay"] = .string(m.startDay)
            fields[base + "perDose"] = .number(m.perDose)
            fields[base + "unit"] = .string(m.unit)
            // The stock before any marked dose. Marking a dose doesn't change it, so doses marked
            // on two phones both come off, and a refill or a corrected count is one change.
            fields[base + "stock"] = m.stock.map { .number(Self.tidy($0 + (used[m.id] ?? 0))) } ?? .null
            fields[base + "warnDaysLeft"] = .number(Double(m.warnDaysLeft))
            fields[base + "hideName"] = .bool(m.hideName)
            fields[base + "followUp"] = .number(Double(m.followUpMinutes))
            fields[base + "archived"] = .bool(m.archived)
            fields[base + "created"] = Self.number(m.created)
            fields[base + "expiry"] = .string(m.expiry)
            fields[base + "courseDays"] = m.courseDays.map { .number(Double($0)) } ?? .null
        }
    }

    private mutating func add(_ cycle: CycleData) {
        fields["p/c/enabled"] = .bool(cycle.enabled)
        fields["p/c/cycleLength"] = .number(Double(cycle.typicalCycleLength))
        fields["p/c/periodLength"] = .number(Double(cycle.typicalPeriodLength))
        fields["p/c/fertileWindow"] = .bool(cycle.showFertileWindow)
        fields["p/c/locked"] = .bool(cycle.requireFaceID)
        for d in cycle.days {
            let base = "p/y/\(d.day)/"
            if let flow = d.flow {
                if d.source == .health { held.insert(base + "flow") } else { fields[base + "flow"] = .string(flow.rawValue) }
            }
            if !d.symptoms.isEmpty { fields[base + "symptoms"] = .list(d.symptoms.map(\.rawValue).sorted().map { .string($0) }) }
            if let test = d.lhTest { fields[base + "lhTest"] = .string(test.rawValue) }
            if let temp = d.temperature { fields[base + "temperature"] = .number(temp) }
            if let note = d.note, !note.isEmpty { notes["p/z/\(d.day)"] = note }
        }
    }

    static func tidy(_ x: Double) -> Double { (x * 10_000).rounded() / 10_000 }

    private static func value(_ days: Set<Int>) -> SyncValue { .list(days.sorted().map { .number(Double($0)) }) }

    static func value(_ s: HabitSchedule) -> SyncValue {
        .object(["kind": .string(s.kind.rawValue), "weekdays": value(s.weekdays), "times": .number(Double(s.timesPerWeek))])
    }

    static func weekdays(_ v: SyncValue?) -> Set<Int>? { v?.items.map { Set($0.compactMap(\.int)) } }

    static func schedule(_ v: SyncValue?) -> HabitSchedule? {
        guard let v, let kind = v["kind"]?.text.flatMap(HabitSchedule.Kind.init(rawValue:)),
              let days = weekdays(v["weekdays"]), let times = v["times"]?.int else { return nil }
        return HabitSchedule(kind: kind, weekdays: days, timesPerWeek: times)
    }

    /// What a field holds on a phone where nobody has chosen anything yet.
    static let unchosen: [String: SyncValue] = {
        let view = SyncView(Defaults.newData(), includePrivate: true)
        return view.fields
    }()

    // MARK: - From the record

    /// What the saved data should say. Leaves out anything this version of the app can't show
    /// (from a newer version on the other phone); that stays in the record untouched.
    init(_ record: SyncRecord, includePrivate: Bool) {
        func field(_ k: String) -> SyncValue? { record.fields[k]?.v }

        var isTick: [String: Bool] = Dictionary(uniqueKeysWithValues: Self.builtIns.map { ($0.rawValue, $0 == .exercise) })
        var meds: Set<String> = []
        for (k, item) in record.items where item.isThere {
            if k.hasPrefix("h/") {
                let id = String(k.dropFirst(2))
                guard UUID(uuidString: id) != nil, let input = field(k + "/input")?.text.flatMap(InputType.init(rawValue:)),
                      field(k + "/name")?.text != nil, field(k + "/goal")?.double != nil else { continue }
                items[k] = .null
                isTick[id] = input == .tick
            } else if includePrivate, k.hasPrefix("p/m/") {
                let id = String(k.dropFirst(4))
                guard UUID(uuidString: id) != nil, field(k + "/name")?.text != nil, field(k + "/startDay")?.text != nil,
                      field(k + "/times")?.items != nil else { continue }
                items[k] = .null
                meds.insert(id)
            }
        }

        for (k, f) in record.fields {
            let p = k.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            switch p[0] {
            case "h" where p.count == 3 && isTick[p[1]] != nil && Self.isKnown(habitField: p[2], f.v, builtIn: UUID(uuidString: p[1]) == nil):
                fields[k] = f.v
            case "s" where (k == "s/waterUnit" && WaterUnit(rawValue: f.v.text ?? "") != nil) || (k == "s/glassML" && (f.v.double ?? 0) > 0):
                fields[k] = f.v
            case "p" where includePrivate && p.count >= 3 && Self.isKnown(privateField: p, f.v, meds: meds):
                fields[k] = f.v
            default: break
            }
        }

        // Notes: two written at the same time on two phones are both shown, in the order of their ids.
        var texts: [String: [(id: String, text: String)]] = [:]
        var groups: [String: [(key: String, value: SyncValue)]] = [:]
        for (k, item) in record.items where item.isThere {
            let isNote = k.hasPrefix("n/"), isCycleNote = includePrivate && k.hasPrefix("p/z/")
            if isNote || isCycleNote, let text = item.v?.text, let cut = k.lastIndex(of: "/") {
                let group = String(k[..<cut])
                if isNote, isTick[String(group.dropFirst(13))] == nil { continue }
                texts[group, default: []].append((String(k[k.index(after: cut)...]), text))
            } else if k.hasPrefix("l/"), let v = item.v, let h = v["h"]?.text, isTick[h] != nil, Self.syncsLogs(h),
                      (v["v"]?.double ?? 0) > 0, v["t"]?.double != nil, let day = Self.day(ofLog: k) {
                groups["\(day)/\(h)", default: []].append((k, v))
            }
        }
        for (group, list) in texts {
            notes[group] = list.sorted { $0.id < $1.id }.map(\.text).joined(separator: "\n")
        }
        for (group, list) in groups {
            let tick = isTick[String(group.dropFirst(11))] ?? false
            for (k, v) in Self.shown(list, isTick: tick) { items[k] = v }
        }
    }

    static func day(ofLog key: String) -> String? {
        let p = key.split(separator: "/", omittingEmptySubsequences: false)
        return p.count == 3 && p[1].count == 10 && UUID(uuidString: String(p[2])) != nil ? String(p[1]) : nil
    }

    /// The entries of one habit on one day that count. Glasses and pages add up. A tick is one
    /// tick, also when both phones made it, and of two typed totals the newer one counts.
    static func shown(_ list: [(key: String, value: SyncValue)], isTick: Bool) -> [(key: String, value: SyncValue)] {
        func newest(_ l: [(key: String, value: SyncValue)]) -> (key: String, value: SyncValue)? {
            l.max { ($0.value["t"]?.double ?? 0, $0.key) < ($1.value["t"]?.double ?? 0, $1.key) }
        }
        if isTick { return newest(list).map { [$0] } ?? [] }
        let totals = list.filter { $0.value["x"]?.flag == true }
        guard totals.count > 1, let keep = newest(totals) else { return list }
        return list.filter { $0.value["x"]?.flag != true || $0.key == keep.key }
    }

    private static func isKnown(habitField f: String, _ v: SyncValue, builtIn: Bool) -> Bool {
        switch f {
        case "goal": return (v.double ?? -1) >= 0
        case "order": return v.int != nil
        case "enabled": return v.flag != nil
        case "schedule": return schedule(v) != nil
        case "name", "icon", "color", "unit": return !builtIn && v.text != nil
        case "input": return !builtIn && InputType(rawValue: v.text ?? "") != nil
        case "archived": return !builtIn && v.flag != nil
        case "created": return !builtIn && v.double != nil
        default: return false
        }
    }

    private static func isKnown(privateField p: [String], _ v: SyncValue, meds: Set<String>) -> Bool {
        switch p[1] {
        case "m":
            guard p.count == 4, meds.contains(p[2]) else { return false }
            switch p[3] {
            case "name", "startDay", "unit", "expiry": return v.text != nil
            case "times": return v.items?.allSatisfy { (0..<1440).contains($0.int ?? -1) } ?? false
            case "weekdays": return weekdays(v) != nil
            case "perDose", "created": return v.double != nil
            case "warnDaysLeft", "followUp": return v.int != nil
            case "hideName", "archived": return v.flag != nil
            case "stock": return v == .null || v.double != nil
            case "courseDays": return v == .null || (v.int ?? 0) > 0
            default: return false
            }
        case "x":
            guard p.count == 5, meds.contains(p[3]), (0..<1440).contains(Int(p[4]) ?? -1) else { return false }
            return v["m"]?.text.flatMap(DoseMark.init(rawValue:)) != nil && v["t"]?.double != nil   // not marked: left out
        case "c":
            switch p[2] {
            case "enabled", "fertileWindow", "locked": return p.count == 3 && v.flag != nil
            case "cycleLength", "periodLength": return p.count == 3 && (v.int ?? 0) > 0
            default: return false
            }
        case "y":
            guard p.count == 4 else { return false }
            switch p[3] {
            case "flow": return Flow(rawValue: v.text ?? "") != nil
            case "symptoms": return !(v.items ?? []).isEmpty && v.items!.allSatisfy { CycleSymptom(rawValue: $0.text ?? "") != nil }
            case "lhTest": return LHTest(rawValue: v.text ?? "") != nil
            case "temperature": return v.double != nil
            default: return false
            }
        default: return false
        }
    }
}

// MARK: - What changed on this phone

public enum SyncJoin {
    /// How the saved data relates to the record.
    public enum Mode: Sendable {
        /// The data grew out of the record: whatever is missing was removed here.
        case following
        /// The first time, or data that lost its link: nothing here says something was removed.
        case first
        /// A backup was restored on purpose: like `first`, but what it holds wins and comes back.
        case restored
    }

    /// Writes what changed in `data` into the record. `isNew`: this phone never synced before.
    /// `data` itself only changes when two phones
    /// turn out to have the same habit or medicine under different ids.
    public static func take(_ data: inout AppData, into record: inout SyncRecord, mode: Mode, includePrivate: Bool,
                            onlyPrivate: Bool = false, isNew: Bool = false, clock: inout SyncClock, device: String, now: Date) {
        if mode != .following { adopt(&data, from: record, habits: !onlyPrivate, medicines: includePrivate) }
        func covers(_ key: String) -> Bool { !onlyPrivate || key.hasPrefix("p/") }
        let here = SyncView(data, includePrivate: includePrivate)
        let there = SyncView(record, includePrivate: includePrivate)

        // Entries, by habit and day.
        var recordDays: [String: [String]] = [:]
        for (k, i) in record.items where i.isThere && k.hasPrefix("l/") {
            if let day = SyncView.day(ofLog: k), let h = i.v?["h"]?.text { recordDays["\(day)/\(h)", default: []].append(k) }
        }
        func group(_ key: String, _ v: SyncValue?) -> String? {
            SyncView.day(ofLog: key).flatMap { d in v?["h"]?.text.map { "\(d)/\($0)" } }
        }

        switch mode {
        case .following:
            for (k, v) in here.items where covers(k) && there.items[k] == nil { record.add(k, v == .null ? nil : v) }
            var emptied: Set<String> = []
            for (k, v) in there.items where covers(k) && here.items[k] == nil {
                record.remove(k)
                if let g = group(k, v) { emptied.insert(g) }
            }
            // An entry the other phone made for the same tick, or an older typed total, isn't shown
            // here. Unticking or changing the day takes those away too, or they would come back.
            for g in emptied {
                for k in recordDays[g] ?? [] where here.items[k] == nil && there.items[k] == nil { record.remove(k) }
            }
        case .first, .restored:
            var hereDays: [String: [(String, SyncValue)]] = [:]
            for (k, v) in here.items where covers(k) {
                if let g = group(k, v) { hereDays[g, default: []].append((k, v)); continue }
                if record.items[k] == nil || mode == .restored { record.add(k) }
            }
            for (g, list) in hereDays {
                let theirs = recordDays[g] ?? []
                let mine = Set(list.map(\.0))
                let others = theirs.filter { !mine.contains($0) }
                // A new phone whose day reads the same as on the others, say because both were ticked
                // by hand or filled from an exported file: it counts once.
                if isNew, !others.isEmpty, others.count == theirs.count {
                    let a = list.reduce(0) { $0 + ($1.1["v"]?.double ?? 0) }
                    let b = theirs.reduce(0) { $0 + (record.items[$1]?.v?["v"]?.double ?? 0) }
                    if abs(a - b) < 0.000_1 { continue }
                }
                for (k, v) in list {
                    // Removed since the backup and written again: the newer entries stay.
                    if record.items[k] == nil || (mode == .restored && others.isEmpty) { record.add(k, v) }
                }
            }
        }

        // Notes.
        var alive: [String: [String]] = [:]
        for (k, i) in record.items where i.isThere && (k.hasPrefix("n/") || k.hasPrefix("p/z/")) {
            if let cut = k.lastIndex(of: "/") { alive[String(k[..<cut]), default: []].append(k) }
        }
        for g in Set(here.notes.keys).union(there.notes.keys) where covers(g) && here.notes[g] != there.notes[g] {
            let text = here.notes[g]
            let key = text.map { "\(g)/\(syncHash($0.utf8))" }
            switch mode {
            case .following:
                for k in alive[g] ?? [] where k != key { record.remove(k) }
                if let key, let text { record.add(key, .string(text)) }
            case .first:
                // Two different notes on one day are both kept.
                if let key, let text, record.items[key] == nil { record.add(key, .string(text)) }
            case .restored:
                if let key, let text { record.add(key, .string(text)) }
            }
        }

        // Settings and marks.
        func choose(_ k: String, _ v: SyncValue) {
            record.fields[k] = SyncField(t: clock.next(now, device: device), v: v)
        }
        for (k, v) in here.fields.sorted(by: { $0.key < $1.key }) where covers(k) && there.fields[k] != v {
            switch mode {
            case .following, .restored:
                // A number a fresh install fills in isn't the person's choice.
                if there.fields[k] == nil, record.fields[k] == nil, SyncView.unchosen[k] == v {
                    record.fields[k] = SyncField(t: SyncClock.unchosen(device), v: v)
                } else if mode == .restored, k.hasPrefix("p/x/") || k.hasSuffix("/stock"), record.fields[k].map({ $0.v != .null }) ?? false {
                    continue   // a dose marked again since the backup, and the stock that goes with the doses
                } else {
                    choose(k, v)
                }
            case .first:
                let theirs = record.fields[k]
                if SyncView.unchosen[k] == v {
                    if theirs == nil { record.fields[k] = SyncField(t: SyncClock.unchosen(device), v: v) }
                } else if theirs.map({ SyncClock.isUnchosen($0.t) }) ?? true {
                    choose(k, v)
                }
            }
        }
        if mode == .following {
            for k in there.fields.keys.sorted() where covers(k) && here.fields[k] == nil && !here.held.contains(k) {
                let p = k.split(separator: "/")
                // Only a dose's mark and a cycle day's answers can be taken back; the settings of a
                // deleted habit or medicine go with it.
                if (p[1] == "x" && here.items["p/m/\(p[3])"] != nil) || (p[0] == "p" && p[1] == "y") { choose(k, .null) }
            }
        }
    }

    /// Before two phones are joined, the same habit or medicine added on both by hand becomes one,
    /// under the id that is already synced, so its history is joined and nothing shows twice.
    private static func adopt(_ data: inout AppData, from record: SyncRecord, habits: Bool, medicines: Bool) {
        let there = SyncView(record, includePrivate: medicines)
        func same(_ a: String, _ b: String?) -> Bool {
            guard let b else { return false }
            func plain(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            return plain(a) == plain(b)
        }
        let localHabits = Set(data.habits.map { $0.id.uuidString })
        var free = there.items.keys.filter { $0.hasPrefix("h/") && !localHabits.contains(String($0.dropFirst(2))) }.sorted()
        for h in data.habits where habits && h.kind == .custom && record.items["h/\(h.id.uuidString)"] == nil {
            guard let i = free.firstIndex(where: { k in
                same(h.name, there.fields[k + "/name"]?.text) && same(h.unit, there.fields[k + "/unit"]?.text)
                    && there.fields[k + "/input"]?.text == h.input.rawValue
            }), let id = UUID(uuidString: String(free[i].dropFirst(2))) else { continue }
            free.remove(at: i)
            data.renameHabit(h.id, to: id)
        }
        guard medicines else { return }
        let localMeds = Set(data.medicines.medicines.map { $0.id.uuidString })
        var meds = there.items.keys.filter { $0.hasPrefix("p/m/") && !localMeds.contains(String($0.dropFirst(4))) }.sorted()
        let here = SyncView(data, includePrivate: true)
        for m in data.medicines.medicines where record.items["p/m/\(m.id.uuidString)"] == nil {
            let mine = "p/m/\(m.id.uuidString)/"
            guard let i = meds.firstIndex(where: { k in
                same(m.name, there.fields[k + "/name"]?.text) && ["unit", "perDose", "times", "weekdays"].allSatisfy {
                    here.fields[mine + $0] == there.fields["\(k)/\($0)"]
                }
            }), let id = UUID(uuidString: String(meds[i].dropFirst(4))) else { continue }
            meds.remove(at: i)
            data.renameMedicine(m.id, to: id)
        }
    }
}

extension AppData {
    /// Gives a habit another id, everywhere it's used.
    mutating func renameHabit(_ old: UUID, to new: UUID) {
        for i in habits.indices where habits[i].id == old { habits[i].id = new }
        for i in logs.indices where logs[i].habitID == old { logs[i].habitID = new }
        for i in snapshots.indices where snapshots[i].habitID == old { snapshots[i].habitID = new }
        for i in reminders.indices where reminders[i].habitID == old { reminders[i].habitID = new }
        for i in timers.indices where timers[i].habitID == old { timers[i].habitID = new }
        if buddy.sharedHabits.remove(old) != nil { buddy.sharedHabits.insert(new) }
    }

    mutating func renameMedicine(_ old: UUID, to new: UUID) {
        for i in medicines.medicines.indices where medicines.medicines[i].id == old { medicines.medicines[i].id = new }
        for i in medicines.doses.indices where medicines.doses[i].medicineID == old { medicines.doses[i].medicineID = new }
    }
}

// MARK: - Bringing in what changed on the others

public extension SyncJoin {
    /// Makes the saved data say what the record says. Touches only what differs, so everything
    /// that belongs to this phone (steps, reminders, buddy, Pro) stays as it is.
    /// Returns the days whose period flow changed.
    @discardableResult
    static func bring(_ record: SyncRecord, into data: inout AppData, includePrivate: Bool, onlyPrivate: Bool = false) -> [String] {
        let there = SyncView(record, includePrivate: includePrivate)
        let here = SyncView(data, includePrivate: includePrivate)
        if !onlyPrivate { bringHabits(there, here, &data) }
        guard includePrivate else { return [] }
        bringMedicines(there, here, &data)
        return bringCycle(there, here, &data)
    }

    private static func bringHabits(_ there: SyncView, _ here: SyncView, _ data: inout AppData) {
        var changed = false
        for k in here.items.keys where k.hasPrefix("h/") && there.items[k] == nil {
            if let id = UUID(uuidString: String(k.dropFirst(2))) { data.deleteHabit(id); data.buddy.sharedHabits.remove(id) }
        }
        for k in there.items.keys where k.hasPrefix("h/") && here.items[k] == nil {
            guard let id = UUID(uuidString: String(k.dropFirst(2))),
                  let input = there.fields[k + "/input"]?.text.flatMap(InputType.init(rawValue:)) else { continue }
            data.habits.append(Habit(id: id, kind: .custom, name: "", icon: "star.fill", color: HabitColor.purple.rawValue,
                                     goal: 1, unit: "", input: input, order: 0, created: Date(timeIntervalSince1970: 0)))
            changed = true
        }
        for i in data.habits.indices {
            guard let key = SyncView.habitKey(data.habits[i]) else { continue }
            let isNew = data.habits[i].kind == .custom && here.items["h/\(key)"] == nil
            func field(_ f: String) -> SyncValue? {
                let k = "h/\(key)/\(f)"
                guard let v = there.fields[k], isNew || here.fields[k] != v else { return nil }
                return v
            }
            var h = data.habits[i]
            if let v = field("goal")?.double { h.goal = v }
            if let v = field("order")?.int { h.order = v; changed = true }
            if let v = field("enabled")?.flag { h.enabled = v }
            if let v = SyncView.schedule(field("schedule")) { h.schedule = v }
            if h.kind == .custom {
                if let v = field("name")?.text { h.name = v }
                if let v = field("icon")?.text { h.icon = v }
                if let v = field("color")?.text { h.color = v }
                if let v = field("unit")?.text { h.unit = v }
                if let v = field("input")?.text.flatMap(InputType.init(rawValue:)) { h.input = v }
                if let v = SyncView.date(field("created")) { h.created = v }
                if let v = field("archived")?.flag {
                    h.archived = v
                    if v { for j in data.reminders.indices where data.reminders[j].habitID == h.id { data.reminders[j].isOn = false } }
                }
            }
            data.habits[i] = h
        }
        if changed {
            // Both phones list habits with the same place in the same order.
            data.habits = data.habits.map { ($0, SyncView.habitKey($0) ?? "") }
                .sorted { ($0.0.order, $0.1) < ($1.0.order, $1.1) }.map(\.0)
        }
        if let v = there.fields["s/waterUnit"]?.text.flatMap(WaterUnit.init(rawValue:)) { data.settings.waterUnit = v }
        if let v = there.fields["s/glassML"]?.double { data.settings.glassML = v }

        // Entries.
        var ids: [String: UUID] = [:]
        for h in data.habits { if let k = SyncView.habitKey(h) { ids[k] = h.id } }
        let gone = Set(here.items.keys.filter { $0.hasPrefix("l/") && there.items[$0] == nil })
        if !gone.isEmpty { data.logs.removeAll { gone.contains("l/\($0.day)/\($0.id.uuidString)") } }
        var added = false
        for (k, v) in there.items where here.items[k] == nil && k.hasPrefix("l/") {
            guard let day = SyncView.day(ofLog: k), let id = UUID(uuidString: String(k.dropFirst(13))),
                  let habit = v["h"]?.text.flatMap({ ids[$0] }), let value = v["v"]?.double, let time = SyncView.date(v["t"]) else { continue }
            data.logs.append(LogEntry(id: id, habitID: habit, day: day, value: value, time: time,
                                      source: v["s"]?.text.flatMap(LogSource.init(rawValue:)) ?? .app,
                                      isTotal: v["x"]?.flag == true ? true : nil))
            added = true
        }
        if added {
            // In the order they were logged, so Undo takes back the newest.
            data.logs = data.logs.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
        }

        // Notes, after the entries they hang on have come and gone.
        let now = SyncView(data, includePrivate: false).notes
        var wrong: [String: String?] = [:]
        for g in Set(now.keys).union(there.notes.keys) where now[g] != there.notes[g] { wrong[g] = .some(there.notes[g]) }
        if !wrong.isEmpty {
            var last: [String: Int] = [:]
            let keys = Dictionary(uniqueKeysWithValues: ids.map { ($0.value, $0.key) })
            func group(_ e: LogEntry) -> String? { keys[e.habitID].map { "n/\(e.day)/\($0)" } }
            for i in data.logs.indices {
                guard let g = group(data.logs[i]), wrong[g] != nil else { continue }
                data.logs[i].note = nil
                last[g] = i
            }
            for (g, text) in wrong {
                guard let text else { continue }
                if let i = last[g] { data.logs[i].note = text } else if let habit = ids[String(g.dropFirst(13))] {
                    data.logs.append(LogEntry(habitID: habit, day: String(g.dropFirst(2).prefix(10)), value: 0, note: text))
                }
            }
            data.logs.removeAll { $0.value == 0 && $0.note == nil && (group($0).map { wrong[$0] != nil } ?? false) }
        }
        Defaults.ensureBuiltIns(&data)
    }

    private static func bringMedicines(_ there: SyncView, _ here: SyncView, _ data: inout AppData) {
        for k in here.items.keys where k.hasPrefix("p/m/") && there.items[k] == nil {
            guard let id = UUID(uuidString: String(k.dropFirst(4))) else { continue }
            data.medicines.medicines.removeAll { $0.id == id }
            data.medicines.doses.removeAll { $0.medicineID == id }
        }
        var added = false
        for k in there.items.keys where k.hasPrefix("p/m/") && here.items[k] == nil {
            guard let id = UUID(uuidString: String(k.dropFirst(4))) else { continue }
            // Reminders belong to each phone, so a dose isn't rung for on both.
            data.medicines.medicines.append(Medicine(id: id, name: "", times: [], startDay: "", remind: false,
                                                     created: Date(timeIntervalSince1970: 0)))
            added = true
        }
        // Dose marks.
        var gone: Set<String> = []
        for (k, v) in here.fields where k.hasPrefix("p/x/") && there.fields[k] != v { gone.insert(k) }
        if !gone.isEmpty {
            data.medicines.doses.removeAll { gone.contains("p/x/\($0.day)/\($0.medicineID.uuidString)/\($0.slot.minutes)") }
        }
        for (k, v) in there.fields.sorted(by: { $0.key < $1.key }) where k.hasPrefix("p/x/") && here.fields[k] != v {
            let p = k.split(separator: "/").map(String.init)
            guard let med = UUID(uuidString: p[3]), let minutes = Int(p[4]), let at = SyncView.date(v["t"]),
                  let mark = v["m"]?.text.flatMap(DoseMark.init(rawValue:)) else { continue }
            data.medicines.doses.append(DoseLog(medicineID: med, day: p[2], slot: TimeOfDay(minutes: minutes), mark: mark, at: at,
                                                source: v["s"]?.text.flatMap(LogSource.init(rawValue:)) ?? .app,
                                                stockUsed: v["u"]?.double ?? 0))
        }
        // Settings, then the stock from the doses that are marked now.
        var used: [UUID: Double] = [:]
        for d in data.medicines.doses { used[d.medicineID, default: 0] += d.stockUsed }
        for i in data.medicines.medicines.indices {
            var m = data.medicines.medicines[i]
            let base = "p/m/\(m.id.uuidString)/"
            func field(_ f: String) -> SyncValue? {
                guard let v = there.fields[base + f], here.fields[base + f] != v else { return nil }
                return v
            }
            if let v = field("name")?.text { m.name = v }
            if let v = field("times")?.items { m.times = v.compactMap(\.int).map { TimeOfDay(minutes: $0) }.sorted() }
            if let v = SyncView.weekdays(field("weekdays")) { m.weekdays = v }
            if let v = field("startDay")?.text { m.startDay = v }
            if let v = field("perDose")?.double { m.perDose = v }
            if let v = field("unit")?.text { m.unit = v }
            if let v = field("warnDaysLeft")?.int { m.warnDaysLeft = v }
            if let v = field("hideName")?.flag { m.hideName = v }
            if let v = field("followUp")?.int { m.followUpMinutes = v }
            if let v = field("archived")?.flag { m.archived = v }
            if let v = SyncView.date(field("created")) { m.created = v }
            if let v = field("expiry")?.text { m.expiry = v }
            if let v = field("courseDays") { m.courseDays = v.int }
            if let v = there.fields[base + "stock"] { m.stock = v.double.map { SyncView.tidy($0 - (used[m.id] ?? 0)) } }
            data.medicines.medicines[i] = m
        }
        if added {
            data.medicines.medicines.sort { ($0.created, $0.id.uuidString) < ($1.created, $1.id.uuidString) }
        }
    }

    private static func bringCycle(_ there: SyncView, _ here: SyncView, _ data: inout AppData) -> [String] {
        if let v = there.fields["p/c/enabled"]?.flag { data.cycle.enabled = v }
        if let v = there.fields["p/c/cycleLength"]?.int { data.cycle.typicalCycleLength = v }
        if let v = there.fields["p/c/periodLength"]?.int { data.cycle.typicalPeriodLength = v }
        if let v = there.fields["p/c/fertileWindow"]?.flag { data.cycle.showFertileWindow = v }
        if let v = there.fields["p/c/locked"]?.flag { data.cycle.requireFaceID = v }

        var days: Set<String> = []
        for k in Set(here.fields.keys).union(there.fields.keys) where k.hasPrefix("p/y/") && here.fields[k] != there.fields[k] {
            // A day Apple Health filled in stays as it is unless the other phone logged that day itself.
            if there.fields[k] == nil, here.held.contains(k) { continue }
            days.insert(String(k.dropFirst(4).prefix(10)))
        }
        for g in Set(here.notes.keys).union(there.notes.keys) where g.hasPrefix("p/z/") && here.notes[g] != there.notes[g] {
            days.insert(String(g.dropFirst(4)))
        }
        var flows: [String] = []
        for day in days.sorted() {
            var e = data.cycle.entry(day) ?? CycleDay(day: day)
            let before = e.flow
            func field(_ f: String) -> SyncValue? { there.fields["p/y/\(day)/\(f)"] }
            if let v = field("flow")?.text.flatMap(Flow.init(rawValue:)) {
                e.flow = v
                e.source = .app
            } else if !here.held.contains("p/y/\(day)/flow") {
                e.flow = nil
            }
            e.symptoms = Set((field("symptoms")?.items ?? []).compactMap { $0.text.flatMap(CycleSymptom.init(rawValue:)) })
            e.lhTest = field("lhTest")?.text.flatMap(LHTest.init(rawValue:))
            e.temperature = field("temperature")?.double
            e.note = there.notes["p/z/\(day)"]
            data.cycle.set(e, fromHealth: true)
            if e.flow != before { flows.append(day) }
        }
        return flows
    }
}
