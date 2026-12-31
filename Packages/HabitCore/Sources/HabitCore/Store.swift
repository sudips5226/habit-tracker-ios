import Foundation

/// Reads and writes everything as one small JSON file in the App Group folder,
/// so the app, its widgets and Siri all see the same numbers.
///
/// Writes are atomic (a whole new file replaces the old one). Callers that
/// change data load the newest copy first (`update`), so a glass logged from
/// the widget isn't lost when the app saves.
public final class HabitFileStore {
    public let url: URL

    public init(directory: URL, fileName: String = "habits.json") {
        self.url = directory.appendingPathComponent(fileName)
    }

    public static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    public static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    /// The stored data, or a fresh install's data when there's no file yet.
    /// A file that can't be read is kept aside (habits.json.broken-…) rather than overwritten.
    public func load() -> AppData {
        guard let raw = try? Data(contentsOf: url) else {
            return Defaults.newData()
        }
        do {
            var data = try Self.makeDecoder().decode(AppData.self, from: raw)
            Defaults.ensureBuiltIns(&data)
            return data
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = url.deletingLastPathComponent()
                .appendingPathComponent(url.lastPathComponent + ".broken-\(stamp)")
            try? FileManager.default.moveItem(at: url, to: aside)
            return Defaults.newData()
        }
    }

    public func save(_ data: AppData) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let raw = try Self.makeEncoder().encode(data)
        try raw.write(to: url, options: [.atomic])
    }

    /// Load the newest copy, change it, save it, and return the result.
    @discardableResult
    public func update(_ change: (inout AppData) -> Void) throws -> AppData {
        var data = load()
        change(&data)
        try save(data)
        return data
    }
}

// MARK: - Common changes, shared by the app, widgets and Siri

public extension AppData {
    func habit(_ kind: HabitKind) -> Habit? {
        habits.first { $0.kind == kind }
    }

    /// Enabled, not archived, in display order. Sleep and dev time show only with Pro.
    var activeHabits: [Habit] {
        habits.filter { $0.enabled && !$0.archived && (!$0.kind.isPro || settings.proUnlocked) }
            .sorted { $0.order < $1.order }
    }

    var customHabitCount: Int {
        habits.filter { $0.kind == .custom && !$0.archived }.count
    }

    var canAddCustomHabit: Bool {
        settings.proUnlocked || customHabitCount < Defaults.freeCustomHabits
    }

    mutating func log(_ habitID: UUID, value: Double, day: String, source: LogSource = .app,
                      note: String? = nil, at time: Date = Date()) {
        logs.append(LogEntry(habitID: habitID, day: day, value: value, time: time, source: source, note: note))
    }

    /// Adds one glass of water. Returns the new total in ml.
    @discardableResult
    mutating func logGlassOfWater(day: String, source: LogSource, at time: Date = Date()) -> Double? {
        guard let water = habit(.water) else { return nil }
        log(water.id, value: settings.glassML, day: day, source: source, at: time)
        return DayIndex(self).manualTotal(water.id, day)
    }

    /// Removes the most recent entry for that habit on that day.
    mutating func undoLast(_ habitID: UUID, day: String) {
        guard let i = logs.lastIndex(where: { $0.habitID == habitID && $0.day == day }) else { return }
        logs.remove(at: i)
    }

    /// Tick habits: ticks if not done, unticks if done.
    mutating func toggleTick(_ habitID: UUID, day: String, source: LogSource = .app) {
        if logs.contains(where: { $0.habitID == habitID && $0.day == day && $0.value > 0 }) {
            let kept = note(habitID, day: day)
            logs.removeAll { $0.habitID == habitID && $0.day == day }
            if let kept { log(habitID, value: 0, day: day, source: source, note: kept) }
        } else {
            log(habitID, value: 1, day: day, source: source)
        }
    }

    /// Replaces the day's entries with one entry of `value` (used by "Set amount").
    mutating func setTotal(_ habitID: UUID, day: String, value: Double, source: LogSource = .app) {
        let note = logs.last(where: { $0.habitID == habitID && $0.day == day && $0.note != nil })?.note
        logs.removeAll { $0.habitID == habitID && $0.day == day }
        if value > 0 || note != nil {
            logs.append(LogEntry(habitID: habitID, day: day, value: max(value, 0), source: source, note: note,
                                 isTotal: value > 0 ? true : nil))
        }
    }

    /// The day's note for a habit (diet's "ate well" note, for example).
    func note(_ habitID: UUID, day: String) -> String? {
        logs.last(where: { $0.habitID == habitID && $0.day == day && $0.note != nil })?.note
    }

    mutating func setNote(_ habitID: UUID, day: String, note: String?) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = (trimmed?.isEmpty ?? true) ? nil : trimmed
        if let i = logs.lastIndex(where: { $0.habitID == habitID && $0.day == day }) {
            logs[i].note = clean
        } else if clean != nil {
            // A note on its own doesn't tick the habit.
            log(habitID, value: 0, day: day, note: clean)
        }
    }

    /// Saves (or replaces) a Health-read value for a day.
    mutating func setSnapshot(_ habitID: UUID, day: String, total: Double, workout: Bool = false, at time: Date = Date()) {
        if let i = snapshots.firstIndex(where: { $0.habitID == habitID && $0.day == day }) {
            snapshots[i].total = total
            snapshots[i].workout = workout
            snapshots[i].updated = time
        } else {
            snapshots.append(DaySnapshot(day: day, habitID: habitID, total: total, workout: workout, updated: time))
        }
    }

    /// Adds a custom habit with its own (off) reminder. Returns nil at the free limit.
    @discardableResult
    mutating func addCustomHabit(name: String, icon: String, color: HabitColor, input: InputType,
                                 goal: Double, unit: String) -> Habit? {
        guard canAddCustomHabit else { return nil }
        let order = (habits.map(\.order).max() ?? -1) + 1
        let habit = Habit(kind: .custom, name: name, icon: icon, color: color.rawValue,
                          goal: input == .tick ? 1 : max(goal, 1), unit: input == .tick ? "" : unit,
                          input: input, order: order)
        habits.append(habit)
        reminders.append(Defaults.reminder(.habit, habitID: habit.id))
        return habit
    }

    /// Archiving takes a custom habit off Today and keeps its history.
    mutating func archiveHabit(_ habitID: UUID) {
        guard let i = habits.firstIndex(where: { $0.id == habitID }) else { return }
        habits[i].archived = true
        for j in reminders.indices where reminders[j].habitID == habitID {
            reminders[j].isOn = false
        }
    }

    /// Brings an archived habit back to Today. False at the free limit.
    @discardableResult
    mutating func unarchiveHabit(_ habitID: UUID) -> Bool {
        guard let i = habits.firstIndex(where: { $0.id == habitID }), habits[i].archived else { return false }
        guard canAddCustomHabit else { return false }
        habits[i].archived = false
        habits[i].enabled = true
        return true
    }

    /// Deletes a custom habit with all of its history, notes, reminder and timer.
    /// Built-in habits can't be deleted, only turned off.
    mutating func deleteHabit(_ habitID: UUID) {
        guard let habit = habits.first(where: { $0.id == habitID }), habit.kind == .custom else { return }
        habits.removeAll { $0.id == habitID }
        logs.removeAll { $0.habitID == habitID }
        snapshots.removeAll { $0.habitID == habitID }
        reminders.removeAll { $0.habitID == habitID }
        timers.removeAll { $0.habitID == habitID }
    }
}
