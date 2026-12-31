package app.tinystride.core

import java.time.Instant
import java.time.ZoneId

/** Sample data for pictures of the app. Never written to the real data file. The same as the iPhone app's. */
object Demo {
    fun data(today: String, zone: ZoneId = ZoneId.systemDefault()): AppData {
        val data = Defaults.newData()
        data.settings = data.settings.copy(onboarded = true, proUnlocked = true)
        val started = DayKey.start(DayKey.adding(-60, today), zone) ?: Instant.now()
        val read = data.addCustomHabit("Read 20 pages", "book.fill", HabitColor.orange, InputType.tick, 1.0, "")!!
        val stretch = data.addCustomHabit("Stretch", "figure.cooldown", HabitColor.mint, InputType.tick, 1.0, "")!!
        data.habits = data.habits.map {
            // Exercise shows a weekly target, so rest days keep its streak.
            it.copy(source = HabitSource.manual, enabled = true, created = started,
                schedule = if (it.kind == HabitKind.exercise) HabitSchedule.perWeek(4) else it.schedule)
        }
        val on = setOf(ReminderKind.stepsBehind, ReminderKind.water, ReminderKind.weeklyReview)
        data.reminders = data.reminders.map { if (it.kind in on) it.copy(isOn = true) else it }

        val steps = data.habit(HabitKind.steps)!!.id
        val exercise = data.habit(HabitKind.exercise)!!.id
        val sleep = data.habit(HabitKind.sleep)!!.id

        // Two weeks that look like a real person's: mostly on track, a few misses.
        val stepsByDay = listOf(9120, 7310, 10450, 8260, 6120, 11890, 8840, 9530, 5480, 8010, 12230, 8770, 9310, 7020)
        val waterGlasses = listOf(8, 7, 9, 8, 6, 8, 8, 9, 5, 8, 8, 7, 8, 8)
        val sleepHours = listOf(7.2, 6.8, 7.5, 7.1, 6.1, 8.0, 7.4, 7.0, 6.4, 7.3, 7.8, 7.1, 6.9, 7.6)
        for (back in 1..14) {
            val day = DayKey.adding(-back, today)
            val n = back - 1
            data.setTotal(steps, day, stepsByDay[n].toDouble())
            if (n != 4 && n != 8) data.toggleTick(exercise, day)
            if (n % 5 != 3) data.toggleTick(stretch.id, day)
            repeat(waterGlasses[n]) { data.logGlassOfWater(day, LogSource.app) }
            data.setTotal(sleep, day, sleepHours[n])
            if (n % 3 != 2) data.toggleTick(read.id, day)
        }

        // Today, early evening.
        data.setTotal(steps, today, 6240.0)
        data.toggleTick(exercise, today)
        repeat(5) { data.logGlassOfWater(today, LogSource.app) }
        data.setTotal(sleep, today, 7.4)
        data.setNote(read.id, today, "Two chapters left in this book")
        // One medicine, so Today shows a dose card.
        val med = Medicine(name = "Vitamin D3 1000 IU", times = listOf(TimeOfDay(21)),
            startDay = DayKey.adding(-30, today), stock = 24.0)
        data.medicines.medicines += med
        // Most past evening doses marked taken, two left unmarked, so Insights has something to show.
        for (back in 1..14) {
            if (back == 4 || back == 9) continue
            val day = DayKey.adding(-back, today)
            data.medicines.doses += DoseLog(medicineID = med.id, day = day, slot = TimeOfDay(21), mark = DoseMark.taken,
                at = DayKey.at(day, TimeOfDay(21, 5), zone)!!)
        }
        // A few past periods so the Cycle screen has a history and a prediction.
        data.cycle.enabled = true
        for ((start, length) in listOf(-74 to 5, -46 to 4, -18 to 5)) {
            for (d in 0 until length) {
                val flow = when {
                    d == 1 && start == -18 -> Flow.heavy
                    d >= 2 && d == length - 1 -> Flow.light
                    else -> Flow.medium
                }
                data.cycle.set(CycleDay(DayKey.adding(start + d, today), flow,
                    if (d == 0) setOf(CycleSymptom.cramps) else emptySet()))
            }
        }
        return data
    }
}
