package app.tinystride.core

import java.time.Duration
import java.time.Instant
import java.time.ZoneId

// The Pro features' logic: the timer, sleep nights, the Sunday look-back and CSV export.

// MARK: Timer (kept for old data; no built-in habit uses it any more)

fun AppData.timer(habitID: String): RunningTimer? = timers.firstOrNull { it.habitID == habitID }

fun AppData.startTimer(habitID: String, at: Instant = Instant.now()) {
    if (timer(habitID) == null) timers += RunningTimer(habitID, at)
}

/** Stops the timer and logs its minutes, split at midnight so each day gets its own part. */
fun AppData.stopTimer(habitID: String, at: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Double {
    val running = timer(habitID) ?: return 0.0
    timers = timers.filter { it.habitID != habitID }
    val stop = minOf(at, running.start.plus(Duration.ofHours(AppData.maxTimerHours)))
    var total = 0.0
    var cursor = running.start
    while (cursor < stop) {
        val day = DayKey.key(cursor, zone)
        val end = minOf(DayKey.start(DayKey.adding(1, day), zone) ?: stop, stop)
        val minutes = (Duration.between(cursor, end).toMillis() / 60_000.0).rounded()
        if (minutes > 0) {
            log(habitID, minutes, day, at = end)
            total += minutes
        }
        cursor = end
    }
    return total
}

// MARK: Sleep

data class Interval(val start: Instant, val end: Instant)

object SleepMath {
    /**
     * Hours asleep per night. A night belongs to the day you wake up: a sleep ending before
     * 6 PM counts for that day, a later one for the next day. Overlaps count once.
     */
    fun hoursByDay(asleep: List<Interval>, zone: ZoneId = ZoneId.systemDefault()): Map<String, Double> =
        asleep.filter { it.end > it.start }.groupBy {
            val local = it.end.atZone(zone)
            DayKey.key(if (local.hour < 18) local.toLocalDate() else local.toLocalDate().plusDays(1))
        }.mapValues { mergedSeconds(it.value) / 3600.0 }

    fun mergedSeconds(intervals: List<Interval>): Double {
        var total = Duration.ZERO
        var current: Interval? = null
        for (i in intervals.sortedBy { it.start }) {
            val c = current
            current = if (c != null && i.start <= c.end) {
                Interval(c.start, maxOf(c.end, i.end))
            } else {
                if (c != null) total += Duration.between(c.start, c.end)
                i
            }
        }
        current?.let { total += Duration.between(it.start, it.end) }
        return total.toMillis() / 1000.0
    }
}

// MARK: Sunday look-back

data class WeekReview(
    /** The seven days, oldest first. */
    val days: List<String>,
    val rows: List<Row>,
    /** Days on which every habit shown was done. */
    val perfectDays: Int,
    val headline: String,
) {
    data class Day(val day: String, val value: Double, val fraction: Double, val done: Boolean, val rest: Boolean)

    data class Row(
        val id: String, val name: String, val icon: String, val color: String, val kind: HabitKind,
        val days: List<Day>, val daysDone: Int, val previousDaysDone: Int,
        /** How far the week got toward its plan, 0…1. */
        val score: Double,
        /** "6 of 7 days", "3 of 3 planned days". */
        val doneText: String,
        val summary: String,
        /** "2 more days than the week before". */
        val change: String,
    )

    companion object {
        private val withNumbers = setOf(HabitKind.steps, HabitKind.water, HabitKind.sleep, HabitKind.devTime)

        fun of(data: AppData, last: String): WeekReview {
            val index = DayIndex(data)
            val days = DayKey.range(last, 7)
            val previous = DayKey.range(DayKey.adding(-7, last), 7)
            val rows = data.activeHabits.map { habit ->
                val statuses = days.map { index.status(habit, it) }
                val schedule = habit.schedule.effective
                val rests = days.map {
                    schedule.kind == HabitSchedule.Kind.weekdays && DayKey.weekday(it) !in schedule.weekdays
                }
                val done = statuses.count { it.done }
                val before = previous.count { index.status(habit, it).done }
                val average = statuses.sumOf { it.value } / 7

                var summary = when (habit.kind) {
                    HabitKind.steps -> "Average ${Format.whole(average)} steps a day, goal met $done of 7 days"
                    HabitKind.water -> "Average ${data.waterAmount(average)} ${data.waterUnitName} a day, goal met $done of 7 days"
                    HabitKind.sleep -> "Average ${Format.oneDecimal(average)} h a night, goal met $done of 7 nights"
                    HabitKind.devTime -> "${Format.whole(average * 7)} min in all, goal met $done of 7 days"
                    else -> "$done of 7 days"
                }
                val score: Double
                val doneText: String
                when (schedule.kind) {
                    HabitSchedule.Kind.daily -> {
                        score = done / 7.0
                        doneText = "$done of 7 days"
                    }
                    HabitSchedule.Kind.weekdays -> {
                        val planned = rests.count { !it }
                        val donePlanned = statuses.zip(rests).count { it.first.done && !it.second }
                        score = if (planned == 0) 1.0 else donePlanned.toDouble() / planned
                        doneText = "$donePlanned of $planned planned days"
                        summary = if (habit.kind in withNumbers) "$summary, $doneText" else doneText
                    }
                    HabitSchedule.Kind.perWeek -> {
                        val n = schedule.timesPerWeek
                        score = minOf(done.toDouble() / n, 1.0)
                        doneText = "$done days, aiming for $n"
                        val tail = if (done >= n) "goal of $n a week met" else "goal is $n a week"
                        summary = if (habit.kind in withNumbers) "$summary, $tail" else "$done of 7 days, $tail"
                    }
                }
                val diff = done - before
                val change = when {
                    diff == 0 -> "Same as the week before"
                    diff == 1 -> "1 more day than the week before"
                    diff == -1 -> "1 day fewer than the week before"
                    diff > 0 -> "$diff more days than the week before"
                    else -> "${-diff} days fewer than the week before"
                }
                Row(habit.id, habit.name, habit.icon, habit.color, habit.kind,
                    days.indices.map { Day(days[it], statuses[it].value, statuses[it].fraction, statuses[it].done, rests[it]) },
                    done, before, score, doneText, summary, change)
            }
            val perfect = if (rows.isEmpty()) 0 else days.indices.count { i -> rows.all { it.days[i].done || it.days[i].rest } }
            val best = rows.maxByOrNull { it.score }
            val worst = rows.minByOrNull { it.score }
            val headline = when {
                best == null || worst == null -> "No habits to look back on yet."
                best.score != worst.score ->
                    "${best.name} went best, ${best.doneText}. ${worst.name} needs the most help, ${worst.doneText}."
                rows.any { r -> data.habits.first { it.id == r.id }.schedule.isDaily.not() } ->
                    "Every habit went about the same this week."
                else -> "Every habit was done on ${rows[0].daysDone} of 7 days."
            }
            return WeekReview(days, rows, perfect, headline)
        }
    }
}

// MARK: CSV export

object CSVExport {
    const val header = "date,habit,kind,value,unit,goal,done,note"

    /** One row per habit per day that has anything logged, oldest day first. Archived habits are included. */
    fun make(data: AppData): String {
        val index = DayIndex(data)
        val daysByHabit = HashMap<String, MutableSet<String>>()
        for (l in data.logs) daysByHabit.getOrPut(l.habitID) { sortedSetOf() } += l.day
        for (s in data.snapshots) daysByHabit.getOrPut(s.habitID) { sortedSetOf() } += s.day

        val rows = mutableListOf<Triple<String, Int, String>>()
        for (habit in data.habits) {
            for (day in daysByHabit[habit.id].orEmpty()) {
                val s = index.status(habit, day)
                val note = data.note(habit.id, day) ?: ""
                if (s.value == 0.0 && !s.done && note.isEmpty()) continue
                val unit = if (habit.kind == HabitKind.water) "ml" else habit.unit
                rows += Triple(day, habit.order, listOf(day, habit.name, habit.kind.name, Format.compact(s.value), unit,
                    Format.compact(s.goal), if (s.done) "yes" else "no", note).joinToString(",") { escape(it) })
            }
        }
        return (listOf(header) + rows.sortedWith(compareBy({ it.first }, { it.second })).map { it.third })
            .joinToString("\n") + "\n"
    }

    private fun escape(field: String): String =
        if (field.none { it == ',' || it == '"' || it == '\n' || it == '\r' }) field
        else "\"" + field.replace("\"", "\"\"") + "\""
}
