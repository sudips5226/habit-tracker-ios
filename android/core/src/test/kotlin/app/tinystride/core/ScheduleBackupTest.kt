package app.tinystride.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** The Kotlin side of ScheduleAndBackupTests, DailyNoteTests, DashboardTests, ReportTests and InsightsTests. */
class ScheduleBackupTest {
    /** A tick habit made on 1 Nov 2026, ticked on the given December days. 17 Dec 2026 is a Thursday. */
    private fun tickHabit(schedule: HabitSchedule, vararg days: Int): Pair<AppData, Habit> {
        val data = Defaults.newData()
        val id = data.addCustomHabit("Gym", "dumbbell.fill", HabitColor.red, InputType.tick, 1.0, "")!!.id
        data.updateHabit(id) { it.copy(schedule = schedule, created = at(2026, 11, 1)) }
        days.forEach { data.toggleTick(id, decKey(it)) }
        return data to data.habits.first { it.id == id }
    }

    private fun streak(d: AppData, h: Habit) = DayIndex(d).streak(h, decKey(17), 2, india)

    @Test fun weekdayScheduleSkipsRestDays() {
        val monWedFri = HabitSchedule.on(setOf(2, 4, 6))
        val (data, habit) = tickHabit(monWedFri, 4, 7, 9, 11, 14, 16)
        assertEquals(6, streak(data, habit))
        assertEquals(1, streak(data, habit.copy(schedule = HabitSchedule.daily)))
        val index = DayIndex(data)
        assertTrue(index.scheduleDay(habit, decKey(17), decKey(17), 2).isRest)
        assertFalse(index.scheduleDay(habit, decKey(18), decKey(17), 2).isRest)
        val (missed, h2) = tickHabit(monWedFri, 7, 9, 14, 16)
        assertEquals(2, streak(missed, h2), "missing a planned Friday breaks it")
        assertEquals("Mon, Wed, Fri", monWedFri.describe())
        assertEquals("Weekdays", HabitSchedule.on((2..6).toSet()).describe())
        assertEquals(HabitSchedule.daily, HabitSchedule.on(emptySet()).effective)
    }

    @Test fun timesPerWeek() {
        val (data, habit) = tickHabit(HabitSchedule.perWeek(4), 7, 8, 10, 12, 14, 16)
        assertEquals(6, streak(data, habit))
        val index = DayIndex(data)
        val today = index.scheduleDay(habit, decKey(17), decKey(17), 2)
        assertEquals(ScheduleDay(false, 2, 4), today)
        assertEquals("Not done yet · 2 of 4 this week",
            data.detail(habit, index.status(habit, decKey(17)), index, decKey(17), decKey(17)))
        val (short, h2) = tickHabit(HabitSchedule.perWeek(4), 7, 8, 10, 14, 16)
        assertEquals(2, streak(short, h2))
        val (met, h3) = tickHabit(HabitSchedule.perWeek(2), 14, 15)
        assertFalse(met.isPlanned(h3, decKey(17), DayIndex(met), decKey(17)), "the week's target is met")
    }

    @Test fun remindersSkipRestWeekdays() {
        val (data, habit) = tickHabit(HabitSchedule.on(setOf(2, 4, 6)))
        data.reminders = data.reminders.map { if (it.habitID == habit.id) it.copy(isOn = true) else it }
        val plan = ReminderPlanner(india, 7).plan(data.reminders, ReminderPlanner.todayState(data, dec(17, 9), india), dec(17, 9))
        assertEquals(setOf(2, 4, 6), plan.map { it.date.weekday }.toSet())
    }

    @Test fun weekReviewCountsRestDays() {
        val (data, habit) = tickHabit(HabitSchedule.on(setOf(2, 4, 6)), 14, 16)
        data.habits = data.habits.map { if (it.id == habit.id) it else it.copy(enabled = false) }
        val row = WeekReview.of(data, decKey(17)).rows.single()
        assertEquals("2 of 3 planned days", row.doneText)
        assertEquals(4, row.days.count { it.rest })
    }

