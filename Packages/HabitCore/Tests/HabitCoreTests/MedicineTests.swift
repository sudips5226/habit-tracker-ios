import XCTest
@testable import HabitCore

final class MedicineTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()

    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
    }

    func make(stock: Double? = 10) -> (MedicineData, Medicine) {
        var data = MedicineData()
        let med = Medicine(name: "Metformin", strength: "500 mg", times: [TimeOfDay(21), TimeOfDay(8)],
                           startDay: "2026-12-01", stock: stock)
        data.medicines = [med]
        return (data, med)
    }

    func testStatesThroughTheDay() {
        var (data, med) = make()
        let morning = data.doses(on: "2026-12-30", now: at(30, 7), calendar: cal)
        XCTAssertEqual(morning.map(\.slot), [TimeOfDay(8), TimeOfDay(21)])
        XCTAssertEqual(morning.map(\.state), [.upcoming, .upcoming])
        let later = data.doses(on: "2026-12-30", now: at(30, 9), calendar: cal)
        XCTAssertEqual(later.first?.state, .overdue)
        data.mark(med.id, day: "2026-12-30", slot: TimeOfDay(8), as: .taken, at: at(30, 9, 5))
        XCTAssertEqual(data.doses(on: "2026-12-30", now: at(30, 10), calendar: cal).first?.state, .taken(at: at(30, 9, 5)))
        // An earlier day with no mark is "not marked", never "missed".
        XCTAssertEqual(data.doses(on: "2026-12-29", now: at(30, 10), calendar: cal).map(\.state), [.notMarked, .notMarked])
        // Before the start day nothing is planned.
        XCTAssertTrue(data.doses(on: "2026-11-30", now: at(30, 10), calendar: cal).isEmpty)
    }

    func testMarkingTwiceCountsOnceAndUndoPutsStockBack() {
        var (data, med) = make(stock: 10)
        XCTAssertTrue(data.mark(med.id, day: "2026-12-30", slot: TimeOfDay(8), as: .taken, source: .app))
        // The same dose from the watch: no second log, stock down once.
        XCTAssertFalse(data.mark(med.id, day: "2026-12-30", slot: TimeOfDay(8), as: .taken, source: .watch))
        XCTAssertEqual(data.doses.count, 1)
        XCTAssertEqual(data.medicines[0].stock, 9)
        XCTAssertTrue(data.undo(med.id, day: "2026-12-30", slot: TimeOfDay(8)))
        XCTAssertEqual(data.medicines[0].stock, 10)
        XCTAssertTrue(data.doses.isEmpty)
        // Skipped uses no stock; switching skipped → taken does.
        data.mark(med.id, day: "2026-12-30", slot: TimeOfDay(8), as: .skipped)
        XCTAssertEqual(data.medicines[0].stock, 10)
        data.mark(med.id, day: "2026-12-30", slot: TimeOfDay(8), as: .taken)
        XCTAssertEqual(data.medicines[0].stock, 9)
        XCTAssertEqual(data.doses.count, 1)
    }

    func testStockNeverGoesBelowZero() {
        var (data, med) = make(stock: 0)
        data.mark(med.id, day: "2026-12-30", slot: TimeOfDay(8), as: .taken)
        XCTAssertEqual(data.medicines[0].stock, 0)
        XCTAssertEqual(data.stockText(data.medicines[0]), "Out of stock")
        data.refill(med.id, adding: 30)
        XCTAssertEqual(data.stockText(data.medicines[0]), "30 tablets left, about 15 days")
    }

    func testRunningLow() {
        let (data, _) = make(stock: 9)       // 2 a day: 4.5 days
        XCTAssertTrue(data.isRunningLow(data.medicines[0]))
        XCTAssertEqual(data.stockText(data.medicines[0]), "9 tablets left, about 4 days")
        let (untracked, _) = make(stock: nil)
        XCTAssertFalse(untracked.isRunningLow(untracked.medicines[0]))
        XCTAssertNil(untracked.stockText(untracked.medicines[0]))
    }

    func testNotificationsHideTheNameAndSkipMarkedDoses() {
        var (data, med) = make()
        data.medicines[0].hideName = true
        data.mark(med.id, day: "2026-12-30", slot: TimeOfDay(8), as: .taken)
        let plan = data.plannedNotifications(now: at(30, 7), daysAhead: 1, calendar: cal)
        // 8 AM is marked: nothing. 9 PM: the dose and a follow-up 30 minutes later.
        XCTAssertEqual(plan.map(\.date), [at(30, 21), at(30, 21, 30)])
        XCTAssertTrue(plan.allSatisfy { $0.title == "Medicine" && !$0.body.contains("Metformin") })
        XCTAssertEqual(plan.first?.body, "Your 9:00 PM dose.")
        for p in plan {
            XCTAssertFalse(p.body.lowercased().contains("double"))
            XCTAssertFalse(p.body.lowercased().contains("missed"))
        }
        XCTAssertFalse(Reminder(kind: .medicine, time: TimeOfDay(8)).repeatsInWindow)
    }

    func testOldSavedDataLoadsWithoutMedicines() throws {
        let old = #"{"version":1,"habits":[],"logs":[]}"#
        let data = try HabitFileStore.makeDecoder().decode(AppData.self, from: Data(old.utf8))
        XCTAssertTrue(data.medicines.medicines.isEmpty)
        XCTAssertTrue(data.buddy.sharedHabits.isEmpty)
    }
}

