import Foundation

// MARK: - Habits

/// The built-in habits and the user's own ones.
public enum HabitKind: String, Codable, CaseIterable, Sendable {
    case steps, exercise, diet, water, sleep, devTime, custom
}

/// How a habit is logged.
public enum InputType: String, Codable, CaseIterable, Sendable {
    /// Done or not done for the day.
    case tick
    /// A number that adds up during the day (glasses, ml, pages…).
    case count
    /// Minutes.
    case duration
}

/// Where a habit's numbers come from.
public enum HabitSource: String, Codable, Sendable {
    case health, manual
}

public struct Habit: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: HabitKind
    public var name: String
    /// An SF Symbol name.
    public var icon: String
    /// One of `HabitColor`'s raw values.
    public var color: String
    /// The daily goal in `unit`. For a tick habit this is 1.
    public var goal: Double
    public var unit: String
    public var input: InputType
    public var source: HabitSource
    public var order: Int
    public var enabled: Bool
    public var archived: Bool
    public var created: Date
    /// Which days it's meant for. Older saved data has none, which means every day.
    public var schedule: HabitSchedule

    public init(id: UUID = UUID(), kind: HabitKind, name: String, icon: String, color: String,
                goal: Double, unit: String, input: InputType, source: HabitSource = .manual,
                order: Int, enabled: Bool = true, archived: Bool = false, created: Date = Date(),
                schedule: HabitSchedule = .daily) {
        self.id = id
        self.kind = kind
        self.name = name
        self.icon = icon
        self.color = color
        self.goal = goal
        self.unit = unit
        self.input = input
        self.source = source
        self.order = order
        self.enabled = enabled
        self.archived = archived
        self.created = created
        self.schedule = schedule
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(HabitKind.self, forKey: .kind)
        name = try c.decode(String.self, forKey: .name)
        icon = try c.decode(String.self, forKey: .icon)
        color = try c.decode(String.self, forKey: .color)
        goal = try c.decode(Double.self, forKey: .goal)
        unit = try c.decode(String.self, forKey: .unit)
        input = try c.decode(InputType.self, forKey: .input)
        source = try c.decodeIfPresent(HabitSource.self, forKey: .source) ?? .manual
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date(timeIntervalSince1970: 0)
        schedule = try c.decodeIfPresent(HabitSchedule.self, forKey: .schedule) ?? .daily
    }

    /// Water is a daily amount, so it keeps an everyday goal.
    public var canHaveRestDays: Bool { kind != .water }
}

public enum HabitColor: String, Codable, CaseIterable, Sendable {
    case green, blue, orange, teal, purple, pink, yellow, red, indigo, mint
}

// MARK: - Logs

/// Where a log entry was made.
public enum LogSource: String, Codable, Sendable {
    case app, widget, watch, siri, health, control
}

/// One tap or one typed value. A day's total is the sum of its entries.
public struct LogEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var habitID: UUID
    /// Local calendar day, "yyyy-MM-dd". See `DayKey`.
    public var day: String
    public var value: Double
    public var time: Date
    public var source: LogSource
    public var note: String?
    /// True for an amount typed as the day's total ("20 pages") rather than added to it.
    /// When two phones both set a day's total, sync keeps the newer one instead of adding them.
    public var isTotal: Bool?

    public init(id: UUID = UUID(), habitID: UUID, day: String, value: Double, time: Date = Date(),
                source: LogSource = .app, note: String? = nil, isTotal: Bool? = nil) {
        self.id = id
        self.habitID = habitID
        self.day = day
        self.value = value
        self.time = time
        self.source = source
        self.note = note
        self.isTotal = isTotal
    }
}

/// A day's value read from Apple Health, saved so history and widgets don't
/// need to ask Health every time (and can show it while the phone is locked).
public struct DaySnapshot: Codable, Hashable, Sendable {
    public var day: String
    public var habitID: UUID
    /// Steps for the steps habit, exercise minutes for the exercise habit.
    public var total: Double
    /// True when Health shows a workout that day (exercise habit only).
    public var workout: Bool
    public var updated: Date

