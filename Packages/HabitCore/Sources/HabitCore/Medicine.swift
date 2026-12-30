import Foundation

// MARK: - Medicines
//
// The app records what the person enters and when they mark a dose. It gives
// no dose advice, never works out a dose, and never suggests taking a missed
// dose later or doubling up. Everything stays on this phone (and its watch).

public struct Medicine: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// The name as the person wants it, strength included if they typed one ("Dolo 650").
    /// There is no separate strength field since Dec 30, 2026: an older strength is joined onto the name.
    public var name: String
    /// Dose times, earliest first.
    public var times: [TimeOfDay]
    /// Calendar weekdays it's taken on: 1 = Sunday … 7 = Saturday.
    public var weekdays: Set<Int>
    /// First day it's planned, "yyyy-MM-dd".
    public var startDay: String
    /// How many come out of the stock for one dose, such as 1 tablet.
    public var perDose: Double
    /// What doses and stock are counted in: one of `MedicineUnit.choices` ("tablets"),
    /// or what the person typed under Other. Older typed units are kept as they were.
    public var unit: String
    /// How many are left; nil when the stock isn't tracked.
    public var stock: Double?
    /// Warn when about this many days are left.
    public var warnDaysLeft: Int
    /// A notification at each dose time.
    public var remind: Bool
    /// Show "Medicine" instead of the name in notifications, on the lock screen,
    /// on widgets, on the watch, and anywhere outside the app's own screens.
    public var hideName: Bool
    /// Minutes after a dose time before it's flagged and a follow-up reminder is sent.
    /// The person sets it; 30 by default.
    public var followUpMinutes: Int
    public var archived: Bool
    public var created: Date
    /// The expiry date as "MM/YYYY", read from the pack or typed; empty when not given.
    /// Shown only; nothing is reminded or worked out from it.
    public var expiry: String = ""
    /// How many calendar days the prescribed course runs, counting the start day as day 1;
    /// nil when it's ongoing. Chosen weekdays still apply inside it: a 7-day course on
    /// Mondays and Thursdays has two or three dose days. A missed dose never adds a day.
    public var courseDays: Int?

    public init(id: UUID = UUID(), name: String, times: [TimeOfDay],
                weekdays: Set<Int> = Set(1...7), startDay: String, perDose: Double = 1, unit: String = "tablets",
                stock: Double? = nil, warnDaysLeft: Int = 5, remind: Bool = true, hideName: Bool = false,
                followUpMinutes: Int = Medicine.defaultFollowUp, archived: Bool = false, created: Date = Date()) {
        self.id = id
        self.name = name
        self.times = times.sorted()
        self.weekdays = weekdays
        self.startDay = startDay
        self.perDose = perDose
        self.unit = unit
        self.stock = stock
        self.warnDaysLeft = warnDaysLeft
        self.remind = remind
        self.hideName = hideName
        self.followUpMinutes = followUpMinutes
        self.archived = archived
        self.created = created
    }

    public static let defaultFollowUp = 30
    public static let followUpChoices = [15, 30, 45, 60, 90, 120]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        name = Medicine.joined(name: try c.decode(String.self, forKey: .name),
                               strength: try legacy.decodeIfPresent(String.self, forKey: .strength) ?? "")
        times = (try c.decodeIfPresent([TimeOfDay].self, forKey: .times) ?? []).sorted()
        weekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? Set(1...7)
        startDay = try c.decode(String.self, forKey: .startDay)
        perDose = try c.decodeIfPresent(Double.self, forKey: .perDose) ?? 1
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "tablets"
        stock = try c.decodeIfPresent(Double.self, forKey: .stock)
        warnDaysLeft = try c.decodeIfPresent(Int.self, forKey: .warnDaysLeft) ?? 5
        remind = try c.decodeIfPresent(Bool.self, forKey: .remind) ?? true
        hideName = try c.decodeIfPresent(Bool.self, forKey: .hideName) ?? false
        followUpMinutes = try c.decodeIfPresent(Int.self, forKey: .followUpMinutes) ?? Medicine.defaultFollowUp
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date(timeIntervalSince1970: 0)
        expiry = try c.decodeIfPresent(String.self, forKey: .expiry) ?? ""
        courseDays = try c.decodeIfPresent(Int.self, forKey: .courseDays).flatMap { $0 > 0 ? $0 : nil }
    }

    private enum LegacyKeys: String, CodingKey { case strength }

    /// An older medicine's name with its strength joined on, once: "Dolo" + "650 mg" is
    /// "Dolo 650 mg", and "Dolo 650 mg" + "650 mg" stays as it is.
    static func joined(name: String, strength: String) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let st = strength.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !st.isEmpty else { return n }
        guard !n.isEmpty else { return st }
        let squash = { (t: String) in t.lowercased().filter { !$0.isWhitespace } }
        return squash(n).contains(squash(st)) ? n : "\(n) \(st)"
    }

    /// "1 tablet", "2 tablets", "5 ml" in this medicine's unit.
    public func amount(_ count: Double) -> String { MedicineUnit.amount(count, unit) }

    /// The name to show outside the app's own screens.
    public var publicName: String { hideName ? "Medicine" : name }

    /// The course's last day, or nil when it's ongoing.
    public func lastDay(calendar: Calendar = .current) -> String? {
        courseDays.map { DayKey.adding($0 - 1, to: startDay, calendar: calendar) }
    }

    /// "Day 3 of 7" numbering for `day` inside the course; nil when ongoing or outside it.
    public func courseDay(on day: String, calendar: Calendar = .current) -> Int? {
        guard let total = courseDays, day >= startDay, let a = DayKey.date(for: startDay, calendar: calendar),
              let b = DayKey.date(for: day, calendar: calendar) else { return nil }
        let n = (calendar.dateComponents([.day], from: a, to: b).day ?? 0) + 1
        return n <= total ? n : nil
    }

    public func courseText(on day: String, calendar: Calendar = .current) -> String? {
        guard let total = courseDays, let n = courseDay(on: day, calendar: calendar) else { return nil }
        return "Day \(n) of \(total)"
    }

    /// The course has ended: its last day is before `today`.
    public func isFinished(today: String, calendar: Calendar = .current) -> Bool {
        guard let last = lastDay(calendar: calendar) else { return false }
        return last < today
    }

    public func isPlanned(on day: String, calendar: Calendar = .current) -> Bool {
        guard !archived, day >= startDay, let date = DayKey.date(for: day, calendar: calendar) else { return false }
        if let last = lastDay(calendar: calendar), day > last { return false }
        return weekdays.contains(calendar.component(.weekday, from: date))
    }

    /// Doses planned on an average day, for the stock estimate.
    public var dosesPerDay: Double {
        Double(times.count) * Double(weekdays.count) / 7
    }
}

