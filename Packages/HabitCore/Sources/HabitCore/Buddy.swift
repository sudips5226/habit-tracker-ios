import Foundation

// MARK: - Buddy sharing
//
// Two people can each share a small "card" with the other through iCloud
// (CloudKit sharing; the transport lives in the app, this file is the data).
// The card holds only what its owner turned on: for each chosen habit its name,
// icon, colour and whether each of the last 7 days was done, a rest day or not
// done. No amounts, notes, times, Health values or cycle data ever go in it.

/// What the owner chose to share. Nothing is shared until a habit is turned on.
public struct BuddySettings: Codable, Hashable, Sendable {
    /// The name the buddy sees, such as "Sudip". Empty means "Your buddy".
    public var displayName: String = ""
    /// Habits the owner turned on for sharing. Off by default for every habit.
    public var sharedHabits: Set<UUID> = []
    /// True while this phone has a share open (set by the app after iCloud saves it).
    public var isSharing: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        sharedHabits = try c.decodeIfPresent(Set<UUID>.self, forKey: .sharedHabits) ?? []
        isSharing = try c.decodeIfPresent(Bool.self, forKey: .isSharing) ?? false
    }
}

/// One day of a shared habit, as the buddy sees it.
public enum BuddyDayState: String, Codable, Hashable, Sendable {
    case done
    /// Planned and not done (or not done yet, for today).
    case open
    /// A planned rest day; never shown as a miss.
    case rest
    /// Before the habit existed.
    case none
}

public struct BuddyHabit: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var color: String
    /// The last 7 days, oldest first; the last one is the owner's today.
    public var days: [BuddyDayState]
    public var streak: Int

    public init(id: UUID, name: String, icon: String, color: String, days: [BuddyDayState], streak: Int) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
        self.days = days
        self.streak = streak
    }

    public var doneToday: Bool { days.last == .done }
}

/// The whole card one person shares.
public struct BuddyCard: Codable, Hashable, Sendable {
    public static let currentVersion = 1

    public var version: Int = BuddyCard.currentVersion
    public var name: String
    /// When the owner's phone wrote it. Shown as "updated 9:40 AM".
    public var updated: Date
    /// The owner's day key for `days.last`, so a stale card isn't read as today.
    public var today: String
    public var habits: [BuddyHabit]

    public init(name: String, updated: Date, today: String, habits: [BuddyHabit]) {
        self.name = name
        self.updated = updated
        self.today = today
        self.habits = habits
    }

    /// "2 of 3 done today", for the owner's today only.
    public var doneToday: Int { habits.filter(\.doneToday).count }
    public var plannedToday: Int { habits.filter { $0.days.last != .rest && $0.days.last != .none }.count }

    public func encoded() throws -> String {
        let data = try HabitFileStore.makeEncoder().encode(self)
        return String(decoding: data, as: UTF8.self)
    }

    public static func decode(_ text: String) -> BuddyCard? {
        guard let data = text.data(using: .utf8),
              let card = try? HabitFileStore.makeDecoder().decode(BuddyCard.self, from: data),
              card.version <= currentVersion else { return nil }
        return card
    }
}

public enum Buddy {
    /// Why a habit can't be shared, or nil when it can.
    public enum Blocked: String, Sendable {
        /// Linked to Apple Health: Health data stays on this phone.
        case health
        case archived
    }

    public static func blocked(_ habit: Habit) -> Blocked? {
        if habit.archived { return .archived }
        if habit.source == .health { return .health }
        return nil
    }

    /// The card for the habits the owner turned on, built from what is logged.
    /// Habits linked to Apple Health are left out even if they were turned on.
    public static func card(from data: AppData, today: String, now: Date = Date(),
                            calendar: Calendar = .current) -> BuddyCard {
        let index = DayIndex(data)
        let settings = data.buddy
        let week = data.settings.weekStartsOn
        let days = DayKey.range(endingAt: today, count: 7, calendar: calendar)
        let habits = data.activeHabits
            .filter { settings.sharedHabits.contains($0.id) && blocked($0) == nil }
            .map { habit -> BuddyHabit in
                var created = DayKey.key(for: habit.created, calendar: calendar)
                if let first = index.firstDay(habit.id), first < created { created = first }
                let states = days.map { day -> BuddyDayState in
                    if index.status(of: habit, on: day).done { return .done }
                    if day < created { return .none }
                    if index.scheduleDay(of: habit, on: day, today: today, weekStartsOn: week,
                                         calendar: calendar).isRest { return .rest }
                    return .open
                }
                return BuddyHabit(id: habit.id, name: habit.name, icon: habit.icon, color: habit.color,
                                  days: states,
                                  streak: index.streak(of: habit, today: today, weekStartsOn: week, calendar: calendar))
            }
        let name = settings.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return BuddyCard(name: name, updated: now, today: today, habits: habits)
    }

    /// How old a buddy's card is, seen from the reader's clock.
    public enum Freshness: Equatable, Sendable {
        /// Written today (by the owner's calendar).
        case current
        /// From an earlier day: today's ticks aren't known.
        case stale(days: Int)
    }

    public static func freshness(of card: BuddyCard, readerToday: String, calendar: Calendar = .current) -> Freshness {
        guard card.today < readerToday,
              let a = DayKey.date(for: card.today, calendar: calendar),
              let b = DayKey.date(for: readerToday, calendar: calendar) else { return .current }
        let gap = calendar.dateComponents([.day], from: a, to: b).day ?? 1
        // A one-day gap can just be a time zone; only call it stale past that.
        return gap <= 0 ? .current : .stale(days: gap)
    }
}