    @Test fun backupRoundTripKeepsThisPhonesPro() {
        val data = Demo.data(decKey(17), india)
        data.settings = data.settings.copy(proUnlocked = false)
        val raw = Backup.make(data)
        val read = Backup.read(raw)
        assertEquals(Codec.encode(data), Codec.encode(read))
        val phone = Defaults.newData()
        phone.settings = phone.settings.copy(proUnlocked = true)
        val restored = Backup.restore(read, phone)
        assertTrue(restored.settings.proUnlocked)
        assertEquals(data.logs.size, restored.logs.size)
        fun problem(text: String) = assertFailsWith<Backup.Failure> { Backup.read(text) }.problem
        assertEquals(Backup.Problem.notABackup, problem("""{"hello":1}"""))
        assertEquals(Backup.Problem.notABackup, problem("hello"))
        assertEquals(Backup.Problem.notABackup, problem("[1]"))
        assertEquals(Backup.Problem.newerVersion, problem(raw.replace(Regex("\"version\": 2(,?)\\s*\"exported\""), "\"version\": 99$1 \"exported\"")))
    }

    @Test fun oldBackupRestoresWithoutLosingEntries() {
        val backup = AppData(version = 1)
        val diet = Defaults.builtInHabit(HabitKind.diet, 0)!!
        backup.habits += diet
        backup.toggleTick(diet.id, decKey(1))
        val restored = Backup.restore(backup, Defaults.newData())
        val kept = restored.habits.first { it.id == diet.id }
        assertTrue(kept.archived && DayIndex(restored).status(kept, decKey(1)).done)
    }

    @Test fun csvImportRebuildsHistory() {
        val csv = CSVExport.make(Demo.data(decKey(17), india))
        val fresh = Defaults.newData()
        fresh.habits = fresh.habits.map { it.copy(enabled = true) }
        val result = CSVImport.merge(csv, fresh)
        assertEquals(listOf("Read 20 pages", "Stretch"), result.habitsAdded)
        assertTrue(result.daysAdded > 50)
        assertEquals(0, result.daysSkipped)
        assertEquals(csv, CSVExport.make(fresh))
        val again = CSVImport.merge(csv, fresh)
        assertEquals(0, again.daysAdded)
        assertEquals(result.daysAdded, again.daysSkipped)
        assertEquals(csv, CSVExport.make(fresh))
        assertEquals(listOf(listOf("a", "b, c", "say \"hi\""), listOf("1", "2", "3")),
            CSVImport.parse("a,\"b, c\",\"say \"\"hi\"\"\"\n1,2,3"))
        assertFailsWith<Backup.Failure> { CSVImport.merge("nothing,here\n1,2", fresh) }
    }

    // MARK: Daily line and note

    @Test fun linesGoInOrderAndStartAgain() {
        assertEquals(31, DailyLines.lines.size)
        assertEquals(DailyLines.lines[0], DailyLines.line(decKey(30), decKey(30)))
        assertEquals(DailyLines.lines[1], DailyLines.line(decKey(31), decKey(30)))
        assertEquals(DailyLines.lines[0], DailyLines.line("2027-01-30", decKey(30)), "day 32 is line 1 again")
        assertEquals(null, DailyLines.line(decKey(30), decKey(30), emptyList()))
    }

    private fun AppData.fullWater(days: IntRange) =
        days.forEach { log(habit(HabitKind.water)!!.id, 2000.0, decKey(it)) }

