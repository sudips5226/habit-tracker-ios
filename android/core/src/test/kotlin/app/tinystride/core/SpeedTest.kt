package app.tinystride.core

import kotlin.system.measureNanoTime
import kotlin.test.Test
import kotlin.test.assertTrue

/** Two years of daily use has to stay quick, since the screens work these out as they open. */
class SpeedTest {
    internal fun twoYears(): AppData {
        val data = Defaults.newData()
        data.settings = data.settings.copy(proUnlocked = true)
        for (n in 1..6) data.addCustomHabit("Habit $n", "star", HabitColor.pink, InputType.tick, 1.0, "")
        val start = DayKey.adding(-730, "2026-12-31")
        data.habits = data.habits.map { it.copy(created = DayKey.start(start, india)!!,
            schedule = if (it.kind == HabitKind.custom && it.order % 2 == 0) HabitSchedule.perWeek(4) else HabitSchedule.daily) }
        val logs = mutableListOf<LogEntry>()
        val snaps = mutableListOf<DaySnapshot>()
        for (i in 0..730) {
            val day = DayKey.adding(i, start)
            val at = DayKey.at(day, TimeOfDay(9), india)!!
            for (h in data.habits) when {
                h.kind == HabitKind.water -> repeat(8) { logs += LogEntry(habitID = h.id, day = day, value = 250.0, time = at) }
                h.kind == HabitKind.steps -> snaps += DaySnapshot(day, h.id, 9000.0, updated = at)
                h.input == InputType.tick && (i + h.order) % 7 < 6 -> logs += LogEntry(habitID = h.id, day = day, value = 1.0, time = at)
            }
        }
        data.logs = logs
        data.snapshots = snaps
        data.updateHabit(data.habit(HabitKind.steps)!!.id) { it.copy(source = HabitSource.health) }
        val m = Medicine(name = "A", times = listOf(TimeOfDay(8), TimeOfDay(20)), startDay = start)
        data.medicines = MedicineData(listOf(m), (0..730).flatMap { i -> m.times.map { DoseLog(medicineID = m.id, day = DayKey.adding(i, start), slot = it, mark = DoseMark.taken) } })
        return data
    }

    @Test fun twoYearsOfDataIsQuick() {
        val data = twoYears()
        val today = "2026-12-31"
        val now = DayKey.at(today, TimeOfDay(12), india)!!
        val index = DayIndex(data)
        val parts = linkedMapOf<String, () -> Any?>(
            "index" to { DayIndex(data) },
            "insights" to { Insights.all(data, index, today, india) },
            "note" to { ProgressNote.note(data, today, india) },
            "today" to { DashboardProgress.of(data, index, today) },
            "streaks" to { data.activeHabits.map { index.streak(it, today, 2, india) } },
            "month" to { MonthReport.of(data, "2026-12", today, now, india) },
            "week" to { WeekReview.of(data, today) },
            "reminders" to { ReminderPlanner.everything(data, now, india) },
            "doses" to { data.medicines.doses(today, now, india) },
            "glance" to { Glance.of(data, today, now, india) },
            "save" to { Codec.encode(data) },
            "copy and tap" to { data.copyForChange().logGlassOfWater(today, LogSource.app) },
        )
        for ((name, work) in parts) {
            val first = measureNanoTime { work() } / 1e6
            repeat(5) { work() }
            val ms = measureNanoTime { work() } / 1e6
            println("%-14s first %7.1f ms, then %6.1f ms".format(name, first, ms))
            assertTrue(ms < 400, "$name took $ms ms")
        }
    }
}