public enum DoseMark: String, Codable, Hashable, Sendable {
    case taken, skipped
}

/// One dose marked by the person. There is at most one per medicine, day and time.
public struct DoseLog: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var medicineID: UUID
    public var day: String
    /// The planned time this dose belongs to.
    public var slot: TimeOfDay
    public var mark: DoseMark
    /// When it was marked (the tap's time on the phone or the watch).
    public var at: Date
    public var source: LogSource
    /// How much this mark took out of the stock, so Undo puts back exactly that.
    public var stockUsed: Double

    public init(id: UUID = UUID(), medicineID: UUID, day: String, slot: TimeOfDay, mark: DoseMark,
                at: Date = Date(), source: LogSource = .app, stockUsed: Double = 0) {
        self.id = id
        self.medicineID = medicineID
        self.day = day
        self.slot = slot
        self.mark = mark
        self.at = at
        self.source = source
        self.stockUsed = stockUsed
    }
}

public struct MedicineData: Codable, Hashable, Sendable {
    public var medicines: [Medicine] = []
    public var doses: [DoseLog] = []
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        medicines = try c.decodeIfPresent([Medicine].self, forKey: .medicines) ?? []
        doses = try c.decodeIfPresent([DoseLog].self, forKey: .doses) ?? []
    }

    public var active: [Medicine] { medicines.filter { !$0.archived } }

    /// Medicines still being taken on `today`: not archived and their course hasn't ended.
    public func current(today: String, calendar: Calendar = .current) -> [Medicine] {
        active.filter { !$0.isFinished(today: today, calendar: calendar) }
    }

    /// Medicines whose course has ended, most recent first. Their history stays.
    public func finished(today: String, calendar: Calendar = .current) -> [Medicine] {
        active.filter { $0.isFinished(today: today, calendar: calendar) }
            .sorted { ($0.lastDay(calendar: calendar) ?? "") > ($1.lastDay(calendar: calendar) ?? "") }
    }

    /// Doses still planned from `today` (all of today's times) to the course's last day.
    /// Nil when the course is ongoing.
    public func dosesLeftInCourse(_ medicine: Medicine, today: String, calendar: Calendar = .current) -> Int? {
        guard let last = medicine.lastDay(calendar: calendar) else { return nil }
        var day = max(today, medicine.startDay), count = 0
        while day <= last {
            if medicine.isPlanned(on: day, calendar: calendar) {
                count += medicine.times.filter { log(medicine.id, day: day, slot: $0) == nil }.count
            }
            day = DayKey.adding(1, to: day, calendar: calendar)
        }
        return count
    }

    public func medicine(_ id: UUID) -> Medicine? { medicines.first { $0.id == id } }

    public func log(_ medicineID: UUID, day: String, slot: TimeOfDay) -> DoseLog? {
        doses.first { $0.medicineID == medicineID && $0.day == day && $0.slot == slot }
    }

    // MARK: Marking

    /// Marks a dose. Marking the same dose again (say on the phone and on the
    /// watch) changes nothing, so it counts once and the stock goes down once.
    /// Returns false when it was already marked that way.
    @discardableResult
    public mutating func mark(_ medicineID: UUID, day: String, slot: TimeOfDay, as mark: DoseMark,
                              at: Date = Date(), source: LogSource = .app) -> Bool {
        guard let m = medicines.firstIndex(where: { $0.id == medicineID }) else { return false }
        if let existing = log(medicineID, day: day, slot: slot) {
            if existing.mark == mark { return false }
            // Taken ↔ skipped: undo the old one first.
            undo(medicineID, day: day, slot: slot)
        }
        var used = 0.0
        if mark == .taken, let stock = medicines[m].stock {
            used = min(medicines[m].perDose, max(stock, 0))
            medicines[m].stock = stock - used
        }
        doses.append(DoseLog(medicineID: medicineID, day: day, slot: slot, mark: mark, at: at,
                             source: source, stockUsed: used))
        return true
    }

    /// Takes a mark back and puts back what it took from the stock.
    @discardableResult
    public mutating func undo(_ medicineID: UUID, day: String, slot: TimeOfDay) -> Bool {
        guard let i = doses.firstIndex(where: { $0.medicineID == medicineID && $0.day == day && $0.slot == slot })
        else { return false }
        let log = doses.remove(at: i)
        if log.stockUsed > 0, let m = medicines.firstIndex(where: { $0.id == medicineID }),
           let stock = medicines[m].stock {
            medicines[m].stock = stock + log.stockUsed
        }
        return true
    }

    /// Adds to the stock, such as after picking up a new box.
    public mutating func refill(_ medicineID: UUID, adding amount: Double) {
        guard amount > 0, let m = medicines.firstIndex(where: { $0.id == medicineID }) else { return }
        medicines[m].stock = (medicines[m].stock ?? 0) + amount
    }
}