    @Test fun progressNotes() {
        assertEquals(null, ProgressNote.note(Defaults.newData(), decKey(20), india))
        val data = Defaults.newData()
        data.fullWater(10..19)
        val note = ProgressNote.note(data, decKey(20), india)
        assertTrue("Water: 10 days in a row up to yesterday." in ProgressNote.candidates(data, decKey(20), india))
        data.fullWater(20..20)
        assertEquals(note, ProgressNote.note(data, decKey(20), india), "the note doesn't change when today is ticked")
        val best = Defaults.newData()
        best.fullWater(1..3)
        best.fullWater(6..15)
        assertTrue("10 days of water in a row up to yesterday, your best yet." in ProgressNote.candidates(best, decKey(16), india))
        val (gym, _) = tickHabit(HabitSchedule.on(setOf(2, 4, 6)), 7, 9, 11, 14, 16)
        val all = ProgressNote.candidates(gym, decKey(17), india)
        assertTrue("Gym: 5 planned days in a row up to yesterday." in all, "$all")
        assertTrue(all.none { it.lowercase().contains("miss") })
    }

    @Test fun noteNotRepeatedTwoDaysRunning() {
        val data = Defaults.newData()
        data.fullWater(1..25)
        val exercise = data.habit(HabitKind.exercise)!!.id
        for (d in 1..25) data.toggleTick(exercise, decKey(d))
        val notes = (10..24).map { ProgressNote.note(data, decKey(it), india)!! }
        assertTrue(notes.zipWithNext().all { it.first != it.second })
    }

    // MARK: Dashboard

    @Test fun ringMatchesGlanceEvenWithDoses() {
        val day = decKey(30)
        val data = Demo.data(day, india)
        val med = Medicine(name = "Sample", times = listOf(TimeOfDay(9)), startDay = day)
        data.medicines.save(med)
        data.medicines.mark(med.id, day, TimeOfDay(9), DoseMark.taken)
        val p = DashboardProgress.of(data, DayIndex(data), day)
        assertEquals(DashboardProgress(6, 2, 0), p)
        val g = Glance.of(data, day, zone = india)
        assertEquals(2 to 6, g.habitsDone to g.habitsPlanned)
    }

    @Test fun waterFillRespectsGoalAndGlassSize() {
        fun fill(value: Double, goal: Double, size: Double) = DashboardProgress.glasses(HabitDayStatus(value, goal, value >= goal), size)
        assertEquals(listOf(1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0), fill(1250.0, 2000.0, 250.0))
        assertEquals(listOf(1.0, 0.5, 0.0), fill(375.0, 750.0, 250.0))
        assertEquals(null, fill(0.0, 2000.0, 300.0))
        assertEquals(null, fill(0.0, 3000.0, 250.0))
        assertEquals(null, fill(0.0, 2000.0, 0.0))
    }

    // MARK: Insights

    private val today = decKey(31)

    private fun started(daysAgo: Int): AppData {
        val data = Defaults.newData()
        data.habits = data.habits.map { it.copy(created = DayKey.start(DayKey.adding(-daysAgo, today), india)!!) }
        return data
    }

    private fun insight(d: AppData, kind: Insight.Kind) = Insights.all(d, DayIndex(d), today, india).firstOrNull { it.kind == kind }
    private fun lastDays(n: Int) = DayKey.range(decKey(30), n)

    @Test fun eachSaysNotEnoughDaysUntilItCan() {
        val d = started(5)
        for (kind in listOf(Insight.Kind.weakSpot, Insight.Kind.week, Insight.Kind.goal)) {
            val i = insight(d, kind)!!
            assertFalse(i.ready)
            assertTrue(i.lines[0].startsWith("Not enough days yet.") && i.lines[0].contains("5 so far"))
        }
        assertEquals(null, insight(d, Insight.Kind.medicines))
    }

