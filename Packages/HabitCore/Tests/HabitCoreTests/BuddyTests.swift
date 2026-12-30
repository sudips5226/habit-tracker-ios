import XCTest
@testable import HabitCore

final class BuddyTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }

    func setup() -> (AppData, Habit, Habit) {
        var data = Defaults.newData()
        var gym = data.addCustomHabit(name: "Gym", icon: "dumbbell.fill", color: .red, input: .tick, goal: 1, unit: "")!
        gym.schedule = .on([2, 4, 6])           // Mon, Wed, Fri
        gym.created = date(2026, 11, 1)
        data.habits[data.habits.firstIndex { $0.id == gym.id }!] = gym
        var med = data.addCustomHabit(name: "Thyroid tablet", icon: "pills", color: .blue, input: .tick, goal: 1, unit: "")!
        med.created = date(2026, 11, 1)
        data.habits[data.habits.firstIndex { $0.id == med.id }!] = med
        for d in [14, 16] { data.toggleTick(gym.id, day: String(format: "2026-12-%02d", d)) }
        data.toggleTick(med.id, day: "2026-12-17")
        return (data, gym, med)
    }

    func testNothingIsSharedUntilTurnedOn() {
        let (data, _, _) = setup()
        let card = Buddy.card(from: data, today: "2026-12-17", calendar: cal)
        XCTAssertTrue(card.habits.isEmpty)
    }

    func testOnlyChosenHabitsAndNoAmounts() throws {
        var (data, gym, med) = setup()
        data.buddy.sharedHabits = [gym.id]
        data.buddy.displayName = "  Sudip "
        let card = Buddy.card(from: data, today: "2026-12-17", calendar: cal)
        XCTAssertEqual(card.name, "Sudip")
        XCTAssertEqual(card.habits.map(\.id), [gym.id])
        XCTAssertFalse(card.habits.contains { $0.id == med.id })
        // 11 to 17 Dec: Fri open, Sat rest, Sun rest, Mon done, Tue rest, Wed done, Thu rest.
        XCTAssertEqual(card.habits[0].days, [.open, .rest, .rest, .done, .rest, .done, .rest])
        XCTAssertEqual(card.habits[0].streak, 2)

        // The encoded card carries no logs, notes, amounts or cycle data.
        data.cycle.enabled = true
        let text = try Buddy.card(from: data, today: "2026-12-17", calendar: cal).encoded()
        for word in ["note", "value", "cycle", "period", "logs", "goal"] {
            XCTAssertFalse(text.lowercased().contains("\"\(word)"), "card should not contain \(word)")
        }
        XCTAssertEqual(BuddyCard.decode(text)?.habits.first?.name, "Gym")
    }

    func testHealthLinkedHabitsAreNeverShared() {
        var data = Defaults.newData()
        let steps = data.habits.first { $0.kind == .steps }!
        var s = steps
        s.source = .health
        data.habits[data.habits.firstIndex { $0.id == s.id }!] = s
        data.buddy.sharedHabits = [s.id]
        XCTAssertEqual(Buddy.blocked(s), .health)
        XCTAssertTrue(Buddy.card(from: data, today: "2026-12-17", calendar: cal).habits.isEmpty)
    }

    func testNewerCardVersionIsIgnored() throws {
        var card = BuddyCard(name: "A", updated: Date(), today: "2026-12-17", habits: [])
        card.version = 99
        XCTAssertNil(BuddyCard.decode(try card.encoded()))
    }

    func testFreshness() {
        let card = BuddyCard(name: "A", updated: Date(), today: "2026-12-15", habits: [])
        XCTAssertEqual(Buddy.freshness(of: card, readerToday: "2026-12-15", calendar: cal), .current)
        XCTAssertEqual(Buddy.freshness(of: card, readerToday: "2026-12-17", calendar: cal), .stale(days: 2))
    }

    func testBackupKeepsThisPhonesShareState() {
        var backup = Defaults.newData()
        backup.buddy.isSharing = false
        var current = Defaults.newData()
        current.buddy.isSharing = true
        XCTAssertTrue(Backup.restore(backup, over: current).buddy.isSharing)
    }
}

final class BuddyPrivacyTests: XCTestCase {
    func testNothingSharedByDefaultAndNoMedicineOrCycleEver() throws {
        var data = Defaults.newData()
        XCTAssertFalse(data.buddy.isSharing)
        XCTAssertTrue(data.buddy.sharedHabits.isEmpty, "every habit starts unshared")
        data.medicines.medicines = [Medicine(name: "Metformin", strength: "500 mg", times: [TimeOfDay(9)], startDay: "2026-12-28")]
        data.cycle.enabled = true
        data.cycle.set(CycleDay(day: "2026-12-29", flow: .heavy, symptoms: [.cramps], note: "secretnote"))
        // Share every habit there is, the most a person can turn on.
        for h in data.habits { data.buddy.sharedHabits.insert(h.id) }
        data.buddy.isSharing = true
        let card = Buddy.card(from: data, today: "2026-12-30")
        let json = try card.encoded().lowercased()
        for word in ["metformin", "500 mg", "medicine", "dose", "cycle", "period", "flow", "cramps", "secretnote", "heavy"] {
            XCTAssertFalse(json.contains(word), "card must never hold \(word)")
        }
        XCTAssertFalse(card.habits.isEmpty)
    }
}
