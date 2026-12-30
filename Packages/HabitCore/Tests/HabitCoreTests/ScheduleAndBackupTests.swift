import XCTest
@testable import HabitCore

final class ScheduleAndBackupTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    /// A tick habit made on 1 Nov 2026, ticked on the given December days.
    func tickHabit(_ schedule: HabitSchedule, doneOn days: [Int]) -> (AppData, Habit) {
        var data = Defaults.newData()
        var habit = data.addCustomHabit(name: "Gym", icon: "dumbbell.fill", color: .red, input: .tick, goal: 1, unit: "")!
        habit.schedule = schedule
        habit.created = date(2026, 11, 1)
        data.habits[data.habits.firstIndex { $0.id == habit.id }!] = habit
        for d in days { data.toggleTick(habit.id, day: String(format: "2026-12-%02d", d)) }
        return (data, habit)
    }

    // 17 Dec 2026 is a Thursday; weeks start on Monday.

    func testWeekdayScheduleSkipsRestDays() {
        let (data, habit) = tickHabit(.on([2, 4, 6]), doneOn: [4, 7, 9, 11, 14, 16])
        let index = DayIndex(data)
        XCTAssertEqual(index.streak(of: habit, today: "2026-12-17", weekStartsOn: 2, calendar: cal), 6)
        // The everyday rule would have broken it on Tuesday.
        var daily = habit
        daily.schedule = .daily
        XCTAssertEqual(index.streak(of: daily, today: "2026-12-17", weekStartsOn: 2, calendar: cal), 1)
        XCTAssertTrue(index.scheduleDay(of: habit, on: "2026-12-17", today: "2026-12-17", weekStartsOn: 2, calendar: cal).isRest)
        XCTAssertFalse(index.scheduleDay(of: habit, on: "2026-12-18", today: "2026-12-17", weekStartsOn: 2, calendar: cal).isRest)
        // Missing a planned Friday breaks it.
        let (missed, h2) = tickHabit(.on([2, 4, 6]), doneOn: [7, 9, 14, 16])
        XCTAssertEqual(DayIndex(missed).streak(of: h2, today: "2026-12-17", weekStartsOn: 2, calendar: cal), 2)
        XCTAssertEqual(HabitSchedule.on([2, 4, 6]).describe(calendar: cal), "Mon, Wed, Fri")
        XCTAssertEqual(HabitSchedule.on(Set(2...6)).describe(calendar: cal), "Weekdays")
        XCTAssertEqual(HabitSchedule.on([]).effective, .daily)
    }

    func testTimesPerWeek() {
        // Last week Mon, Tue, Thu, Sat (4 of 4); this week Mon and Wed so far.
        let (data, habit) = tickHabit(.perWeek(4), doneOn: [7, 8, 10, 12, 14, 16])
        let index = DayIndex(data)
        XCTAssertEqual(index.streak(of: habit, today: "2026-12-17", weekStartsOn: 2, calendar: cal), 6)
        let today = index.scheduleDay(of: habit, on: "2026-12-17", today: "2026-12-17", weekStartsOn: 2, calendar: cal)
        XCTAssertFalse(today.isRest)
        XCTAssertEqual(today.doneThisWeek, 2)
        XCTAssertEqual(data.detail(for: habit, index.status(of: habit, on: "2026-12-17"), index: index,
                                   day: "2026-12-17", today: "2026-12-17"), "Not done yet · 2 of 4 this week")

        // A week with only 3 of 4 breaks the streak inside that week.
        let (short, h2) = tickHabit(.perWeek(4), doneOn: [7, 8, 10, 14, 16])
        XCTAssertEqual(DayIndex(short).streak(of: h2, today: "2026-12-17", weekStartsOn: 2, calendar: cal), 2)

        // Once the week's target is met, the remaining days are rest days.
        let (met, h3) = tickHabit(.perWeek(2), doneOn: [14, 15])
        let i3 = DayIndex(met)
        XCTAssertTrue(i3.scheduleDay(of: h3, on: "2026-12-17", today: "2026-12-17", weekStartsOn: 2, calendar: cal).isRest)
        XCTAssertFalse(met.isPlanned(h3, on: "2026-12-17", index: i3, today: "2026-12-17"))
    }

    func testOldDataLoadsAsEveryDay() throws {
        let habit = Habit(kind: .custom, name: "Old", icon: "star", color: "red", goal: 1, unit: "", input: .tick, order: 9)
        var json = try JSONSerialization.jsonObject(with: HabitFileStore.makeEncoder().encode(habit)) as! [String: Any]
        json.removeValue(forKey: "schedule")
        let back = try HabitFileStore.makeDecoder().decode(Habit.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(back.schedule, .daily)
        XCTAssertEqual(back.name, "Old")
    }

    func testRemindersSkipRestWeekdays() {
        let (data, habit) = tickHabit(.on([2, 4, 6]), doneOn: [])
        var reminder = Defaults.reminder(.habit, habitID: habit.id)
        reminder.isOn = true
        reminder.time = TimeOfDay(20)
        let state = ReminderPlanner.TodayState(habits: [habit.id: (name: "Gym", done: false)],
                                               habitWeekdays: [habit.id: [2, 4, 6]])
        let plan = ReminderPlanner(calendar: cal, daysAhead: 7).plan(reminders: [reminder], today: state,
                                                                    now: date(2026, 12, 17, 9))
        let weekdays = plan.map { cal.component(.weekday, from: $0.date) }
        XCTAssertEqual(Set(weekdays), [2, 4, 6])
        _ = data
    }

    func testWeekReviewCountsRestDays() {
        let (data, habit) = tickHabit(.on([2, 4, 6]), doneOn: [14, 16])
        var only = data
        for i in only.habits.indices where only.habits[i].id != habit.id { only.habits[i].enabled = false }
        let review = WeekReview(only, endingAt: "2026-12-17", calendar: cal)
        let row = review.rows.first { $0.id == habit.id }!
        // Fri 11 to Thu 17: Fri, Mon and Wed are planned.
        XCTAssertEqual(row.doneText, "2 of 3 planned days")
        XCTAssertEqual(row.days.filter(\.rest).count, 4)
    }

    func testBackupRoundTripKeepsThisPhonesPro() throws {
        var data = Demo.data(today: "2026-12-17", calendar: cal)
        data.settings.proUnlocked = false
        let raw = try Backup.make(data)
        let read = try Backup.read(raw)
        XCTAssertEqual(read.habits.map(\.id), data.habits.map(\.id))
        XCTAssertEqual(read.habits.map(\.schedule), data.habits.map(\.schedule))
        XCTAssertEqual(read.logs.map(\.value), data.logs.map(\.value))

        var phone = Defaults.newData()
        phone.settings.proUnlocked = true
        let restored = Backup.restore(read, over: phone)
        XCTAssertTrue(restored.settings.proUnlocked)
        XCTAssertEqual(restored.logs.count, data.logs.count)

        XCTAssertThrowsError(try Backup.read(Data("{\"hello\":1}".utf8)))
        var newer = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        newer["version"] = 99
        XCTAssertThrowsError(try Backup.read(JSONSerialization.data(withJSONObject: newer))) {
            XCTAssertEqual($0 as? Backup.Problem, .newerVersion)
        }
    }

    func testCSVImportRebuildsHistory() throws {
        let original = Demo.data(today: "2026-12-17", calendar: cal)
        let csv = CSVExport.make(original)

        var fresh = Defaults.newData()
        for i in fresh.habits.indices { fresh.habits[i].enabled = true }
        let result = try CSVImport.merge(csv, into: &fresh)
        XCTAssertEqual(result.habitsAdded, ["Read 20 pages", "Stretch"])
        XCTAssertGreaterThan(result.daysAdded, 50)
        XCTAssertEqual(result.daysSkipped, 0)
        XCTAssertEqual(CSVExport.make(fresh), csv)

        // Importing again adds nothing.
        let again = try CSVImport.merge(csv, into: &fresh)
        XCTAssertEqual(again.daysAdded, 0)
        XCTAssertEqual(again.daysSkipped, result.daysAdded)
        XCTAssertEqual(CSVExport.make(fresh), csv)

        XCTAssertEqual(CSVImport.parse("a,\"b, c\",\"say \"\"hi\"\"\"\n1,2,3"),
                       [["a", "b, c", "say \"hi\""], ["1", "2", "3"]])
        XCTAssertThrowsError(try CSVImport.merge("nothing,here\n1,2", into: &fresh))
    }
}