// MARK: - Where a dose stands

public enum DoseState: Hashable, Sendable {
    case upcoming
    /// Past its time today and not marked: shown in orange.
    case overdue
    case taken(at: Date)
    case skipped
    /// An earlier day with no mark. Not called missed: the app doesn't know.
    case notMarked
}

public struct Dose: Hashable, Identifiable, Sendable {
    public var medicine: Medicine
    public var day: String
    public var slot: TimeOfDay
    /// The dose time as a date on `day`.
    public var due: Date
    public var state: DoseState
    public var id: String { "\(medicine.id.uuidString)-\(day)-\(slot.minutes)" }
}

public extension MedicineData {
    /// Every planned dose on `day`, in time order.
    func doses(on day: String, now: Date, calendar: Calendar = .current) -> [Dose] {
        let today = DayKey.key(for: now, calendar: calendar)
        var out: [Dose] = []
        for medicine in active where medicine.isPlanned(on: day, calendar: calendar) {
            guard let start = DayKey.date(for: day, calendar: calendar) else { continue }
            for slot in medicine.times {
                guard let due = calendar.date(bySettingHour: slot.hour, minute: slot.minute, second: 0, of: start)
                else { continue }
                let state: DoseState
                if let log = log(medicine.id, day: day, slot: slot) {
                    state = log.mark == .taken ? .taken(at: log.at) : .skipped
                } else if day < today {
                    state = .notMarked
                } else if day > today || now < due {
                    state = .upcoming
                } else {
                    state = .overdue
                }
                out.append(Dose(medicine: medicine, day: day, slot: slot, due: due, state: state))
            }
        }
        return out.sorted { ($0.due, $0.medicine.name) < ($1.due, $1.medicine.name) }
    }

    /// About how many days the stock lasts, or nil when it isn't tracked.
    func daysLeft(_ medicine: Medicine) -> Double? {
        guard let stock = medicine.stock, medicine.perDose > 0, medicine.dosesPerDay > 0 else { return nil }
        return max(stock, 0) / (medicine.perDose * medicine.dosesPerDay)
    }

