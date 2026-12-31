package app.tinystride.core

import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The Kotlin side of HabitCoreTests.swift. */
class HabitCoreTest {
    @Test fun dayKeys() {
        assertEquals("2026-12-17", DayKey.key(dec(17, 23, 59), india))
        assertEquals("2026-12-18", DayKey.key(dec(18), india))
        assertEquals("2025-12-31", DayKey.adding(-1, "2026-01-01"))
        assertEquals("2028-02-29", DayKey.adding(1, "2028-02-28"))
        assertEquals(listOf("2026-12-15", "2026-12-16", "2026-12-17"), DayKey.range("2026-12-17", 3))
        assertEquals(5, DayKey.weekday("2026-12-17"))   // a Thursday
    }

    @Test fun newDataHasBuiltInsAndRemindersOff() {
        val data = Defaults.newData()
        assertEquals(listOf(HabitKind.steps, HabitKind.exercise, HabitKind.water), data.activeHabits.map { it.kind })
        assertFalse(data.habit(HabitKind.sleep)!!.enabled)
        assertEquals(6, data.reminders.size)
        assertTrue(data.reminders.none { it.isOn })
        assertFalse(Defaults.ensureBuiltIns(data))
        assertEquals(2, data.version)
        assertNull(data.habit(HabitKind.diet))
        assertNull(data.habit(HabitKind.devTime))
    }

    @Test fun waterAndTicks() {
        val data = Defaults.newData()
        val day = decKey(17)
        val water = data.habit(HabitKind.water)!!
        repeat(7) { data.logGlassOfWater(day, LogSource.app) }
        var s = DayIndex(data).status(water, day)
        assertEquals(1750.0, s.value)
        assertFalse(s.done)
        assertEquals(250.0, s.remaining)
        data.logGlassOfWater(day, LogSource.widget)
        s = DayIndex(data).status(water, day)
        assertTrue(s.done)
        assertEquals(1.0, s.fraction)
        data.undoLast(water.id, day)
        assertFalse(DayIndex(data).status(water, day).done)

        val diet = data.ateWell()
        data.toggleTick(diet.id, day)
        assertTrue(DayIndex(data).status(diet, day).done)
        data.setNote(diet.id, day, "  dal and salad ")
        assertEquals("dal and salad", data.note(diet.id, day))
        data.toggleTick(diet.id, day)
        assertFalse(DayIndex(data).status(diet, day).done)
        assertEquals("dal and salad", data.note(diet.id, day), "unticking keeps the note")
    }

    @Test fun stepsAndExerciseFromHealth() {
        val data = Defaults.newData()
        val day = decKey(17)
        val steps = data.habit(HabitKind.steps)!!.copy(source = HabitSource.health)
        val ex = data.habit(HabitKind.exercise)!!.copy(source = HabitSource.health)
        data.setSnapshot(steps.id, day, 8100.0)
        data.setSnapshot(ex.id, day, 12.0)
        assertTrue(DayIndex(data).status(steps, day).done)
        assertFalse(DayIndex(data).status(ex, day).done)
        data.setSnapshot(ex.id, day, 12.0, workout = true)
        assertTrue(DayIndex(data).status(ex, day).done, "a workout counts")
        data.setSnapshot(ex.id, day, 0.0)
        data.toggleTick(ex.id, day)
        assertTrue(DayIndex(data).status(ex, day).done, "ticking by hand also counts")
        assertEquals(2, data.snapshots.size)
    }

    @Test fun historyStaysWhenThePhoneStopsCounting() {
        val data = Defaults.newData()
        val steps = data.habit(HabitKind.steps)!!.id
        val ex = data.habit(HabitKind.exercise)!!.id
        for (id in listOf(steps, ex)) data.updateHabit(id) { it.copy(source = HabitSource.health) }
        data.setSnapshot(steps, decKey(16), 9000.0)
        data.setSnapshot(ex, decKey(15), 10.0)
        data.setSnapshot(ex, decKey(16), 45.0, workout = true)
        data.typeByHand(HabitKind.steps)
        data.typeByHand(HabitKind.exercise)
        data.typeByHand(HabitKind.exercise)
        val index = DayIndex(data)
        assertEquals(9000.0, index.status(data.habit(HabitKind.steps)!!, decKey(16)).value)
        assertTrue(index.status(data.habit(HabitKind.exercise)!!, decKey(16)).done)
        assertFalse(index.status(data.habit(HabitKind.exercise)!!, decKey(15)).done)
        assertEquals(2, data.logs.size)
    }

