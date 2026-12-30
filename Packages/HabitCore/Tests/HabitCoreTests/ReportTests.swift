import XCTest
@testable import HabitCore

final class ReportTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()

    func at(_ d: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))! }

    func data() -> (AppData, Habit) {
        var data = Defaults.newData()
        var gym = data.addCustomHabit(name: "Gym", icon: "dumbbell.fill", color: .red, input: .tick, goal: 1, unit: "")!
        gym.schedule = .on([2, 4, 6])
        gym.created = cal.date(from: DateComponents(year: 2026, month: 12, day: 7))!
        data.habits[data.habits.firstIndex { $0.id == gym.id }!] = gym
        for d in [7, 9, 14] { data.toggleTick(gym.id, day: String(format: "2026-12-%02d", d)) }
        data.medicines.medicines = [Medicine(name: "Iron", strength: "65 mg", times: [TimeOfDay(9)], startDay: "2026-12-28")]
        data.medicines.mark(data.medicines.medicines[0].id, day: "2026-12-28", slot: TimeOfDay(9), as: .taken, at: at(28, 9))
        return (data, gym)
    }

    func testMonthCountsOnlyPlannedDays() {
        let (data, gym) = data()
        let report = MonthReport(data, month: "2026-12", today: "2026-12-16", now: at(16, 12), calendar: cal)
        XCTAssertEqual(report.days.count, 31)
        XCTAssertEqual(report.title, "December 2026")
        let row = report.rows.first { $0.id == gym.id }!
        // Planned Mon/Wed/Fri from Dec 7 to 15: 7, 9, 11, 14 → 3 done of 4.
        XCTAssertEqual(row.done, 3)
        XCTAssertEqual(row.planned, 4)
        XCTAssertEqual(row.cells[5], .none)       // Dec 6, before it existed
        XCTAssertEqual(row.cells[7], .rest)       // Dec 8, a Tuesday
        XCTAssertEqual(row.cells[15], .future)    // today
        XCTAssertEqual(row.cells[20], .future)
    }

    func testDoctorReportIsLiteral() {
        var (data, _) = data()
        data.cycle.enabled = true
        var options = DoctorReport.Options(from: "2026-12-28", through: "2026-12-30")
        let report = DoctorReport(data, options: options, today: "2026-12-30", now: at(30, 8), calendar: cal)
        XCTAssertEqual(report.tables.map(\.title), ["Medicines", "Water"])   // cycle off until ticked
        let meds = report.tables[0].rows
        XCTAssertEqual(meds.map { $0[3] }, ["Taken 9:00 AM", "Not marked", "Not marked yet"])
        XCTAssertTrue(report.tables[1].rows.allSatisfy { $0[1] == "Not logged" })
        let all = report.tables.flatMap { $0.rows.flatMap { $0 } } + report.tables.compactMap(\.note)
        for text in all { XCTAssertFalse(text.lowercased().contains("missed dose"), text) }

        options.cycle = true
        let withCycle = DoctorReport(data, options: options, today: "2026-12-30", now: at(30, 8), calendar: cal)
        XCTAssertEqual(withCycle.tables.last?.title, "Cycle")
    }

    func testWidgetHidesMedicineNamesUntilTurnedOn() {
        var (data, _) = data()
        var g = Glance(data, day: "2026-12-30", now: at(30, 8), calendar: cal)
        XCTAssertEqual(g.nextDose?.name, "Medicine")
        XCTAssertEqual(g.nextDose?.time, "9:00 AM")
        data.settings.widgetMedicineNames = true
        g = Glance(data, day: "2026-12-30", now: at(30, 10), calendar: cal)
        XCTAssertEqual(g.nextDose?.name, "Iron")
        XCTAssertEqual(g.nextDose?.overdue, true)
        data.medicines.medicines[0].hideName = true
        g = Glance(data, day: "2026-12-30", now: at(30, 10), calendar: cal)
        XCTAssertEqual(g.nextDose?.name, "Medicine")
        XCTAssertGreaterThan(g.habitsPlanned, 0)
    }
}