    @Test fun insightsFindWhatStandsOut() {
        val d = started(60)
        val water = d.habit(HabitKind.water)!!.id
        for (day in lastDays(56)) if (DayKey.weekday(day) != 1) d.log(water, 2000.0, day)
        val weak = insight(d, Insight.Kind.weakSpot)!!
        assertEquals("Water is done least on Sundays.", weak.lines[0])
        assertTrue(weak.lines[1].contains("0 of 8 planned Sundays"))

        val w = started(20)
        val w2 = w.habit(HabitKind.water)!!.id
        (lastDays(14).takeLast(7) + lastDays(14).take(3)).forEach { w.log(w2, 2000.0, it) }
        assertTrue("Up the most: Water, 7 days against 3." in insight(w, Insight.Kind.week)!!.lines)

        val g = started(20)
        val g2 = g.habit(HabitKind.water)!!.id
        lastDays(14).forEachIndexed { n, day -> g.log(g2, if (n % 7 == 0) 2000.0 else 1250.0, day) }
        val goal = insight(g, Insight.Kind.goal)!!
        assertEquals(1250.0, goal.suggestedGoal)
        assertEquals("5 glasses", goal.suggestedGoalText)
        assertTrue(goal.lines[0].startsWith("Water reached 8 glasses on 2 of the last 14 planned days"))
    }

    @Test fun medicineInsight() {
        val d = started(20)
        val m = Medicine(name = "Iron", times = listOf(TimeOfDay(8), TimeOfDay(20)), startDay = DayKey.adding(-14, today),
            stock = 30.0, courseDays = 30)
        d.medicines.save(m)
        for (day in lastDays(14)) d.medicines.mark(m.id, day, TimeOfDay(8), DoseMark.taken, DayKey.at(day, TimeOfDay(8, 10), india)!!)
        val i = insight(d, Insight.Kind.medicines)!!
        assertTrue(i.lines[0].contains("14 of 28 doses marked taken, 14 of them within the follow-up time"))
        assertEquals("Evening doses were left unmarked most: 14 of 14.", i.lines[1])
        assertTrue(i.lines.any { it.startsWith("Iron: Day 15 of 30") })
    }

    // MARK: Reports

    @Test fun monthCountsOnlyPlannedDays() {
        val (data, gym) = tickHabit(HabitSchedule.on(setOf(2, 4, 6)), 7, 9, 14)
        data.updateHabit(gym.id) { it.copy(created = dec(7)) }
        val report = MonthReport.of(data, "2026-12", decKey(16), dec(16, 12), india)
        assertEquals("December 2026", report.title)
        val row = report.rows.first { it.id == gym.id }
        assertEquals(3 to 4, row.done to row.planned)
        assertEquals(listOf(MonthReport.Cell.none, MonthReport.Cell.rest, MonthReport.Cell.future, MonthReport.Cell.future),
            listOf(5, 7, 15, 20).map { row.cells[it] })
    }

    @Test fun doctorReportIsLiteral() {
        val data = Defaults.newData()
        val iron = Medicine(name = "Iron 65 mg", times = listOf(TimeOfDay(9)), startDay = decKey(28))
        data.medicines.save(iron)
        data.medicines.mark(iron.id, decKey(28), TimeOfDay(9), DoseMark.taken, dec(28, 9))
        data.cycle.enabled = true
        val o = DoctorReport.Options(decKey(28), decKey(30))
        val report = DoctorReport.of(data, o, decKey(30), dec(30, 8), india)
        assertEquals(listOf("Medicines", "Water"), report.tables.map { it.title }, "cycle off until ticked")
        assertEquals(listOf("Taken 9:00 AM", "Not marked", "Not marked yet"), report.tables[0].rows.map { it[3] })
        assertTrue(report.tables[1].rows.all { it[1] == "Not logged" })
        assertEquals("Cycle", DoctorReport.of(data, o.copy(cycle = true), decKey(30), dec(30, 8), india).tables.last().title)

        // Widgets hide medicine names until turned on.
        assertEquals("Medicine", Glance.of(data, decKey(30), dec(30, 8), india).nextDose?.name)
        data.settings = data.settings.copy(widgetMedicineNames = true)
        val g = Glance.of(data, decKey(30), dec(30, 10), india)
        assertEquals("Iron 65 mg" to true, g.nextDose?.name to g.nextDose?.overdue)
        data.medicines.save(iron.copy(hideName = true))
        assertEquals("Medicine", Glance.of(data, decKey(30), dec(30, 10), india).nextDose?.name)
    }
}
