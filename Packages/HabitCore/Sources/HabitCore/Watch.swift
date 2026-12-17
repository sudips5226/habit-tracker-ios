import Foundation

// What the iPhone and the Apple Watch app send each other.
//
// The watch has its own storage, so the iPhone sends a small snapshot of today
// (WatchConnectivity application context) whenever the data changes. A water tap
// on the watch goes the other way as a queued `WatchTap` (transferUserInfo), so it
// arrives even if the phone is out of reach. Until the phone confirms a tap in a
// later snapshot, the watch adds it on top of the phone's count itself.

/// One glass of water logged on the watch.
public struct WatchTap: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// The day the glass counts for, as the watch saw it when tapped.
    public var day: String
    public var at: Date

    public init(day: String, at: Date = Date(), id: UUID = UUID()) {
        self.id = id
        self.day = day
        self.at = at
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    public static func decode(_ data: Data) -> WatchTap? { try? JSONDecoder().decode(WatchTap.self, from: data) }
}

/// Today as the iPhone sees it, sent to the watch.
public struct WatchSnapshot: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var kind: HabitKind
        public var name: String
        public var icon: String
        public var color: String
        /// The same line the Today screen shows: "3 of 8 glasses", "Done".
        public var detail: String
        public var fraction: Double
        public var done: Bool
    }

    public var day: String
    public var pro: Bool
    public var items: [Item]
    public var hasWater: Bool
    public var waterML: Double
    public var waterGoalML: Double
    public var glassML: Double
    public var inGlasses: Bool
    public var hasSteps: Bool
    public var stepsSaved: Double
    public var stepGoal: Double
    /// Watch taps the phone has logged, newest last, so the watch can stop adding them itself.
    public var appliedTaps: [UUID]
    public var sent: Date

    public init(_ data: AppData, day: String, appliedTaps: [UUID] = [], now: Date = Date()) {
        let index = DayIndex(data)
        self.day = day
        pro = data.settings.proUnlocked
        items = data.activeHabits.map { habit in
            let s = index.status(of: habit, on: day)
            return Item(id: habit.id, kind: habit.kind, name: habit.name, icon: habit.icon, color: habit.color,
                        detail: data.detail(for: habit, s, index: index, day: day, today: day),
                        fraction: s.fraction, done: s.done)
        }
        glassML = max(data.settings.glassML, 1)
        inGlasses = data.settings.waterUnit == .glasses
        if let water = data.habit(.water), water.enabled, !water.archived {
            hasWater = true
            waterML = index.status(of: water, on: day).value
            waterGoalML = water.goal
        } else {
            hasWater = false
            waterML = 0
            waterGoalML = 0
        }
        if let steps = data.habit(.steps), steps.enabled, !steps.archived {
            hasSteps = true
            stepsSaved = index.status(of: steps, on: day).value
            stepGoal = steps.goal
        } else {
            hasSteps = false
            stepsSaved = 0
            stepGoal = 0
        }
        self.appliedTaps = appliedTaps
        sent = now
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    public static func decode(_ data: Data) -> WatchSnapshot? { try? JSONDecoder().decode(WatchSnapshot.self, from: data) }

    // MARK: Worked out on the watch

    /// Taps the phone hasn't confirmed yet. Taps older than a week are dropped
    /// from the list; by then the phone has either logged them or never will.
    public func unconfirmed(_ taps: [WatchTap], now: Date = Date()) -> [WatchTap] {
        let applied = Set(appliedTaps)
        return taps.filter { !applied.contains($0.id) && now.timeIntervalSince($0.at) < 7 * 86_400 }
    }

    /// Today's water on the watch: the phone's count (if the snapshot is for today)
    /// plus the glasses tapped on the watch that the phone hasn't logged yet.
    public func water(on today: String, pending: [WatchTap], now: Date = Date()) -> Glance.Item? {
        guard hasWater else { return nil }
        let base = day == today ? waterML : 0
        let extra = Double(unconfirmed(pending, now: now).filter { $0.day == today }.count) * glassML
        let value = base + extra
        let goal = waterGoalML
        let done = goal > 0 && value >= goal
        let fraction = goal > 0 ? min(value / goal, 1) : 0
        let unit = inGlasses ? "glasses" : "ml"
        let amount = waterAmount(value)
        let goalAmount = waterAmount(goal)
        return Glance.Item(value: value, goal: goal, done: done, fraction: fraction,
                           text: "\(amount) of \(goalAmount) \(unit)",
                           amount: amount, goalAmount: goalAmount, unit: unit)
    }

    /// Today's steps on the watch: what the watch read from Apple Health, or the
    /// phone's saved count when Health gave nothing.
    public func steps(on today: String, health: Double?) -> Glance.Item? {
        guard hasSteps else { return nil }
        let saved = day == today ? stepsSaved : 0
        let value = max(health ?? 0, saved)
        let done = stepGoal > 0 && value >= stepGoal
        let fraction = stepGoal > 0 ? min(value / stepGoal, 1) : 0
        return Glance.Item(value: value, goal: stepGoal, done: done, fraction: fraction,
                           text: "\(Format.whole(value)) of \(Format.whole(stepGoal)) steps",
                           amount: Format.whole(value), goalAmount: Format.whole(stepGoal), unit: "steps")
    }

    private func waterAmount(_ ml: Double) -> String {
        inGlasses ? Format.compact((ml / glassML * 10).rounded() / 10) : Format.whole(ml)
    }
}

/// What the watch-face complication shows, saved by the watch app.
public struct WatchGlance: Codable, Equatable, Sendable {
    public var day: String
    public var pro: Bool
    public var water: Glance.Item?
    public var steps: Glance.Item?

    public init(day: String, pro: Bool, water: Glance.Item?, steps: Glance.Item?) {
        self.day = day
        self.pro = pro
        self.water = water
        self.steps = steps
    }
}

public extension AppData {
    /// Logs a glass tapped on the watch, on the day it was tapped.
    @discardableResult
    mutating func applyWatchTap(_ tap: WatchTap) -> Double? {
        logGlassOfWater(day: tap.day, source: .watch, at: tap.at)
    }
}
