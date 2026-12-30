import XCTest
@testable import HabitCore

final class InsightsTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()
    let today = "2026-12-31"

    /// Fresh data whose habits started `daysAgo` days before today.
    func data(startedDaysAgo: Int) -> AppData {
        var d = Defaults.newData()
        let start = DayKey.date(for: DayKey.adding(-startedDaysAgo, to: today, calendar: cal), calendar: cal)!
        for i in d.habits.indices { d.habits[i].created = start }
        return d
    }

    func days(_ n: Int) -> [String] { DayKey.range(endingAt: DayKey.adding(-1, to: today, calendar: cal), count: n, calendar: cal) }

    func insight(_ d: AppData, _ kind: Insight.Kind) -> Insight? {
        Insights.all(d, index: DayIndex(d), today: today, calendar: cal).first { $0.kind == kind }
    }

    func testEachSaysNotEnoughDaysUntilItCan() {
        let d = data(startedDaysAgo: 5)
        for kind in [Insight.Kind.weakSpot, .week, .goal] {
            let i = insight(d, kind)
            XCTAssertEqual(i?.ready, false, "\(kind)")
            XCTAssertTrue(i?.lines.first?.hasPrefix("Not enough days yet.") ?? false, "\(i?.lines ?? [])")
            XCTAssertTrue(i?.lines.first?.contains("5 so far") ?? false, "\(i?.lines ?? [])")
        }
        XCTAssertNil(insight(d, .medicines))     // no medicines, no card
    }

    func testWeakSpotFindsTheDayThatSlips() {
        var d = data(startedDaysAgo: 60)
        let water = d.habit(.water)!
        for day in days(56) {
            let weekday = cal.component(.weekday, from: DayKey.date(for: day, calendar: cal)!)
            if weekday != 1 { d.log(water.id, value: water.goal, day: day) }   // never on Sundays
        }
        let i = insight(d, .weakSpot)!
        XCTAssertTrue(i.ready)
        XCTAssertEqual(i.lines.first, "Water is done least on Sundays.", "\(i.lines)")
        XCTAssertTrue(i.lines[1].contains("0 of 8 planned Sundays"), "\(i.lines)")
        for line in i.lines { XCTAssertFalse(line.lowercased().contains("fail") || line.lowercased().contains("bad")) }
    }

    func testWeekAgainstLast() {
        var d = data(startedDaysAgo: 20)
        let water = d.habit(.water)!
        for day in days(14).suffix(7) { d.log(water.id, value: water.goal, day: day) }       // this week only
        for day in Array(days(14)[0..<3]) { d.log(water.id, value: water.goal, day: day) }
        let i = insight(d, .week)!
        XCTAssertTrue(i.ready)
        XCTAssertTrue(i.lines.contains("Up the most: Water, 7 days against 3."), "\(i.lines)")
    }

    func testGoalCheckOffersASmallerGoalAndNothingElse() {
        var d = data(startedDaysAgo: 20)
        let water = d.habit(.water)!
        // Goal is 8 glasses (2,000 ml at 250 ml); most days she drinks about 5.
        for (n, day) in days(14).enumerated() { d.log(water.id, value: n % 7 == 0 ? water.goal : 1250, day: day) }
        let i = insight(d, .goal)!
        XCTAssertTrue(i.ready)
        XCTAssertEqual(i.habitID, water.id)
        XCTAssertEqual(i.suggestedGoal, 1250)
        XCTAssertEqual(i.suggestedGoalText, "5 glasses")
        XCTAssertTrue(i.lines[0].hasPrefix("Water reached 8 glasses on 2 of the last 14 planned days"), "\(i.lines)")
        XCTAssertLessThan(i.suggestedGoal!, water.goal)
    }

    func testMedicinesOnTimeUnmarkedPartAndStock() {
        var d = data(startedDaysAgo: 20)
        var m = Medicine(name: "Iron", times: [TimeOfDay(8), TimeOfDay(20)], startDay: DayKey.adding(-14, to: today, calendar: cal), stock: 30)
        m.courseDays = 30
        d.medicines.medicines = [m]
        for day in days(14) {
            let morning = cal.date(bySettingHour: 8, minute: 10, second: 0, of: DayKey.date(for: day, calendar: cal)!)!
            d.medicines.mark(m.id, day: day, slot: TimeOfDay(8), as: .taken, at: morning)
        }
        let i = insight(d, .medicines)!
        XCTAssertTrue(i.ready)
        XCTAssertTrue(i.lines[0].contains("14 of 28 doses marked taken, 14 of them within the follow-up time"), "\(i.lines)")
        XCTAssertEqual(i.lines[1], "Evening doses were left unmarked most: 14 of 14.")
        XCTAssertTrue(i.lines.contains { $0.hasPrefix("Iron: Day 15 of 30") }, "\(i.lines)")
    }
}
