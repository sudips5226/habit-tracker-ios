import XCTest
@testable import HabitCore

final class DailyNoteTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()

    func testLinesGoInOrderAndStartAgain() {
        XCTAssertEqual(DailyLines.lines.count, 31)
        XCTAssertEqual(DailyLines.line(for: "2026-12-30", start: "2026-12-30", calendar: cal), DailyLines.lines[0])
        XCTAssertEqual(DailyLines.line(for: "2026-12-31", start: "2026-12-30", calendar: cal), DailyLines.lines[1])
        // Day 32 is line 1 again.
        XCTAssertEqual(DailyLines.line(for: "2027-01-30", start: "2026-12-30", calendar: cal), DailyLines.lines[0])
        XCTAssertNil(DailyLines.line(for: "2026-12-30", start: "2026-12-30", in: [], calendar: cal))
        XCTAssertEqual(DailyLines.lines[29], "Some days you glide, some days you push. Both count.")
    }

    func water(_ data: inout AppData, days: ClosedRange<Int>) -> Habit {
        let water = data.habit(.water)!
        for d in days {
            let day = String(format: "2026-12-%02d", d)
            data.log(water.id, value: water.goal, day: day)
        }
        return water
    }

    func testNothingToSayGivesNil() {
        let data = Defaults.newData()
        XCTAssertNil(ProgressNote.note(for: data, today: "2026-12-20", calendar: cal))
    }

    func testStreakNoteUsesDaysUpToYesterday() {
        var data = Defaults.newData()
        _ = water(&data, days: 10...19)
        let note = ProgressNote.note(for: data, today: "2026-12-20", calendar: cal)
        XCTAssertNotNil(note)
        // The note doesn't change when today is ticked.
        _ = water(&data, days: 20...20)
        XCTAssertEqual(ProgressNote.note(for: data, today: "2026-12-20", calendar: cal), note)
        let all = ProgressNote.candidates(data, today: "2026-12-20", calendar: cal).map(\.text)
        XCTAssertTrue(all.contains("Water: 10 days in a row up to yesterday."), "\(all)")
    }

    func testBestYet() {
        var data = Defaults.newData()
        _ = water(&data, days: 1...3)       // an earlier run of 3
        _ = water(&data, days: 6...15)      // now 10 in a row
        let all = ProgressNote.candidates(data, today: "2026-12-16", calendar: cal).map(\.text)
        XCTAssertTrue(all.contains("10 days of water in a row up to yesterday, your best yet."), "\(all)")
    }

    func testRestDaysAreNotMisses() {
        var data = Defaults.newData()
        var gym = data.addCustomHabit(name: "Gym", icon: "dumbbell.fill", color: .red, input: .tick, goal: 1, unit: "")!
        gym.schedule = .on([2, 4, 6])
        gym.created = cal.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        data.habits[data.habits.firstIndex { $0.id == gym.id }!] = gym
        for d in [7, 9, 11, 14, 16] { data.toggleTick(gym.id, day: String(format: "2026-12-%02d", d)) }
        let all = ProgressNote.candidates(data, today: "2026-12-17", calendar: cal).map(\.text)
        XCTAssertTrue(all.contains("Gym: 5 planned days in a row up to yesterday."), "\(all)")
        for text in all { XCTAssertFalse(text.lowercased().contains("miss"), text) }
    }

    func testNotRepeatedTwoDaysRunning() {
        var data = Defaults.newData()
        _ = water(&data, days: 1...25)
        let exercise = data.habit(.exercise)!
        for d in 1...25 { data.toggleTick(exercise.id, day: String(format: "2026-12-%02d", d)) }
        var previous: String?
        for d in 10...24 {
            let note = ProgressNote.note(for: data, today: String(format: "2026-12-%02d", d), calendar: cal)
            XCTAssertNotNil(note)
            XCTAssertNotEqual(note, previous, "day \(d)")
            previous = note
        }
    }

    func testDailyNoteReminderSendsOnlyKnownNotes() {
        var reminder = Defaults.reminder(.dailyNote)
        reminder.isOn = true
        let planner = ReminderPlanner(calendar: cal)
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 6))!
        var state = ReminderPlanner.TodayState()
        state.dailyNotes = ["2026-12-20": "Water: 10 days in a row up to yesterday."]
        let plan = planner.plan(reminders: [reminder], today: state, now: now)
        XCTAssertEqual(plan.map(\.body), ["Water: 10 days in a row up to yesterday."])
        XCTAssertFalse(Reminder(kind: .dailyNote, time: TimeOfDay(8)).canRingAsAlarm)
    }
}
