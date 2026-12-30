import XCTest
@testable import HabitCore

final class HabitCoreTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!   // India, fixed so tests run anywhere
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: Days

    func testDayKeys() {
        XCTAssertEqual(DayKey.key(for: date(2026, 12, 17, 23, 59), calendar: cal), "2026-12-17")
        XCTAssertEqual(DayKey.key(for: date(2026, 12, 18, 0, 0), calendar: cal), "2026-12-18")
        XCTAssertEqual(DayKey.adding(-1, to: "2026-01-01", calendar: cal), "2025-12-31")
        XCTAssertEqual(DayKey.adding(1, to: "2028-02-28", calendar: cal), "2028-02-29")
        XCTAssertEqual(DayKey.range(endingAt: "2026-12-17", count: 3, calendar: cal),
                       ["2026-12-15", "2026-12-16", "2026-12-17"])
    }

    // MARK: Progress

    func testNewDataHasBuiltInsAndRemindersOff() {
        let data = Defaults.newData()
        XCTAssertEqual(data.activeHabits.map(\.kind), [.steps, .exercise, .water])
        XCTAssertNotNil(data.habit(.sleep))
        XCTAssertFalse(data.habit(.sleep)!.enabled)
        XCTAssertEqual(data.reminders.count, 6)   // the morning progress note added Dec 30
        XCTAssertTrue(data.reminders.allSatisfy { !$0.isOn })
        var again = data
        XCTAssertFalse(Defaults.ensureBuiltIns(&again))
    }

    func testWaterAndTicks() {
        var data = Defaults.newData()
        let day = "2026-12-17"
        let water = data.habit(.water)!
        for _ in 0..<7 { data.logGlassOfWater(day: day, source: .app) }
        var s = DayIndex(data).status(of: water, on: day)
        XCTAssertEqual(s.value, 1750)
        XCTAssertFalse(s.done)
        XCTAssertEqual(s.remaining, 250)
        data.logGlassOfWater(day: day, source: .widget)
        s = DayIndex(data).status(of: water, on: day)
        XCTAssertTrue(s.done)
        XCTAssertEqual(s.fraction, 1)
        data.undoLast(water.id, day: day)
        XCTAssertFalse(DayIndex(data).status(of: water, on: day).done)

        let diet = data.addCustomHabit(name: "Ate well", icon: "fork.knife", color: .mint, input: .tick, goal: 1, unit: "")!
        data.toggleTick(diet.id, day: day)
        XCTAssertTrue(DayIndex(data).status(of: diet, on: day).done)
        data.setNote(diet.id, day: day, note: "  dal and salad ")
        XCTAssertEqual(data.note(diet.id, day: day), "dal and salad")
        data.toggleTick(diet.id, day: day)
        XCTAssertFalse(DayIndex(data).status(of: diet, on: day).done)
        XCTAssertEqual(data.note(diet.id, day: day), "dal and salad", "unticking keeps the note")
    }

    func testStepsAndExerciseFromHealth() {
        var data = Defaults.newData()
        let day = "2026-12-17"
        var steps = data.habit(.steps)!
        steps.source = .health
        var ex = data.habit(.exercise)!
        ex.source = .health
        data.setSnapshot(steps.id, day: day, total: 8_100)
        data.setSnapshot(ex.id, day: day, total: 12)
        var idx = DayIndex(data)
        XCTAssertTrue(idx.status(of: steps, on: day).done)
        XCTAssertFalse(idx.status(of: ex, on: day).done)
        data.setSnapshot(ex.id, day: day, total: 12, workout: true)
        idx = DayIndex(data)
        XCTAssertTrue(idx.status(of: ex, on: day).done, "a workout counts")
        // Ticking by hand also counts.
        data.setSnapshot(ex.id, day: day, total: 0, workout: false)
        data.toggleTick(ex.id, day: day)
        XCTAssertTrue(DayIndex(data).status(of: ex, on: day).done)
    }

    func testStreaks() {
        var data = Defaults.newData()
        let diet = data.addCustomHabit(name: "Ate well", icon: "fork.knife", color: .mint, input: .tick, goal: 1, unit: "")!
        for day in ["2026-12-14", "2026-12-15", "2026-12-16"] { data.toggleTick(diet.id, day: day) }
        let idx = DayIndex(data)
        XCTAssertEqual(idx.streak(of: diet, today: "2026-12-17", calendar: cal), 3, "today not done yet")
        data.toggleTick(diet.id, day: "2026-12-17")
        XCTAssertEqual(DayIndex(data).streak(of: diet, today: "2026-12-17", calendar: cal), 4)
        XCTAssertEqual(DayIndex(data).streak(of: diet, today: "2026-12-19", calendar: cal), 0)
    }

    func testCustomHabitLimit() {
        var data = Defaults.newData()
        for i in 0..<3 {
            XCTAssertNotNil(data.addCustomHabit(name: "H\(i)", icon: "star", color: .pink, input: .tick, goal: 1, unit: ""))
        }
        XCTAssertNil(data.addCustomHabit(name: "H4", icon: "star", color: .pink, input: .tick, goal: 1, unit: ""))
        XCTAssertEqual(data.reminders.filter { $0.kind == .habit }.count, 3)
        data.settings.proUnlocked = true
        XCTAssertNotNil(data.addCustomHabit(name: "H4", icon: "star", color: .pink, input: .count, goal: 10, unit: "pages"))
        let first = data.habits.first { $0.kind == .custom }!
        data.archiveHabit(first.id)
        XCTAssertFalse(data.activeHabits.contains { $0.id == first.id })
    }

    // MARK: Reminders

    func testStepsReminderSkippedWhenDone() {
        var r = Defaults.reminder(.stepsBehind)
        r.isOn = true
        let planner = ReminderPlanner(calendar: cal, daysAhead: 3)
        let now = date(2026, 12, 17, 15, 0)
        let behind = HabitDayStatus(value: 5_230, goal: 8_000, done: false)
        var plan = planner.plan(reminders: [r], today: .init(steps: behind), now: now)
        XCTAssertEqual(plan.count, 3)
        XCTAssertEqual(plan[0].date, date(2026, 12, 17, 19, 0))
        XCTAssertTrue(plan[0].body.contains("5,230"))
        XCTAssertTrue(plan[0].body.contains("2,770"))
        XCTAssertFalse(plan[1].body.contains("5,230"), "later days use general text")

        let done = HabitDayStatus(value: 8_200, goal: 8_000, done: true)
        plan = planner.plan(reminders: [r], today: .init(steps: done), now: now)
        XCTAssertEqual(plan.count, 2)
        XCTAssertEqual(plan[0].date, date(2026, 12, 18, 19, 0))

        // Steps habit off: no steps reminders at all.
        plan = planner.plan(reminders: [r], today: .init(steps: nil), now: now)
        XCTAssertTrue(plan.isEmpty)
    }

    func testRemindersOffByDefaultPlanNothing() {
        let data = Defaults.newData()
        let plan = ReminderPlanner(calendar: cal).plan(
            reminders: data.reminders,
            today: .init(steps: HabitDayStatus(value: 0, goal: 8000, done: false),
                         water: HabitDayStatus(value: 0, goal: 2000, done: false)),
            now: date(2026, 12, 17, 8, 0))
        XCTAssertTrue(plan.isEmpty)
    }

    func testWaterWindowAndPastTimes() {
        var r = Defaults.reminder(.water)
        r.isOn = true
        let planner = ReminderPlanner(calendar: cal, daysAhead: 1)
        XCTAssertEqual(planner.times(of: r), [540, 660, 780, 900, 1020, 1140])
        let water = HabitDayStatus(value: 750, goal: 2000, done: false)
        let plan = planner.plan(reminders: [r], today: .init(water: water, waterProgress: "3 of 8 glasses"),
                                now: date(2026, 12, 17, 12, 30))
        XCTAssertEqual(plan.map { cal.component(.hour, from: $0.date) }, [13, 15, 17, 19])
        XCTAssertTrue(plan[0].body.contains("3 of 8 glasses"))
        let met = HabitDayStatus(value: 2000, goal: 2000, done: true)
        XCTAssertTrue(planner.plan(reminders: [r], today: .init(water: met), now: date(2026, 12, 17, 12, 30)).isEmpty)
    }

    func testWeekdaysAndCap() {
        var move = Defaults.reminder(.moveBreak)   // Mon–Fri, 10:00–18:00 hourly
        move.isOn = true
        let planner = ReminderPlanner(calendar: cal, daysAhead: 3)
        // Friday 2026-12-18 08:00 → Friday has 9, Sat/Sun none.
        let plan = planner.plan(reminders: [move], today: .init(), now: date(2026, 12, 18, 8, 0))
        XCTAssertEqual(plan.count, 9)
        XCTAssertTrue(plan.allSatisfy { cal.component(.weekday, from: $0.date) == 6 })

        var water = Defaults.reminder(.water)
        water.isOn = true
        water.intervalMinutes = 15
        let many = ReminderPlanner(calendar: cal, daysAhead: 7).plan(
            reminders: [water], today: .init(water: HabitDayStatus(value: 0, goal: 2000, done: false)),
            now: date(2026, 12, 17, 0, 0))
        XCTAssertEqual(many.count, ReminderPlanner.maxPending)
        XCTAssertEqual(Set(many.map(\.id)).count, many.count, "ids are unique")
    }

    func testHabitAndWeeklyReminders() {
        var data = Defaults.newData()
        let h = data.addCustomHabit(name: "Read", icon: "book", color: .purple, input: .tick, goal: 1, unit: "")!
        var r = data.reminders.first { $0.habitID == h.id }!
        r.isOn = true
        var weekly = Defaults.reminder(.weeklyReview)
        weekly.isOn = true
        let planner = ReminderPlanner(calendar: cal, daysAhead: 7)
        let now = date(2026, 12, 17, 9, 0)   // Thursday
        var plan = planner.plan(reminders: [r, weekly], today: .init(habits: [h.id: ("Read", true)]), now: now)
        XCTAssertEqual(plan.count, 6, "today skipped because done; weekly needs Pro")
        plan = planner.plan(reminders: [r, weekly], today: .init(habits: [h.id: ("Read", false)], proUnlocked: true), now: now)
        XCTAssertEqual(plan.count, 8)
        XCTAssertEqual(plan.filter { $0.kind == .weeklyReview }.count, 1)
    }

    // MARK: Store

    func testStoreRoundTripAndUpdate() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = HabitFileStore(directory: dir)
        var data = store.load()
        data.settings.onboarded = true
        data.logGlassOfWater(day: "2026-12-17", source: .app)
        try store.save(data)
        try store.update { $0.logGlassOfWater(day: "2026-12-17", source: .widget) }
        let back = store.load()
        XCTAssertTrue(back.settings.onboarded)
        XCTAssertEqual(back.logs.count, 2)
        XCTAssertEqual(back.habits.count, data.habits.count)

        // Unknown or missing fields don't break loading.
        let old = #"{"version":1,"habits":[],"settings":{"glassML":300}}"#
        try Data(old.utf8).write(to: store.url)
        let migrated = store.load()
        XCTAssertEqual(migrated.settings.glassML, 300)
        XCTAssertEqual(migrated.activeHabits.count, 3)

        // A broken file is moved aside, not lost.
        try Data("not json".utf8).write(to: store.url)
        _ = store.load()
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("habits.json.broken-") })
    }

    func testDetailTexts() {
        var data = Defaults.newData()
        let water = data.habit(.water)!
        let s = HabitDayStatus(value: 750, goal: 2000, done: false)
        XCTAssertEqual(data.detail(for: water, s), "3 of 8 glasses")
        data.settings.waterUnit = .millilitres
        XCTAssertEqual(data.detail(for: water, s), "750 of 2,000 ml")
        let steps = data.habit(.steps)!
        XCTAssertEqual(data.detail(for: steps, HabitDayStatus(value: 5230, goal: 8000, done: false)),
                       "5,230 of 8,000 steps")
    }

    func testFormat() {
        XCTAssertEqual(Format.whole(8000), "8,000")
        XCTAssertEqual(Format.whole(123), "123")
        XCTAssertEqual(Format.whole(1234567), "1,234,567")
        XCTAssertEqual(Format.compact(2), "2")
        XCTAssertEqual(Format.compact(1.5), "1.5")
        XCTAssertEqual(Format.compactThousands(950), "950")
        XCTAssertEqual(Format.compactThousands(5230), "5.2k")
        XCTAssertEqual(Format.compactThousands(8000), "8k")
        XCTAssertEqual(Format.compactThousands(12400), "12k")
    }

    // MARK: Widgets and Siri

    func testGlanceWaterAndSteps() {
        var data = Defaults.newData()
        let day = "2026-12-17"
        let i = data.habits.firstIndex { $0.kind == .steps }!
        data.habits[i].source = .health
        let stepsID = data.habits[i].id
        let when = date(2026, 12, 17, 9, 30)
        data.setSnapshot(stepsID, day: day, total: 5_230, at: when)
        _ = data.logGlassOfWater(day: day, source: .widget)
        _ = data.logGlassOfWater(day: day, source: .control)

        let g = Glance(data, day: day)
        XCTAssertEqual(g.water?.text, "2 of 8 glasses")
        XCTAssertEqual(g.water?.amount, "2")
        XCTAssertEqual(g.water?.done, false)
        XCTAssertEqual(g.steps?.amount, "5,230")
        XCTAssertEqual(g.stepsUpdated, when)
        XCTAssertEqual(g.waterSpoken, "Logged. That's 2 of 8 glasses today.")
        XCTAssertEqual(g.stepsSpoken, "You've walked 5,230 steps today, 2,770 to go to reach 8,000.")

        // Another day starts empty.
        let next = Glance(data, day: "2026-12-18")
        XCTAssertEqual(next.water?.value, 0)
        XCTAssertEqual(next.steps?.value, 0)
        XCTAssertNil(next.stepsUpdated)
    }

    func testGlanceGoalReachedAndHabitOff() {
        var data = Defaults.newData()
        let day = "2026-12-17"
        for _ in 0..<8 { _ = data.logGlassOfWater(day: day, source: .siri) }
        XCTAssertEqual(Glance(data, day: day).waterSpoken, "Logged. That's 8 of 8 glasses today, goal reached.")
        data.settings.waterUnit = .millilitres
        XCTAssertEqual(Glance(data, day: day).water?.text, "2,000 of 2,000 ml")

        let w = data.habits.firstIndex { $0.kind == .water }!
        data.habits[w].enabled = false
        let s = data.habits.firstIndex { $0.kind == .steps }!
        data.habits[s].enabled = false
        let g = Glance(data, day: day)
        XCTAssertNil(g.water)
        XCTAssertNil(g.steps)
        XCTAssertTrue(g.stepsSpoken.contains("aren't one of your habits"))
    }

    // MARK: Pro

    func testProHabitsHiddenWithoutPro() {
        var data = Defaults.newData()
        for i in data.habits.indices where data.habits[i].kind.isPro { data.habits[i].enabled = true }
        XCTAssertFalse(data.activeHabits.contains { $0.kind == .sleep })
        data.settings.proUnlocked = true
        XCTAssertEqual(data.activeHabits.map(\.kind), [.steps, .exercise, .water, .sleep])
    }

    func testTimerSplitsAtMidnight() {
        var data = Defaults.newData()
        let dev = Defaults.builtInHabit(.devTime, order: 9)!
        data.habits.append(dev)
        data.startTimer(dev.id, at: date(2026, 12, 17, 23, 30))
        data.startTimer(dev.id, at: date(2026, 12, 17, 23, 45))   // already running: ignored
        XCTAssertEqual(data.timers.count, 1)
        let minutes = data.stopTimer(dev.id, at: date(2026, 12, 18, 0, 50), calendar: cal)
        XCTAssertEqual(minutes, 80)
        XCTAssertTrue(data.timers.isEmpty)
        let idx = DayIndex(data)
        XCTAssertEqual(idx.manualTotal(dev.id, "2026-12-17"), 30)
        XCTAssertEqual(idx.manualTotal(dev.id, "2026-12-18"), 50)
        XCTAssertEqual(data.stopTimer(dev.id, at: Date(), calendar: cal), 0, "not running")

        // A forgotten timer adds at most 16 hours.
        data.startTimer(dev.id, at: date(2026, 12, 19, 8, 0))
        XCTAssertEqual(data.stopTimer(dev.id, at: date(2026, 12, 21, 8, 0), calendar: cal), 16 * 60)
    }

    func testTimerSurvivesSaving() throws {
        var data = Defaults.newData()
        let dev = Defaults.builtInHabit(.devTime, order: 9)!
        data.habits.append(dev)
        data.startTimer(dev.id, at: date(2026, 12, 17, 9, 0))
        let json = try HabitFileStore.makeEncoder().encode(data)
        let back = try HabitFileStore.makeDecoder().decode(AppData.self, from: json)
        XCTAssertEqual(back.timer(for: dev.id)?.start, date(2026, 12, 17, 9, 0))
    }

    func testSleepNightsMergeOverlaps() {
        let nights = SleepMath.hoursByDay([
            DateInterval(start: date(2026, 12, 16, 23, 0), end: date(2026, 12, 17, 3, 0)),
            DateInterval(start: date(2026, 12, 17, 2, 0), end: date(2026, 12, 17, 6, 30)),   // Watch overlap
            DateInterval(start: date(2026, 12, 17, 14, 0), end: date(2026, 12, 17, 14, 30)), // nap, same day
            DateInterval(start: date(2026, 12, 17, 22, 30), end: date(2026, 12, 18, 5, 30)),
        ], calendar: cal)
        XCTAssertEqual(nights["2026-12-17"]!, 8.0, accuracy: 0.001)
        XCTAssertEqual(nights["2026-12-18"]!, 7.0, accuracy: 0.001)
        // A sleep ending in the evening counts for the next day.
        let late = SleepMath.hoursByDay([DateInterval(start: date(2026, 12, 17, 18, 0), end: date(2026, 12, 17, 19, 0))], calendar: cal)
        XCTAssertEqual(late["2026-12-18"]!, 1.0, accuracy: 0.001)
    }

    func testWeekReview() {
        var data = Defaults.newData()
        let diet = data.addCustomHabit(name: "Ate well", icon: "fork.knife", color: .mint, input: .tick, goal: 1, unit: "")!
        let water = data.habit(.water)!
        let days = DayKey.range(endingAt: "2026-12-20", count: 7, calendar: cal)
        for d in days.prefix(5) { data.toggleTick(diet.id, day: d) }
        for d in days { for _ in 0..<8 { _ = data.logGlassOfWater(day: d, source: .app) } }
        data.toggleTick(diet.id, day: "2026-12-10")   // the week before

        let review = WeekReview(data, endingAt: "2026-12-20", calendar: cal)
        XCTAssertEqual(review.days.first, "2026-12-14")
        let dietRow = review.rows.first { $0.id == diet.id }!
        XCTAssertEqual(dietRow.daysDone, 5)
        XCTAssertEqual(dietRow.previousDaysDone, 1)
        XCTAssertEqual(dietRow.change, "4 more days than the week before")
        let waterRow = review.rows.first { $0.id == water.id }!
        XCTAssertEqual(waterRow.summary, "Average 8 glasses a day, goal met 7 of 7 days")
        XCTAssertEqual(review.perfectDays, 0, "steps and exercise weren't done")
        XCTAssertTrue(review.headline.hasPrefix("Water went best, 7 of 7 days."))
    }

    func testCSVExport() {
        var data = Defaults.newData()
        let diet = data.addCustomHabit(name: "Ate well", icon: "fork.knife", color: .mint, input: .tick, goal: 1, unit: "")!
        data.toggleTick(diet.id, day: "2026-12-16")
        data.setNote(diet.id, day: "2026-12-16", note: "dal, rice, \"salad\"")
        _ = data.logGlassOfWater(day: "2026-12-17", source: .widget)
        let csv = CSVExport.make(data)
        let lines = csv.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines[0], CSVExport.header)
        XCTAssertEqual(lines[1], "2026-12-16,Ate well,custom,1,,1,yes,\"dal, rice, \"\"salad\"\"\"")
        XCTAssertEqual(lines[2], "2026-12-17,Water,water,250,ml,2000,no,")
        XCTAssertEqual(lines.count, 3)
    }

    // MARK: Watch

    func testWatchSnapshotAndPendingTaps() {
        var data = Defaults.newData()
        _ = data.logGlassOfWater(day: "2026-12-17", source: .app)
        let snap = WatchSnapshot(data, day: "2026-12-17")
        XCTAssertFalse(snap.pro)
        XCTAssertEqual(snap.items.count, 3)          // Pro habits stay off the watch list
        XCTAssertEqual(snap.water(on: "2026-12-17", pending: [])?.text, "1 of 8 glasses")

        let tap = WatchTap(day: "2026-12-17")
        let old = WatchTap(day: "2026-12-16")
        let water = snap.water(on: "2026-12-17", pending: [tap, old])
        XCTAssertEqual(water?.amount, "2")          // yesterday's tap doesn't count today

        // Snapshot from yesterday: the phone's count is for another day.
        XCTAssertEqual(snap.water(on: "2026-12-18", pending: [])?.amount, "0")

        // Round trip through JSON, as it crosses to the watch.
        let decoded = WatchSnapshot.decode(snap.encoded()!)
        XCTAssertEqual(decoded, snap)
        XCTAssertEqual(WatchTap.decode(tap.encoded()!), tap)
    }

    func testWatchTapAppliedOnPhone() {
        var data = Defaults.newData()
        let tap = WatchTap(day: "2026-12-17")
        data.applyWatchTap(tap)
        let snap = WatchSnapshot(data, day: "2026-12-17", appliedTaps: [tap.id])
        // Confirmed taps aren't added twice.
        XCTAssertEqual(snap.water(on: "2026-12-17", pending: [tap])?.amount, "1")
        XCTAssertTrue(snap.unconfirmed([tap]).isEmpty)
        XCTAssertEqual(data.logs.last?.source, .watch)
        // Steps: the higher of Health on the watch and the phone's saved count.
        XCTAssertEqual(snap.steps(on: "2026-12-17", health: 4200)?.text, "4,200 of 8,000 steps")
        XCTAssertEqual(snap.steps(on: "2026-12-17", health: nil)?.amount, "0")
    }

    func testDemoData() {
        let data = Demo.data(today: "2026-12-17")
        XCTAssertEqual(data.activeHabits.count, 6)
        let review = WeekReview(data, endingAt: "2026-12-17")
        XCTAssertEqual(review.rows.count, 6)
        XCTAssertEqual(Glance(data, day: "2026-12-17").water?.text, "5 of 8 glasses")
    }
}