    @Test fun streaks() {
        val data = Defaults.newData()
        val diet = data.ateWell()
        for (d in 14..16) data.toggleTick(diet.id, decKey(d))
        assertEquals(3, DayIndex(data).streak(diet, decKey(17)), "today not done yet")
        data.toggleTick(diet.id, decKey(17))
        assertEquals(4, DayIndex(data).streak(diet, decKey(17)))
        assertEquals(0, DayIndex(data).streak(diet, decKey(19)))
    }

    @Test fun customHabitLimit() {
        val data = Defaults.newData()
        fun add(name: String) = data.addCustomHabit(name, "star", HabitColor.pink, InputType.tick, 1.0, "")
        repeat(3) { assertNotNull(add("H$it")) }
        assertNull(add("H4"))
        assertEquals(3, data.reminders.count { it.kind == ReminderKind.habit })
        data.settings = data.settings.copy(proUnlocked = true)
        assertNotNull(add("H4"))
        val first = data.habits.first { it.kind == HabitKind.custom }
        data.archiveHabit(first.id)
        assertTrue(data.activeHabits.none { it.id == first.id })
    }

    // MARK: Reminders

    @Test fun stepsReminderSkippedWhenDone() {
        val r = Defaults.reminder(ReminderKind.stepsBehind).copy(isOn = true)
        val planner = ReminderPlanner(india, 3)
        val now = dec(17, 15)
        val behind = HabitDayStatus(5230.0, 8000.0, false)
        var plan = planner.plan(listOf(r), ReminderPlanner.TodayState(steps = behind), now)
        assertEquals(3, plan.size)
        assertEquals(dec(17, 19), plan[0].date)
        assertEquals("You're at 5,230 steps, 2,770 to go to reach 8,000. A short walk gets you there.", plan[0].body)
        assertFalse(plan[1].body.contains("5,230"), "later days use general text")
        plan = planner.plan(listOf(r), ReminderPlanner.TodayState(steps = HabitDayStatus(8200.0, 8000.0, true)), now)
        assertEquals(listOf(dec(18, 19), dec(19, 19)), plan.map { it.date })
        assertTrue(planner.plan(listOf(r), ReminderPlanner.TodayState(), now).isEmpty(), "steps habit off")
    }

    @Test fun remindersOffByDefaultPlanNothing() {
        assertTrue(ReminderPlanner.everything(Defaults.newData(), dec(17, 8), india).isEmpty())
    }

    @Test fun waterWindowAndPastTimes() {
        val r = Defaults.reminder(ReminderKind.water).copy(isOn = true)
        val planner = ReminderPlanner(india, 1)
        assertEquals(listOf(540, 660, 780, 900, 1020, 1140), planner.times(r))
        val water = HabitDayStatus(750.0, 2000.0, false)
        val plan = planner.plan(listOf(r), ReminderPlanner.TodayState(water = water, waterProgress = "3 of 8 glasses"), dec(17, 12, 30))
        assertEquals(listOf(13, 15, 17, 19), plan.map { it.date.hour })
        assertContains(plan[0].body, "3 of 8 glasses")
        val met = ReminderPlanner.TodayState(water = HabitDayStatus(2000.0, 2000.0, true))
        assertTrue(planner.plan(listOf(r), met, dec(17, 12, 30)).isEmpty())
    }

    @Test fun weekdaysAndCap() {
        val move = Defaults.reminder(ReminderKind.moveBreak).copy(isOn = true)   // Mon–Fri, 10:00–18:00 hourly
        // Friday 8 AM: Friday has 9, Saturday and Sunday none.
        val plan = ReminderPlanner(india, 3).plan(listOf(move), ReminderPlanner.TodayState(), dec(18, 8))
        assertEquals(9, plan.size)
        assertTrue(plan.all { it.date.weekday == 6 })
        val water = Defaults.reminder(ReminderKind.water).copy(isOn = true, intervalMinutes = 15)
        val many = ReminderPlanner(india, 7).plan(listOf(water),
            ReminderPlanner.TodayState(water = HabitDayStatus(0.0, 2000.0, false)), dec(17))
        assertEquals(ReminderPlanner.maxPending, many.size)
        assertEquals(many.size, many.map { it.id }.toSet().size, "ids are unique")
    }

