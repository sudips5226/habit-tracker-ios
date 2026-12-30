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