final class RetiredBuiltInsTests: XCTestCase {
    func testUnusedOnesGoAndUsedOnesAreArchivedWithHistory() throws {
        var data = AppData()
        data.version = 1
        for (i, kind) in [HabitKind.steps, .exercise, .diet, .water, .sleep, .devTime].enumerated() {
            data.habits.append(Defaults.builtInHabit(kind, order: i)!)
        }
        let diet = data.habits.first { $0.kind == .diet }!
        let dev = data.habits.first { $0.kind == .devTime }!
        data.toggleTick(diet.id, day: "2026-12-20")
        data.setNote(diet.id, day: "2026-12-20", note: "dal and salad")
        // Dev time has no history on this phone.

        // Round trip through the saved file format first, as an older build would have saved it.
        let json = try HabitFileStore.makeEncoder().encode(data)
        var loaded = try HabitFileStore.makeDecoder().decode(AppData.self, from: json)
        XCTAssertEqual(loaded.version, 1)
        XCTAssertTrue(Defaults.ensureBuiltIns(&loaded))
        XCTAssertEqual(loaded.version, 2)

        XCTAssertNil(loaded.habits.first { $0.id == dev.id }, "unused Dev time is removed")
        let kept = try XCTUnwrap(loaded.habits.first { $0.id == diet.id })
        XCTAssertEqual(kept.kind, .custom)
        XCTAssertTrue(kept.archived)
        XCTAssertEqual(kept.name, "Ate well")
        XCTAssertFalse(loaded.activeHabits.contains { $0.id == diet.id }, "off Today")
        XCTAssertTrue(DayIndex(loaded).status(of: kept, on: "2026-12-20").done, "history kept")
        XCTAssertEqual(loaded.note(diet.id, day: "2026-12-20"), "dal and salad")
        XCTAssertEqual(loaded.activeHabits.map(\.kind), [.steps, .exercise, .water])
        XCTAssertTrue(loaded.unarchiveHabit(diet.id), "can be restored")
        XCTAssertTrue(loaded.activeHabits.contains { $0.id == diet.id })

        // The retiring runs once only: after the restored habit gets its reminder, a later load changes nothing.
        Defaults.ensureBuiltIns(&loaded)
        XCTAssertFalse(Defaults.ensureBuiltIns(&loaded))
        XCTAssertNotNil(loaded.habits.first { $0.id == diet.id }, "still there after more loads")
    }