    @Test fun habitAndWeeklyReminders() {
        val data = Defaults.newData()
        val h = data.addCustomHabit("Read", "book", HabitColor.purple, InputType.tick, 1.0, "")!!
        val r = data.reminders.first { it.habitID == h.id }.copy(isOn = true)
        val weekly = Defaults.reminder(ReminderKind.weeklyReview).copy(isOn = true)
        val planner = ReminderPlanner(india, 7)
        fun state(done: Boolean, pro: Boolean) =
            ReminderPlanner.TodayState(habits = mapOf(h.id to ReminderPlanner.HabitToday("Read", done)), proUnlocked = pro)
        assertEquals(6, planner.plan(listOf(r, weekly), state(true, false), dec(17, 9)).size, "today done; weekly needs Pro")
        val plan = planner.plan(listOf(r, weekly), state(false, true), dec(17, 9))
        assertEquals(8, plan.size)
        assertEquals(1, plan.count { it.kind == ReminderKind.weeklyReview })
    }

    @Test fun alarmFlag() {
        val bedtime = Defaults.reminder(ReminderKind.bedtime).copy(isOn = true, ringsAsAlarm = true)
        val water = Defaults.reminder(ReminderKind.water).copy(isOn = true, ringsAsAlarm = true)
        val state = ReminderPlanner.TodayState(water = HabitDayStatus(0.0, 8.0, false))
        val plan = ReminderPlanner(india, 1).plan(listOf(bedtime, water), state, dec(17, 6))
        assertTrue(plan.first { it.kind == ReminderKind.bedtime }.alarm)
        assertTrue(plan.filter { it.kind == ReminderKind.water }.none { it.alarm }, "not for repeating reminders")
    }

    // MARK: Store

    @Test fun storeRoundTrip() {
        val dir = Files.createTempDirectory("store").toFile()
        val store = HabitFileStore(dir)
        val data = store.load()
        data.settings = data.settings.copy(onboarded = true)
        data.logGlassOfWater(decKey(17), LogSource.app)
        store.save(data)
        val back = store.load()
        assertTrue(back.settings.onboarded)
        assertEquals(1, back.logs.size)
        assertEquals(data.habits.map { it.id }, back.habits.map { it.id })

        // Unknown or missing fields don't break loading.
        store.file.writeText("""{"version":1,"habits":[],"settings":{"glassML":300},"later":{"x":1}}""")
        val old = store.load()
        assertEquals(300.0, old.settings.glassML)
        assertEquals(3, old.activeHabits.size)

        // A broken file is moved aside, not lost.
        for (text in listOf("not json", """{"version":2,"logs":[{"habitID":"x","day":"2026-12-01","value":1,"time":"soon","id":"y"}]}""")) {
            store.file.writeText(text)
            assertEquals(3, store.load().activeHabits.size)
            assertTrue(dir.listFiles()!!.any { it.name.startsWith("habits.json.broken-") && it.readText() == text })
        }
    }

    @Test fun changesNeverLeakIntoTheOldCopy() {
        val data = Demo.data(decKey(17), india)
        val before = Codec.encode(data)
        val copy = data.copyForChange()
        copy.toggleTick(copy.habits.first { it.name == "Stretch" }.id, decKey(17))
        copy.medicines.mark(copy.medicines.medicines[0].id, decKey(17), TimeOfDay(21), DoseMark.taken)
        copy.cycle.startPeriod(decKey(17), decKey(17))
        copy.cycle.enabled = false
        copy.settings = copy.settings.copy(glassML = 1.0)
        copy.deleteHabit(copy.habits.first { it.name == "Read 20 pages" }.id)
        assertEquals(before, Codec.encode(data))
    }

    @Test fun detailTexts() {
        val data = Defaults.newData()
        val water = data.habit(HabitKind.water)!!
        val s = HabitDayStatus(750.0, 2000.0, false)
        assertEquals("3 of 8 glasses", data.detail(water, s))
        data.settings = data.settings.copy(waterUnit = WaterUnit.millilitres)
        assertEquals("750 of 2,000 ml", data.detail(water, s))
        assertEquals("5,230 of 8,000 steps", data.detail(data.habit(HabitKind.steps)!!, HabitDayStatus(5230.0, 8000.0, false)))
    }

