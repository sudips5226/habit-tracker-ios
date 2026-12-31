package app.tinystride.core

import java.time.ZoneId

/** Today and widget totals deliberately use the same active list and rest rules. */
data class DashboardProgress(val planned: Int, val done: Int, val resting: Int) {
    val fraction: Double get() = if (planned == 0) 0.0 else done.toDouble() / planned

    companion object {
        fun of(data: AppData, index: DayIndex, day: String): DashboardProgress {
            var planned = 0
            var done = 0
            var resting = 0
            for (habit in data.activeHabits) {
                if (index.status(habit, day).done) {
                    done += 1
                    planned += 1
                } else if (index.scheduleDay(habit, day, day, data.settings.weekStartsOn).isRest) {
                    resting += 1
                } else {
                    planned += 1
                }
            }
            return DashboardProgress(planned, done, resting)
        }

        /** Only draw individual glasses when the goal fits and is a whole number of glasses. */
        fun glasses(status: HabitDayStatus, glassML: Double): List<Double>? {
            if (glassML <= 0) return null
            val count = status.goal / glassML
            if (count !in 1.0..10.0 || count.rounded() != count) return null
            return (0 until count.toInt()).map { (status.value / glassML - it).coerceIn(0.0, 1.0) }
        }
    }
}

enum class Activity { done, open, rest, beforeStart }

/** Leaves days before the habit existed blank; imported history can predate the habit's record. */
fun DayIndex.activity(habit: Habit, day: String, today: String, weekStartsOn: Int,
                      zone: ZoneId = ZoneId.systemDefault()): Activity = when {
    day < startDay(habit, zone) -> Activity.beforeStart
    status(habit, day).done -> Activity.done
    scheduleDay(habit, day, today, weekStartsOn).isRest -> Activity.rest
    else -> Activity.open
}
