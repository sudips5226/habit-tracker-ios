package app.tinystride.core

import java.time.ZoneId

/** Where one habit stands on one day. */
data class HabitDayStatus(
    /** Steps, exercise minutes, ml of water, a count, or 1/0 for a tick. */
    val value: Double,
    val goal: Double,
    val done: Boolean,
) {
    /** 0…1 for progress rings. */
    val fraction: Double
        get() = if (done) 1.0 else if (goal <= 0) 0.0 else (value / goal).coerceIn(0.0, 1.0)

    /** How much is left to reach the goal (0 when done). */
    val remaining: Double get() = if (done) 0.0 else maxOf(goal - value, 0.0)
}

/** Day totals for every habit, built once from the stored data. */
class DayIndex(data: AppData) {
    private val manual = HashMap<String, HashMap<String, Double>>()
    private val snaps = HashMap<String, HashMap<String, DaySnapshot>>()
    private val first = HashMap<String, String>()

    init {
        for (e in data.logs) {
            val byDay = manual.getOrPut(e.habitID) { HashMap() }
            byDay[e.day] = (byDay[e.day] ?: 0.0) + e.value
            if (first[e.habitID].let { it == null || e.day < it }) first[e.habitID] = e.day
        }
        for (s in data.snapshots) {
            snaps.getOrPut(s.habitID) { HashMap() }[s.day] = s
            if (first[s.habitID].let { it == null || s.day < it }) first[s.habitID] = s.day
        }
    }

    /** The earliest day with anything logged or read for the habit. */
    fun firstDay(habitID: String): String? = first[habitID]

    /** The first day a habit counts from: when it was added, or its first entry if older. */
    fun startDay(habit: Habit, zone: ZoneId = ZoneId.systemDefault()): String {
        val created = DayKey.key(habit.created, zone)
        return minOf(created, firstDay(habit.id) ?: created)
    }

    fun manualTotal(habitID: String, day: String): Double = manual[habitID]?.get(day) ?: 0.0

    fun snapshot(habitID: String, day: String): DaySnapshot? = snaps[habitID]?.get(day)

    fun status(habit: Habit, day: String): HabitDayStatus {
        val logged = manualTotal(habit.id, day)
        val fromHealth = habit.source == HabitSource.health
        return when (habit.kind) {
            HabitKind.steps, HabitKind.sleep -> {
                val value = if (fromHealth) snapshot(habit.id, day)?.total ?: 0.0 else logged
                HabitDayStatus(value, habit.goal, habit.goal > 0 && value >= habit.goal)
            }
            HabitKind.exercise -> {
                // Done when the health data shows the minutes goal or any workout, or when ticked by hand.
                val snap = if (fromHealth) snapshot(habit.id, day) else null
                val reached = snap != null && (snap.workout || (habit.goal > 0 && snap.total >= habit.goal))
                HabitDayStatus(snap?.total ?: 0.0, habit.goal, reached || logged > 0)
            }
            else -> if (habit.input == InputType.tick) {
                HabitDayStatus(if (logged > 0) 1.0 else 0.0, 1.0, logged > 0)
            } else {
                HabitDayStatus(logged, habit.goal, habit.goal > 0 && logged >= habit.goal)
            }
        }
    }

    /** Days in a row the habit was done, counting back from yesterday while today isn't done yet. */
    fun streak(habit: Habit, today: String, limit: Int = 3650): Int {
        var day = if (status(habit, today).done) today else DayKey.adding(-1, today)
        var count = 0
        while (count < limit && status(habit, day).done) {
            count += 1
            day = DayKey.adding(-1, day)
        }
        return count
    }
}