    func testDevTimeWithHistoryKeepsItsMinutes() {
        var data = AppData()
        data.version = 1
        var dev = Defaults.builtInHabit(.devTime, order: 0)!
        dev.enabled = true
        data.habits.append(dev)
        data.setTotal(dev.id, day: "2026-12-20", value: 45)
        data.startTimer(dev.id, at: Date())
        Defaults.ensureBuiltIns(&data)
        let kept = data.habits.first { $0.id == dev.id }!
        XCTAssertEqual(kept.kind, .custom)
        XCTAssertEqual(kept.input, .count)
        XCTAssertEqual(DayIndex(data).status(of: kept, on: "2026-12-20").value, 45)
        XCTAssertTrue(data.timers.isEmpty)
    }

    func testOldBackupRestoresWithoutLosingEntries() {
        var backup = AppData()
        backup.version = 1
        let diet = Defaults.builtInHabit(.diet, order: 0)!
        backup.habits.append(diet)
        backup.toggleTick(diet.id, day: "2026-12-01")
        let restored = Backup.restore(backup, over: Defaults.newData())
        XCTAssertEqual(restored.version, 2)
        let kept = restored.habits.first { $0.id == diet.id }!
        XCTAssertTrue(kept.archived)
        XCTAssertTrue(DayIndex(restored).status(of: kept, on: "2026-12-01").done)
    }

    func testFreshInstallHasNeither() {
        let data = Defaults.newData()
        XCTAssertNil(data.habit(.diet))
        XCTAssertNil(data.habit(.devTime))
        XCTAssertEqual(data.version, 2)
    }
}