    /// True when the stock is down to the warning level.
    func isRunningLow(_ medicine: Medicine, today: String? = nil, calendar: Calendar = .current) -> Bool {
        guard let days = daysLeft(medicine) else { return false }
        // A course with enough left in the pack to finish it needs no warning.
        if let today, let stock = medicine.stock,
           let left = dosesLeftInCourse(medicine, today: today, calendar: calendar),
           stock >= Double(left) * medicine.perDose {
            return false
        }
        return days <= Double(medicine.warnDaysLeft)
    }

    /// "About 4 days left", "Less than a day left", or "Out of stock".
    func stockText(_ medicine: Medicine) -> String? {
        guard let stock = medicine.stock else { return nil }
        let left = medicine.amount(max(stock, 0).rounded(.down))
        guard let days = daysLeft(medicine) else { return "\(left) left" }
        if stock <= 0 { return "Out of stock" }
        if days < 1 { return "\(left) left, less than a day" }
        let whole = Int(days.rounded(.down))
        return "\(left) left, about \(whole) day\(whole == 1 ? "" : "s")"
    }
}

// MARK: - Notifications for doses

public extension MedicineData {
    /// A notification at each dose time, and a follow-up `followUpMinutes` later
    /// for a dose still not marked. Hidden names say "Medicine". Planned for
    /// `daysAhead` days; marked doses get none.
    func plannedNotifications(now: Date, daysAhead: Int = 2, calendar: Calendar = .current) -> [PlannedNotification] {
        var out: [PlannedNotification] = []
        let today = DayKey.key(for: now, calendar: calendar)
        for offset in 0..<daysAhead {
            let day = DayKey.adding(offset, to: today, calendar: calendar)
            for dose in doses(on: day, now: now, calendar: calendar) where dose.medicine.remind {
                switch dose.state {
                case .taken, .skipped, .notMarked: continue
                case .upcoming, .overdue: break
                }
                let name = dose.medicine.publicName
                let time = Self.clock(dose.slot)
                if dose.due > now {
                    out.append(PlannedNotification(id: "dose-\(dose.id)", date: dose.due, title: name,
                                                   body: "Your \(time) dose.", kind: .medicine))
                }
                if let follow = calendar.date(byAdding: .minute, value: dose.medicine.followUpMinutes, to: dose.due),
                   follow > now {
                    out.append(PlannedNotification(id: "dose-\(dose.id)-follow", date: follow, title: name,
                                                   body: "Your \(time) dose isn't marked yet.", kind: .medicine))
                }
            }
        }
        return out
    }

    /// "9:00 AM"-style text that doesn't depend on the device's locale settings.
    static func clock(_ t: TimeOfDay) -> String {
        let h = t.hour % 12 == 0 ? 12 : t.hour % 12
        return String(format: "%d:%02d %@", h, t.minute, t.hour < 12 ? "AM" : "PM")
    }
}

// MARK: - Units

/// The units offered in the medicine form (Sudip's list, Dec 30, 2026: tablets, capsules,
/// ml, each; drops, puffs, sachets and units added so no pack is left out), plus Other.
public enum MedicineUnit {
    public static let choices = ["tablets", "capsules", "ml", "each", "drops", "puffs", "sachets", "units"]

    /// The name in the list.
    public static func label(_ unit: String) -> String {
        switch unit {
        case "ml": return "ml"
        case "each": return "Each (ea)"
        default: return unit.prefix(1).uppercased() + unit.dropFirst()
        }
    }

    /// The list entry for a unit read from a pack or typed before, or nil for Other.
    public static func choice(for text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch t {
        case "tablets", "tablet", "tabs", "tab", "tablets.": return "tablets"
        case "capsules", "capsule", "caps", "cap", "softgels", "softgel": return "capsules"
        case "ml", "mls", "millilitre", "millilitres", "milliliter", "milliliters": return "ml"
        case "each", "ea", "pieces", "piece", "pcs", "pc": return "each"
        case "drops", "drop": return "drops"
        case "puffs", "puff", "inhalations": return "puffs"
        case "sachets", "sachet": return "sachets"
        case "units", "unit", "iu": return "units"
        default: return nil
        }
    }

    private static let singular = ["tablets": "tablet", "capsules": "capsule", "drops": "drop",
                                   "puffs": "puff", "sachets": "sachet", "units": "unit"]

    /// "1 tablet", "2 tablets", "0.5 tablets", "5 ml", "2 each". A typed unit is used as typed.
    public static func amount(_ count: Double, _ unit: String) -> String {
        var number = count == count.rounded() ? String(Int(count)) : String(format: "%.2f", count)
        if number.contains(".") { while number.hasSuffix("0") { number.removeLast() } }
        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return number }
        if count == 1, let one = singular[u] { return "\(number) \(one)" }
        return "\(number) \(u)"
    }
}