    @Test fun format() {
        assertEquals("8,000", Format.whole(8000.0))
        assertEquals("123", Format.whole(123.0))
        assertEquals("1,234,567", Format.whole(1234567.0))
        assertEquals("-1,235", Format.whole(-1234.5))
        assertEquals("2", Format.compact(2.0))
        assertEquals("1.5", Format.compact(1.5))
        assertEquals("950", Format.compactThousands(950.0))
        assertEquals("5.2k", Format.compactThousands(5230.0))
        assertEquals("8k", Format.compactThousands(8000.0))
        assertEquals("12k", Format.compactThousands(12400.0))
    }

    // MARK: Widgets

    @Test fun glanceWaterAndSteps() {
        val data = Defaults.newData()
        val day = decKey(17)
        val steps = data.habit(HabitKind.steps)!!.id
        data.updateHabit(steps) { it.copy(source = HabitSource.health) }
        data.setSnapshot(steps, day, 5230.0, at = dec(17, 9, 30))
        data.logGlassOfWater(day, LogSource.widget)
        data.logGlassOfWater(day, LogSource.control)
        val g = Glance.of(data, day, zone = india)
        assertEquals("2 of 8 glasses", g.water?.text)
        assertEquals("5,230", g.steps?.amount)
        assertEquals(dec(17, 9, 30), g.stepsUpdated)
        assertEquals("Logged. That's 2 of 8 glasses today.", g.waterLogged)
        val next = Glance.of(data, decKey(18), zone = india)
        assertEquals(0.0, next.water?.value)
        assertNull(next.stepsUpdated)
        repeat(6) { data.logGlassOfWater(day, LogSource.app) }
        assertEquals("Logged. That's 8 of 8 glasses today, goal reached.", Glance.of(data, day).waterLogged)
        data.updateHabit(data.habit(HabitKind.water)!!.id) { it.copy(enabled = false) }
        data.updateHabit(steps) { it.copy(enabled = false) }
        val off = Glance.of(data, day)
        assertNull(off.water)
        assertNull(off.steps)
    }

    // MARK: Pro

    @Test fun proHabitsHiddenWithoutPro() {
        val data = Defaults.newData()
        data.habits = data.habits.map { if (it.kind.isPro) it.copy(enabled = true) else it }
        assertTrue(data.activeHabits.none { it.kind == HabitKind.sleep })
        data.settings = data.settings.copy(proUnlocked = true)
        assertTrue(data.activeHabits.any { it.kind == HabitKind.sleep })
    }

    @Test fun timerSplitsAtMidnight() {
        val data = Defaults.newData()
        val dev = Defaults.builtInHabit(HabitKind.devTime, 9)!!
        data.habits += dev
        data.startTimer(dev.id, dec(17, 23, 30))
        data.startTimer(dev.id, dec(17, 23, 45))   // already running: ignored
        assertEquals(1, data.timers.size)
        assertEquals(80.0, data.stopTimer(dev.id, dec(18, 0, 50), india))
        assertEquals(30.0, DayIndex(data).manualTotal(dev.id, decKey(17)))
        assertEquals(50.0, DayIndex(data).manualTotal(dev.id, decKey(18)))
        assertEquals(0.0, data.stopTimer(dev.id, dec(18, 1), india), "not running")
        // A forgotten timer adds at most 16 hours.
        data.startTimer(dev.id, dec(19, 8))
        assertEquals(960.0, data.stopTimer(dev.id, dec(21, 8), india))
    }

    @Test fun sleepNightsMergeOverlaps() {
        val nights = SleepMath.hoursByDay(listOf(
            Interval(dec(16, 23), dec(17, 3)),
            Interval(dec(17, 2), dec(17, 6, 30)),        // overlap
            Interval(dec(17, 14), dec(17, 14, 30)),      // nap, same day
            Interval(dec(17, 22, 30), dec(18, 5, 30)),
        ), india)
        assertEquals(8.0, nights[decKey(17)]!!, 0.001)
        assertEquals(7.0, nights[decKey(18)]!!, 0.001)
        // A sleep ending in the evening counts for the next day.
        assertEquals(1.0, SleepMath.hoursByDay(listOf(Interval(dec(17, 18), dec(17, 19))), india)[decKey(18)]!!, 0.001)
    }