    public init(day: String, habitID: UUID, total: Double, workout: Bool = false, updated: Date = Date()) {
        self.day = day
        self.habitID = habitID
        self.total = total
        self.workout = workout
        self.updated = updated
    }
}

// MARK: - Reminders

public enum ReminderKind: String, Codable, CaseIterable, Sendable {
    /// Evening reminder that fires only when today's steps are under the goal.
    case stepsBehind
    /// Every few hours inside a time window; skipped once the water goal is met.
    case water
    /// Every hour or so inside a work window.
    case moveBreak
    case bedtime
    /// Sunday look-back (Pro).
    case weeklyReview
    /// One per custom habit; skipped once that habit is done for the day.
    case habit
    /// A few days before the next expected period (set in the cycle settings).
    case period
    /// The daily progress note as a morning notification (off by default).
    case dailyNote
    /// A medicine dose (planned from the medicines, not stored as a reminder).
    case medicine
}

/// A time of day, minutes after midnight.
public struct TimeOfDay: Codable, Hashable, Comparable, Sendable {
    public var hour: Int
    public var minute: Int
    public init(_ hour: Int, _ minute: Int = 0) {
        self.hour = hour
        self.minute = minute
    }
    public var minutes: Int { hour * 60 + minute }
    public init(minutes: Int) {
        self.hour = minutes / 60
        self.minute = minutes % 60
    }
    public static func < (a: TimeOfDay, b: TimeOfDay) -> Bool { a.minutes < b.minutes }
}

public struct Reminder: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: ReminderKind
    /// For `.habit` reminders: the custom habit it belongs to.
    public var habitID: UUID?
    public var isOn: Bool
    /// The time for fixed reminders.
    public var time: TimeOfDay
    /// Calendar weekdays it runs on: 1 = Sunday … 7 = Saturday.
    public var weekdays: Set<Int>
    /// For repeating reminders (water, move break): the window and the gap.
    public var windowStart: TimeOfDay
    public var windowEnd: TimeOfDay
    public var intervalMinutes: Int
    /// Ring as an alarm (iOS 26 and later) instead of a notification.
    public var ringsAsAlarm: Bool

    public init(id: UUID = UUID(), kind: ReminderKind, habitID: UUID? = nil, isOn: Bool = false,
                time: TimeOfDay, weekdays: Set<Int> = Set(1...7),
                windowStart: TimeOfDay = TimeOfDay(9), windowEnd: TimeOfDay = TimeOfDay(20),
                intervalMinutes: Int = 120, ringsAsAlarm: Bool = false) {
        self.id = id
        self.kind = kind
        self.habitID = habitID
        self.isOn = isOn
        self.time = time
        self.weekdays = weekdays
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.intervalMinutes = intervalMinutes
        self.ringsAsAlarm = ringsAsAlarm
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(ReminderKind.self, forKey: .kind)
        habitID = try c.decodeIfPresent(UUID.self, forKey: .habitID)
        isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? false
        time = try c.decode(TimeOfDay.self, forKey: .time)
        weekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? Set(1...7)
        windowStart = try c.decodeIfPresent(TimeOfDay.self, forKey: .windowStart) ?? TimeOfDay(9)
        windowEnd = try c.decodeIfPresent(TimeOfDay.self, forKey: .windowEnd) ?? TimeOfDay(20)
        intervalMinutes = try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 120
        ringsAsAlarm = try c.decodeIfPresent(Bool.self, forKey: .ringsAsAlarm) ?? false
    }

    /// Water and move-break reminders repeat inside a window; the rest fire once a day.
    public var repeatsInWindow: Bool { kind == .water || kind == .moveBreak }

    /// Reminders that fire once a day can ring as an alarm. Ones that repeat through
    /// the day would be too much as alarms.
    public var canRingAsAlarm: Bool { !repeatsInWindow && kind != .period && kind != .dailyNote }
}

// MARK: - Settings