final class WatchActionTests: XCTestCase {
    func testTickIsIdempotentAndUndoable() {
        var data = Defaults.newData()
        let diet = data.addCustomHabit(name: "Ate well", icon: "fork.knife", color: .mint, input: .tick, goal: 1, unit: "")!
        let tick = WatchAction(kind: .tick, target: diet.id, day: "2026-12-30")
        data.applyWatchAction(tick)
        data.applyWatchAction(tick)          // delivered twice
        XCTAssertTrue(DayIndex(data).status(of: diet, on: "2026-12-30").done)
        data.applyWatchAction(WatchAction(kind: .untick, target: diet.id, day: "2026-12-30"))
        XCTAssertFalse(DayIndex(data).status(of: diet, on: "2026-12-30").done)
        // Water and Health-read habits can't be ticked from the watch.
        let water = data.habit(.water)!
        data.applyWatchAction(WatchAction(kind: .tick, target: water.id, day: "2026-12-30"))
        XCTAssertEqual(DayIndex(data).status(of: water, on: "2026-12-30").value, 0)
    }

    func testDoseFromWatchAndPhoneCountsOnce() {
        var data = Defaults.newData()
        let med = Medicine(name: "Iron", times: [TimeOfDay(9)], startDay: "2026-12-01", stock: 20, hideName: true)
        data.medicines.medicines = [med]
        data.medicines.mark(med.id, day: "2026-12-30", slot: TimeOfDay(9), as: .taken, source: .app)
        data.applyWatchAction(WatchAction(kind: .taken, target: med.id, day: "2026-12-30", slot: 540))
        XCTAssertEqual(data.medicines.doses.count, 1)
        XCTAssertEqual(data.medicines.medicines[0].stock, 19)
        data.applyWatchAction(WatchAction(kind: .undoDose, target: med.id, day: "2026-12-30", slot: 540))
        XCTAssertEqual(data.medicines.medicines[0].stock, 20)

        // The watch sees "Medicine", not the name, and no cycle data.
        data.cycle.enabled = true
        let snap = WatchSnapshot(data, day: "2026-12-30")
        XCTAssertEqual(snap.doses?.first?.name, "Medicine")
        let text = String(decoding: snap.encoded()!, as: UTF8.self)
        XCTAssertFalse(text.contains("Iron"))
        XCTAssertFalse(text.lowercased().contains("cycle"))
    }

    func testWatchShowsItsOwnMarkUntilConfirmed() {
        var data = Defaults.newData()
        let med = Medicine(name: "Iron", times: [TimeOfDay(9)], startDay: "2026-12-01")
        data.medicines.medicines = [med]
        let snap = WatchSnapshot(data, day: "2026-12-30", now: Date.distantPast)
        let action = WatchAction(kind: .taken, target: med.id, day: "2026-12-30", slot: 540, at: Date())
        XCTAssertEqual(snap.doses(today: "2026-12-30", pending: [action]).first?.state, .taken)
        var confirmed = snap
        confirmed.appliedActions = [action.id]
        XCTAssertTrue(confirmed.unconfirmed([action]).isEmpty)
    }
}