    @Test fun weekReview() {
        val data = Defaults.newData()
        val diet = data.ateWell()
        val water = data.habit(HabitKind.water)!!
        val days = DayKey.range(decKey(20), 7)
        days.take(5).forEach { data.toggleTick(diet.id, it) }
        days.forEach { d -> repeat(8) { data.logGlassOfWater(d, LogSource.app) } }
        data.toggleTick(diet.id, decKey(10))   // the week before
        val review = WeekReview.of(data, decKey(20))
        assertEquals(decKey(14), review.days.first())
        val dietRow = review.rows.first { it.id == diet.id }
        assertEquals(5, dietRow.daysDone)
        assertEquals("4 more days than the week before", dietRow.change)
        assertEquals("Average 8 glasses a day, goal met 7 of 7 days", review.rows.first { it.id == water.id }.summary)
        assertEquals(0, review.perfectDays, "steps and exercise weren't done")
        assertTrue(review.headline.startsWith("Water went best, 7 of 7 days."))
    }

    @Test fun csvExport() {
        val data = Defaults.newData()
        val diet = data.ateWell()
        data.toggleTick(diet.id, decKey(16))
        data.setNote(diet.id, decKey(16), "dal, rice, \"salad\"")
        data.logGlassOfWater(decKey(17), LogSource.widget)
        assertEquals(listOf(CSVExport.header, "2026-12-16,Ate well,custom,1,,1,yes,\"dal, rice, \"\"salad\"\"\"",
            "2026-12-17,Water,water,250,ml,2000,no,", ""), CSVExport.make(data).split("\n"))
    }

    // MARK: Retired built-ins

    @Test fun unusedOnesGoAndUsedOnesAreArchivedWithHistory() {
        val data = AppData(version = 1)
        val kinds = listOf(HabitKind.steps, HabitKind.exercise, HabitKind.diet, HabitKind.water, HabitKind.sleep, HabitKind.devTime)
        data.habits = kinds.mapIndexed { i, k -> Defaults.builtInHabit(k, i)!! }
        val diet = data.habit(HabitKind.diet)!!
        val dev = data.habit(HabitKind.devTime)!!
        data.toggleTick(diet.id, decKey(20))
        data.setNote(diet.id, decKey(20), "dal and salad")

        val loaded = Codec.decode(Codec.encode(data))
        assertTrue(Defaults.ensureBuiltIns(loaded))
        assertEquals(2, loaded.version)
        assertTrue(loaded.habits.none { it.id == dev.id }, "unused Dev time is removed")
        val kept = loaded.habits.first { it.id == diet.id }
        assertEquals(HabitKind.custom, kept.kind)
        assertTrue(kept.archived)
        assertTrue(DayIndex(loaded).status(kept, decKey(20)).done, "history kept")
        assertEquals("dal and salad", loaded.note(diet.id, decKey(20)))
        assertTrue(loaded.unarchiveHabit(diet.id))
        assertTrue(loaded.activeHabits.any { it.id == diet.id })
        Defaults.ensureBuiltIns(loaded)
        assertFalse(Defaults.ensureBuiltIns(loaded))
    }

    @Test fun devTimeWithHistoryKeepsItsMinutes() {
        val data = AppData(version = 1)
        val dev = Defaults.builtInHabit(HabitKind.devTime, 0)!!.copy(enabled = true)
        data.habits += dev
        data.setTotal(dev.id, decKey(20), 45.0)
        data.startTimer(dev.id)
        Defaults.ensureBuiltIns(data)
        val kept = data.habits.first { it.id == dev.id }
        assertEquals(InputType.count, kept.input)
        assertEquals(45.0, DayIndex(data).status(kept, decKey(20)).value)
        assertTrue(data.timers.isEmpty())
    }

    @Test fun deleteAndArchive() {
        val data = Defaults.newData()
        val gym = data.addCustomHabit("Gym", "dumbbell", HabitColor.blue, InputType.tick, 1.0, "")!!
        data.toggleTick(gym.id, decKey(17))
        data.archiveHabit(gym.id)
        assertTrue(data.unarchiveHabit(gym.id))
        data.deleteHabit(gym.id)
        assertTrue(data.habits.none { it.id == gym.id } && data.logs.isEmpty() && data.reminders.none { it.habitID == gym.id })
        data.deleteHabit(data.habit(HabitKind.water)!!.id)
        assertNotNull(data.habit(HabitKind.water), "built-ins stay")
    }

    @Test fun dailyLinesAreTheApprovedOnes() {
        val swift = File("../../Packages/HabitCore/Sources/HabitCore/DailyLines.swift").readText()
        assertEquals(Regex("""^ {8}"(.*)",$""", RegexOption.MULTILINE).findAll(swift).map { it.groupValues[1] }.toList(), DailyLines.lines)
    }
}