public enum WaterUnit: String, Codable, CaseIterable, Sendable {
    case glasses, millilitres
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var waterUnit: WaterUnit = .glasses
    /// Size of one glass in ml.
    public var glassML: Double = 250
    /// 1 = Sunday, 2 = Monday.
    public var weekStartsOn: Int = 2
    /// True once the app has shown Apple Health's permission sheet.
    public var healthAsked: Bool = false
    /// Cached; StoreKit is the truth once the Pro unlock exists.
    public var proUnlocked: Bool = false
    /// True once the first-run welcome has been seen.
    public var onboarded: Bool = false
    /// The daily line on Today and its widget.
    public var showDailyLine: Bool = true
    /// The first day a daily line was shown; line 1 falls on this day.
    public var dailyLineStart: String?
    /// The one-line progress note on Today.
    public var showProgressNote: Bool = true
    /// Show medicine names in widgets and on the lock screen. Off: widgets say "Medicine".
    public var widgetMedicineNames: Bool = false

    public init() {}

    // Decode field by field with defaults, so settings saved by an older
    // build still load after new settings are added.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        waterUnit = try c.decodeIfPresent(WaterUnit.self, forKey: .waterUnit) ?? .glasses
        glassML = try c.decodeIfPresent(Double.self, forKey: .glassML) ?? 250
        weekStartsOn = try c.decodeIfPresent(Int.self, forKey: .weekStartsOn) ?? 2
        healthAsked = try c.decodeIfPresent(Bool.self, forKey: .healthAsked) ?? false
        proUnlocked = try c.decodeIfPresent(Bool.self, forKey: .proUnlocked) ?? false
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
        showDailyLine = try c.decodeIfPresent(Bool.self, forKey: .showDailyLine) ?? true
        dailyLineStart = try c.decodeIfPresent(String.self, forKey: .dailyLineStart)
        showProgressNote = try c.decodeIfPresent(Bool.self, forKey: .showProgressNote) ?? true
        widgetMedicineNames = try c.decodeIfPresent(Bool.self, forKey: .widgetMedicineNames) ?? false
    }
}

// MARK: - Everything the app stores

public struct AppData: Codable, Sendable {
    /// 2: Ate well and Dev time are no longer built in (see Defaults.retireOldBuiltIns).
    public static let currentVersion = 2

    public var version: Int = AppData.currentVersion
    public var habits: [Habit] = []
    public var logs: [LogEntry] = []
    public var snapshots: [DaySnapshot] = []
    public var reminders: [Reminder] = []
    public var settings = AppSettings()
    /// Timers that are running now (dev time), at most one per habit.
    public var timers: [RunningTimer] = []
    /// Period tracking, off until turned on.
    public var cycle = CycleData()
    /// What this person shares with a buddy. Nothing until they turn it on.
    public var buddy = BuddySettings()
    /// Medicines and the doses marked. Empty until the person adds one.
    public var medicines = MedicineData()
    /// Set while this phone syncs. It ties the data to this phone's sync record: data that came
    /// from anywhere else (a backup, a fresh start, an older version of the app) doesn't carry it,
    /// so it is joined with what's synced and never read as "everything else was deleted".
    public var syncLink: String?

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        habits = try c.decodeIfPresent([Habit].self, forKey: .habits) ?? []
        logs = try c.decodeIfPresent([LogEntry].self, forKey: .logs) ?? []
        snapshots = try c.decodeIfPresent([DaySnapshot].self, forKey: .snapshots) ?? []
        reminders = try c.decodeIfPresent([Reminder].self, forKey: .reminders) ?? []
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
        timers = try c.decodeIfPresent([RunningTimer].self, forKey: .timers) ?? []
        cycle = try c.decodeIfPresent(CycleData.self, forKey: .cycle) ?? CycleData()
        buddy = try c.decodeIfPresent(BuddySettings.self, forKey: .buddy) ?? BuddySettings()
        medicines = try c.decodeIfPresent(MedicineData.self, forKey: .medicines) ?? MedicineData()
        syncLink = try c.decodeIfPresent(String.self, forKey: .syncLink)
    }
}

/// A start/stop timer that is running for a habit.
public struct RunningTimer: Codable, Hashable, Sendable {
    public var habitID: UUID
    public var start: Date

    public init(habitID: UUID, start: Date) {
        self.habitID = habitID
        self.start = start
    }
}
