import Foundation

// MARK: - Full backup (JSON)

/// Everything the app stores, in one file the user keeps where they like
/// (Files, iCloud Drive, a computer), and can restore on this or a new iPhone.
public enum Backup {
    public static let format = "app.habittracker.backup"
    public static let fileExtension = "json"

    struct File: Codable {
        var format: String
        var version: Int
        var exported: Date
        var data: AppData
    }

    public enum Problem: Error, Equatable {
        /// Not a backup from this app (and not its CSV export either).
        case notABackup
        /// Made by a newer version of the app.
        case newerVersion
    }

    /// The backup file's contents.
    public static func make(_ data: AppData, now: Date = Date()) throws -> Data {
        var copy = data
        copy.timers = []
        copy.syncLink = nil
        let e = HabitFileStore.makeEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try e.encode(File(format: format, version: AppData.currentVersion, exported: now, data: copy))
    }

    /// "Tinystride backup 2026-12-17.json"
    public static func fileName(day: String) -> String {
        "Tinystride backup \(day).\(fileExtension)"
    }

    /// Reads a backup file. Throws `Problem` when it isn't one.
    public static func read(_ raw: Data) throws -> AppData {
        guard let file = try? HabitFileStore.makeDecoder().decode(File.self, from: raw),
              file.format == format else { throw Problem.notABackup }
        guard file.version <= AppData.currentVersion else { throw Problem.newerVersion }
        var data = file.data
        Defaults.ensureBuiltIns(&data)
        return data
    }

    /// The backup's habits, history, reminders and settings in place of the
    /// current ones. This phone's Pro unlock and Apple Health answer stay,
    /// since those belong to the phone and the App Store, not the file.
    public static func restore(_ backup: AppData, over current: AppData) -> AppData {
        var out = backup
        out.settings.proUnlocked = current.settings.proUnlocked
        out.settings.healthAsked = current.settings.healthAsked
        out.settings.onboarded = true
        // Whether a share is open is this phone's iCloud state, not the file's.
        out.buddy.isSharing = current.buddy.isSharing
        // On a phone that syncs, what the backup brings back goes to the other phones too.
        out.syncLink = current.syncLink == nil ? nil : SyncView.restored
        out.timers = current.timers.filter { t in out.habits.contains { $0.id == t.habitID } }
        // A backup from before Dec 30, 2026 still has Ate well and Dev time built in.
        Defaults.ensureBuiltIns(&out)
        return out
    }
}

// MARK: - CSV import

/// Reads the app's own CSV export back in. History is added only to days that
/// have nothing logged yet, so importing twice, or into a phone that already
/// has data, doesn't double anything.
public enum CSVImport {
    public struct Result: Equatable, Sendable {
        /// Habit-days filled in from the file.
        public var daysAdded: Int = 0
        /// Rows for days that already had something logged.
        public var daysSkipped: Int = 0
        /// Custom habits the file had that weren't here, now added.
        public var habitsAdded: [String] = []
        /// Custom habits that couldn't be added (the free limit of 3).
        public var habitsLeftOut: [String] = []

        public init() {}
    }

    public static func merge(_ text: String, into data: inout AppData) throws -> Result {
        let rows = parse(text)
        guard let header = rows.first?.map({ $0.lowercased() }),
              let cDate = header.firstIndex(of: "date"), let cHabit = header.firstIndex(of: "habit"),
              let cKind = header.firstIndex(of: "kind"), let cValue = header.firstIndex(of: "value"),
              let cDone = header.firstIndex(of: "done") else { throw Backup.Problem.notABackup }
        let cUnit = header.firstIndex(of: "unit")
        let cGoal = header.firstIndex(of: "goal")
        let cNote = header.firstIndex(of: "note")

        var result = Result()
        var index = DayIndex(data)
        var touched: Set<String> = []

        for row in rows.dropFirst() {
            func field(_ i: Int?) -> String { i.flatMap { $0 < row.count ? row[$0] : nil } ?? "" }
            let day = field(cDate)
            guard DayKey.date(for: day) != nil, day.count == 10 else { continue }
            let name = field(cHabit)
            guard var kind = HabitKind(rawValue: field(cKind)), !name.isEmpty else { continue }
            // Ate well and Dev time are habits of your own now.
            if kind == .diet || kind == .devTime { kind = .custom }
            let value = Double(field(cValue)) ?? 0
            let done = field(cDone).lowercased() == "yes"
            let note = field(cNote)

            // Find the habit: built-ins by kind, your own by name.
            var habit: Habit?
            if kind == .custom {
                habit = data.habits.first { $0.kind == .custom && $0.name.caseInsensitiveCompare(name) == .orderedSame }
                if habit == nil {
                    if result.habitsLeftOut.contains(name) { continue }
                    let unit = field(cUnit)
                    let goal = Double(field(cGoal)) ?? 1
                    let isTick = unit.isEmpty && goal <= 1
                    if let added = data.addCustomHabit(name: name, icon: "star.fill", color: .purple,
                                                       input: isTick ? .tick : .count, goal: goal, unit: unit) {
                        habit = added
                        result.habitsAdded.append(name)
                    } else {
                        result.habitsLeftOut.append(name)
                        continue
                    }
                }
            } else {
                habit = data.habit(kind)
            }
            guard let habit else { continue }

            let key = "\(habit.id.uuidString)|\(day)"
            let alreadyThere = index.manualTotal(habit.id, day) > 0 || index.snapshot(habit.id, day) != nil
                || data.note(habit.id, day: day) != nil
            if alreadyThere && !touched.contains(key) {
                result.daysSkipped += 1
                continue
            }
            touched.insert(key)

            let fromHealth = habit.source == .health && [.steps, .exercise, .sleep].contains(habit.kind)
            if fromHealth {
                // Kept as Health's saved value for that day, which a later Health read replaces.
                let workout = habit.kind == .exercise && done && value < habit.goal
                data.setSnapshot(habit.id, day: day, total: value, workout: workout)
            } else if habit.kind == .exercise || habit.input == .tick {
                if done { data.setTotal(habit.id, day: day, value: 1, source: .app) }
            } else if value > 0 {
                data.setTotal(habit.id, day: day, value: value, source: .app)
            }
            if !note.isEmpty { data.setNote(habit.id, day: day, note: note) }
            result.daysAdded += 1
            index = DayIndex(data)
        }
        return result
    }

    /// RFC 4180 CSV: quoted fields, doubled quotes, commas and line breaks inside quotes.
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n")).makeIterator()
        var pending: Character? = nil
        func next() -> Character? {
            if let p = pending { pending = nil; return p }
            return chars.next()
        }
        while let c = next() {
            if quoted {
                if c == "\"" {
                    if let n = next() {
                        if n == "\"" { field.append("\"") } else { quoted = false; pending = n }
                    } else { quoted = false }
                } else {
                    field.append(c)
                }
            } else if c == "\"" && field.isEmpty {
                quoted = true
            } else if c == "," {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r" {
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}
