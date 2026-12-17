import XCTest
@testable import HabitCore

final class CycleTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()

    func cycle(_ flows: [(String, Flow)]) -> CycleData {
        var c = CycleData()
        c.enabled = true
        for (d, f) in flows { c.set(CycleDay(day: d, flow: f)) }
        return c
    }

    func period(_ start: String, _ days: Int) -> [(String, Flow)] {
        (0..<days).map { (DayKey.adding($0, to: start, calendar: cal), $0 < 2 ? Flow.medium : .light) }
    }

    func testPredictionsFromLoggedPeriods() {
        let data = cycle(period("2026-10-01", 5) + period("2026-10-30", 5) + period("2026-11-28", 5)
                         + [("2026-12-10", .spotting)])
        let s = CycleStats(data, today: "2026-12-17", calendar: cal)
        XCTAssertEqual(s.periods.count, 3)
        XCTAssertEqual(s.cycleLengths, [29, 29])
        XCTAssertEqual(s.averageCycle, 29)
        XCTAssertEqual(s.averagePeriod, 5)
        XCTAssertTrue(s.learned)
        XCTAssertEqual(s.nextStart, "2026-12-27")
        XCTAssertEqual(s.daysUntilNext, 10)
        XCTAssertEqual(s.cycleDay, 20)
        XCTAssertEqual(s.headline, "Period in 10 days")
        XCTAssertEqual(s.subline, "Cycle day 20 of about 29")
        XCTAssertEqual(s.predictedPeriod(calendar: cal).first, "2026-12-27")
        XCTAssertEqual(s.predictedPeriod(calendar: cal).count, 5)
        XCTAssertEqual(s.fertileWindow(calendar: cal), DayKey.range(endingAt: "2026-12-14", count: 7, calendar: cal))

        let late = CycleStats(data, today: "2027-01-01", calendar: cal)
        XCTAssertEqual(late.headline, "Period 5 days late")
    }

    func testOneDayGapIsOnePeriodAndOutliersIgnored() {
        let data = cycle([("2026-11-28", .heavy), ("2026-11-29", .medium), ("2026-12-01", .light),
                          ("2026-09-01", .medium)])   // 88 days before: a missed log, not a cycle
        let s = CycleStats(data, today: "2026-12-17", calendar: cal)
        XCTAssertEqual(s.periods.map(\.start), ["2026-09-01", "2026-11-28"])
        XCTAssertEqual(s.periods.last?.end, "2026-12-01")
        XCTAssertEqual(s.cycleLengths, [])
        XCTAssertFalse(s.learned)
        XCTAssertEqual(s.averageCycle, 28)
        XCTAssertEqual(s.nextStart, "2026-12-26")
    }

    func testNothingLoggedYet() {
        let s = CycleStats(CycleData(), today: "2026-12-17", calendar: cal)
        XCTAssertNil(s.nextStart)
        XCTAssertEqual(s.headline, "Log your period to see predictions")
        XCTAssertTrue(s.fertileWindow(calendar: cal).isEmpty)
    }

    func testStartAndEndPeriod() {
        var c = CycleData()
        c.startPeriod(on: "2026-12-15", through: "2026-12-17", calendar: cal)
        XCTAssertEqual(c.days.map(\.day), ["2026-12-15", "2026-12-16", "2026-12-17"])
        XCTAssertEqual(c.days.map(\.flow), [.medium, .medium, .light])
        let s = CycleStats(c, today: "2026-12-17", calendar: cal)
        XCTAssertEqual(s.headline, "Period day 3")
        // Logged yesterday, not yet today, still within a usual length: still on.
        XCTAssertEqual(CycleStats(c, today: "2026-12-18", calendar: cal).headline, "Period day 4")

        c.endPeriod(on: "2026-12-16", calendar: cal)
        XCTAssertEqual(c.days.map(\.day), ["2026-12-15", "2026-12-16"])

        // A day with only a symptom stays when its flow is cleared.
        var e = CycleDay(day: "2026-12-20", flow: .light, symptoms: [.cramps])
        c.set(e)
        e.flow = nil
        c.set(e)
        XCTAssertEqual(c.entry("2026-12-20")?.symptoms, [.cramps])
        e.symptoms = []
        c.set(e)
        XCTAssertNil(c.entry("2026-12-20"))
    }

    func testOldDataHasCycleOffAndBackupKeepsIt() throws {
        let old = Data(#"{"version":1,"habits":[],"logs":[]}"#.utf8)
        let data = try HabitFileStore.makeDecoder().decode(AppData.self, from: old)
        XCTAssertFalse(data.cycle.enabled)

        var withCycle = Defaults.newData()
        withCycle.cycle = cycle(period("2026-11-28", 5))
        let back = try Backup.read(Backup.make(withCycle))
        XCTAssertEqual(back.cycle, withCycle.cycle)
    }

    func testPeriodSoonNotification() {
        let state = ReminderPlanner.TodayState(periodSoon: (day: "2026-12-18", daysBefore: 2))
        let plan = ReminderPlanner(calendar: cal, daysAhead: 3).plan(reminders: [], today: state,
                                                                    now: cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 20))!)
        XCTAssertEqual(plan.count, 1)
        XCTAssertEqual(plan[0].kind, .period)
        XCTAssertEqual(plan[0].body, "Your period may start in about 2 days.")
        XCTAssertEqual(cal.component(.hour, from: plan[0].date), 9)
    }

    func testDemoCycleLooksReal() {
        let data = Demo.data(today: "2026-12-17", calendar: cal)
        let s = CycleStats(data.cycle, today: "2026-12-17", calendar: cal)
        XCTAssertTrue(data.cycle.enabled)
        XCTAssertEqual(s.periods.count, 3)
        XCTAssertEqual(s.cycleLengths, [28, 28])
        XCTAssertTrue(s.learned)
        XCTAssertEqual(s.cycleDay, 19)
        XCTAssertEqual(s.headline, "Period in 10 days")
    }
}
