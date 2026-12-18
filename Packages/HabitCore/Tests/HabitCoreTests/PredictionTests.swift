import XCTest
@testable import HabitCore

final class PredictionTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()

    func add(_ n: Int, _ d: String) -> String { DayKey.adding(n, to: d, calendar: cal) }

    func data(starts: [String], length: Int = 5) -> CycleData {
        var c = CycleData()
        c.enabled = true
        for s in starts {
            for i in 0..<length { c.set(CycleDay(day: add(i, s), flow: i < 2 ? .medium : .light)) }
        }
        return c
    }

    /// Cycles 26 to 34 days: a range, a variation and the irregular flag.
    func testIrregularCyclesGiveARange() {
        var starts = ["2026-06-01"]
        for n in [26, 34, 27, 33, 26, 34] { starts.append(add(n, starts.last!)) }
        let s = CycleStats(data(starts: starts), today: add(5, starts.last!), calendar: cal)
        XCTAssertEqual(s.cycleLengths.count, 6)
        XCTAssertTrue(s.isIrregular)
        XCTAssertEqual(s.variation, 4)
        XCTAssertEqual(DayKey.days(from: s.nextEarliest!, to: s.nextLatest!, calendar: cal), 8)
        XCTAssertNotNil(s.basisText?.range(of: "vary by about 4 days"))
    }

    /// Steady cycles: a tight range, and newer cycles count more.
    func testRegularCyclesAndRecentWeighting() {
        var starts = ["2026-01-05"]
        for n in [32, 32, 32, 28, 28, 28, 28] { starts.append(add(n, starts.last!)) }
        let s = CycleStats(data(starts: starts), today: add(3, starts.last!), calendar: cal)
        XCTAssertFalse(s.isIrregular)
        XCTAssertEqual(s.averageCycle, 29)   // plain mean would be 29.7 → 30; recent 28s pull it down
        XCTAssertEqual(s.basisText, "Based on 7 cycles.")
    }

    /// A 58-day cycle among 28s is a missed log and is left out.
    func testMissedPeriodIsLeftOut() {
        var starts = ["2026-03-01"]
        for n in [28, 28, 58, 28, 28] { starts.append(add(n, starts.last!)) }
        let s = CycleStats(data(starts: starts), today: add(2, starts.last!), calendar: cal)
        XCTAssertEqual(s.cycleLengths, [28, 28, 28, 28])
        XCTAssertEqual(s.averageCycle, 28)
    }

    /// Positive tests in past cycles teach the luteal phase; one this cycle sets the next period.
    func testOvulationTestsSetLutealAndNextPeriod() {
        let starts = ["2026-09-01", "2026-10-01", "2026-10-31", "2026-11-30"]
        var c = data(starts: starts)
        // Positive tests 13 days before each next period, so ovulation is 12 days before.
        for next in starts.dropFirst() {
            c.set(CycleDay(day: add(-13, next), lhTest: .positive))
        }
        // This cycle: positive on Dec 14, so ovulation Dec 15 and the period 12 days later.
        c.healthPositiveLH = ["2026-12-14"]
        let s = CycleStats(c, today: "2026-12-17", calendar: cal)
        XCTAssertTrue(s.lutealLearned)
        XCTAssertEqual(s.lutealLength, 12)
        XCTAssertEqual(s.ovulationDay, "2026-12-15")
        XCTAssertEqual(s.ovulationBasis, .lhTest)
        XCTAssertEqual(s.nextStart, "2026-12-27")
        XCTAssertEqual(s.nextEarliest, "2026-12-26")
        XCTAssertEqual(s.foundOvulations.count, 4)
        XCTAssertNotNil(s.basisText?.range(of: "positive ovulation test"))
    }

    /// A temperature rise that stays up (three over six) marks ovulation the day before.
    func testTemperatureRise() {
        var c = data(starts: ["2026-10-20", "2026-11-17"])
        // Low around 36.3 until Dec 1, then 36.6 from Dec 2.
        for i in 0..<20 {
            let d = add(i, "2026-11-20")
            c.healthTemperatures[d] = d < "2026-12-02" ? 36.25 + Double(i % 3) * 0.05 : 36.6
        }
        let s = CycleStats(c, today: "2026-12-09", calendar: cal)
        XCTAssertEqual(s.ovulationDay, "2026-12-01")
        XCTAssertEqual(s.ovulationBasis, .temperature)
        XCTAssertEqual(s.nextStart, "2026-12-15")   // 14 days later, luteal not learned yet
        // Without the rise, the estimate counts back from the calendar date.
        c.healthTemperatures = [:]
        let e = CycleStats(c, today: "2026-12-09", calendar: cal)
        XCTAssertEqual(e.ovulationBasis, .estimate)
        XCTAssertEqual(e.nextStart, "2026-12-15")
        XCTAssertEqual(e.ovulationDay, "2026-12-01")
    }

    func testNewFieldsDecodeFromOldData() throws {
        let old = #"{"day":"2026-12-01","flow":"light"}"#.data(using: .utf8)!
        let d = try JSONDecoder().decode(CycleDay.self, from: old)
        XCTAssertNil(d.lhTest)
        XCTAssertNil(d.temperature)
        let cycle = try JSONDecoder().decode(CycleData.self, from: #"{"enabled":true}"#.data(using: .utf8)!)
        XCTAssertTrue(cycle.healthTemperatures.isEmpty)
        XCTAssertFalse(CycleDay(day: "2026-12-02", lhTest: .negative).isEmpty)
    }

    // MARK: Habits and reminders

    func testDeleteHabitRemovesItsHistory() {
        var data = Defaults.newData()
        let gym = data.addCustomHabit(name: "Gym", icon: "dumbbell", color: .blue, input: .tick, goal: 1, unit: "")!
        data.toggleTick(gym.id, day: "2026-12-17")
        data.setNote(gym.id, day: "2026-12-17", note: "Legs")
        XCTAssertTrue(data.reminders.contains { $0.habitID == gym.id })
        data.deleteHabit(gym.id)
        XCTAssertNil(data.habits.first { $0.id == gym.id })
        XCTAssertFalse(data.logs.contains { $0.habitID == gym.id })
        XCTAssertFalse(data.reminders.contains { $0.habitID == gym.id })
        // Built-ins stay.
        let water = data.habit(.water)!.id
        data.deleteHabit(water)
        XCTAssertNotNil(data.habit(.water))
    }

    func testArchiveAndBringBack() {
        var data = Defaults.newData()
        let gym = data.addCustomHabit(name: "Gym", icon: "dumbbell", color: .blue, input: .tick, goal: 1, unit: "")!
        data.archiveHabit(gym.id)
        XCTAssertTrue(data.habits.first { $0.id == gym.id }!.archived)
        XCTAssertTrue(data.unarchiveHabit(gym.id))
        XCTAssertFalse(data.habits.first { $0.id == gym.id }!.archived)
    }

    func testAlarmFlagOnPlannedReminders() throws {
        var bedtime = Defaults.reminder(.bedtime)
        bedtime.isOn = true
        bedtime.ringsAsAlarm = true
        var water = Defaults.reminder(.water)
        water.isOn = true
        water.ringsAsAlarm = true   // not allowed for repeating reminders
        let state = ReminderPlanner.TodayState(water: HabitDayStatus(value: 0, goal: 8, done: false))
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 6))!
        let plan = ReminderPlanner(calendar: cal, daysAhead: 1).plan(reminders: [bedtime, water], today: state, now: now)
        XCTAssertTrue(plan.filter { $0.kind == .bedtime }.allSatisfy(\.alarm))
        XCTAssertFalse(plan.filter { $0.kind == .bedtime }.isEmpty)
        XCTAssertTrue(plan.filter { $0.kind == .water }.allSatisfy { !$0.alarm })
        // Old saved reminders decode with the flag off.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bedtime)) as! [String: Any]
        json.removeValue(forKey: "ringsAsAlarm")
        let back = try JSONDecoder().decode(Reminder.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(back.ringsAsAlarm)
    }
}

