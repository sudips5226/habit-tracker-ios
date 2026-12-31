package app.tinystride.core

import java.time.Duration
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.floor

/**
 * The four insights on the Insights tab. Each one describes what was logged, worked out on
 * the phone. None gives health or dose advice or uses blaming words; the goal check only
 * offers a change, and the person decides.
 */
data class Insight(
    val kind: Kind,
    val title: String,
    /** The finding, or the "not enough days yet" line. */
    val lines: List<String>,
    /** False until there are enough days for the finding. */
    val ready: Boolean,
    /** For the goal check: the habit and the goal it offers. */
    val habitID: String? = null,
    val suggestedGoal: Double? = null,
    val suggestedGoalText: String? = null,
) {
    enum class Kind { weakSpot, week, goal, medicines }
}

class Insights private constructor(private val data: AppData, private val index: DayIndex, private val today: String,
                                   private val zone: ZoneId) {
    companion object {
        // Days needed before each one says anything.
        const val weakSpotDays = 28
        const val weekDays = 14
        const val goalDays = 14
        const val medicineDays = 7

        fun all(data: AppData, index: DayIndex, today: String, zone: ZoneId = ZoneId.systemDefault()): List<Insight> =
            Insights(data, index, today, zone).run { listOfNotNull(weakSpot(), week(), goal(), medicines()) }

        private val weekdayNames =
            listOf("Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays")
        private const val fits = "Your goals fit what you've been doing over the last 2 weeks."
    }

    private val yesterday = DayKey.adding(-1, today)

    private class Day(val planned: Boolean, val done: Boolean)

    /** Days of history so far, for the habits shown: from the oldest start to yesterday. */
    private fun daysSoFar(habits: List<Habit>): Int =
        maxOf(DayKey.days(habits.minOf { index.startDay(it, zone) }, today), 0)

    private fun notYet(need: Int, have: Int, what: String) =
        "Not enough days yet. This needs about $need days of $what, and there ${if (have == 1) "is" else "are"} $have so far."

    /** Planned and done for one habit on one past day; null before the habit started. */
    private fun day(habit: Habit, day: String): Day? {
        if (day < index.startDay(habit, zone)) return null
        return Day(data.isPlanned(habit, day, index, today), index.status(habit, day).done)
    }

    private fun weakSpot(): Insight? {
        val habits = data.activeHabits.ifEmpty { return null }
        val base = Insight(Insight.Kind.weakSpot, "Weak spot", emptyList(), false)
        val have = daysSoFar(habits)
        if (have < weakSpotDays) return base.copy(lines = listOf(notYet(weakSpotDays, have, "habits")))
        class Spot(val habit: Habit, val weekday: Int, val done: Int, val planned: Int, val otherDone: Int, val otherPlanned: Int) {
            val gap = otherDone.toDouble() / otherPlanned - done.toDouble() / planned
        }
        val days = DayKey.range(yesterday, 56)
        var best: Spot? = null
        for (habit in habits) {
            val done = IntArray(8)
            val planned = IntArray(8)
            for (d in days) {
                val r = day(habit, d) ?: continue
                if (!r.planned) continue
                val w = DayKey.weekday(d)
                planned[w] += 1
                if (r.done) done[w] += 1
            }
            for (w in 1..7) {
                if (planned[w] < 4) continue
                val otherPlanned = planned.sum() - planned[w]
                if (otherPlanned < 8) continue
                val spot = Spot(habit, w, done[w], planned[w], done.sum() - done[w], otherPlanned)
                // Only a clear gap counts: at least 25 points lower, and at least 3 days not done.
                if (spot.gap < 0.25 || planned[w] - done[w] < 3) continue
                if (best == null || spot.gap > best.gap) best = spot
            }
        }
        val b = best ?: return base.copy(ready = true, lines = listOf(
            "No weekday stands out. Over the last 8 weeks your habits went about the same on every day of the week."))
        val name = weekdayNames[b.weekday - 1]
        return base.copy(ready = true, lines = listOf(
            "${b.habit.name} is done least on $name.",
            "It was done on ${b.done} of ${b.planned} planned $name, and on ${b.otherDone} of ${b.otherPlanned} other planned days, over the last 8 weeks."))
    }

    private fun week(): Insight? {
        val habits = data.activeHabits.ifEmpty { return null }
        val base = Insight(Insight.Kind.week, "This week against last", emptyList(), false)
        val have = daysSoFar(habits)
        if (have < weekDays) return base.copy(lines = listOf(notYet(weekDays, have, "habits")))
        fun count(habit: Habit, days: List<String>) = days.mapNotNull { day(habit, it) }
            .let { list -> list.count { it.done } to list.count { it.planned } }
        class Change(val name: String, val now: Int, val before: Int)
        val now = DayKey.range(yesterday, 7)
        val last = DayKey.range(DayKey.adding(-7, yesterday), 7)
        val changes = mutableListOf<Change>()
        val sum = IntArray(4)
        for (habit in habits) {
            val a = count(habit, now)
            val b = count(habit, last)
            sum[0] += a.first; sum[1] += a.second; sum[2] += b.first; sum[3] += b.second
            if (b.second > 0) changes += Change(habit.name, a.first, b.first)
        }
        val lines = mutableListOf(
            "Last 7 days: ${sum[0]} of ${sum[1]} planned habit days done. The 7 days before: ${sum[2]} of ${sum[3]}.")
        changes.filter { it.now > it.before }.maxByOrNull { it.now - it.before }
            ?.let { lines += "Up the most: ${it.name}, ${it.now} days against ${it.before}." }
        changes.filter { it.now < it.before }.maxByOrNull { it.before - it.now }
            ?.let { lines += "Down the most: ${it.name}, ${it.now} days against ${it.before}." }
        if (changes.all { it.now == it.before }) lines += "Every habit came out the same as the week before."
        return base.copy(ready = true, lines = lines)
    }

    private fun goal(): Insight? {
        val habits = data.activeHabits.filter {
            (it.input != InputType.tick || it.kind == HabitKind.steps || it.kind == HabitKind.sleep || it.kind == HabitKind.water) && it.goal > 1
        }.ifEmpty { return null }
        val base = Insight(Insight.Kind.goal, "Goal check", emptyList(), false)
        val have = daysSoFar(habits)
        if (have < goalDays) return base.copy(lines = listOf(notYet(goalDays, have, "habits with a goal")))
        class Pick(val habit: Habit, val reached: Int, val planned: Int, val typical: Double) {
            val rate = reached.toDouble() / planned
        }
        var pick: Pick? = null
        for (habit in habits) {
            val planned = DayKey.range(yesterday, 14).filter { day(habit, it)?.planned == true }
            val statuses = planned.map { index.status(habit, it) }
            val values = statuses.map { it.value }.filter { it > 0 }.sorted()
            val reached = statuses.count { it.done }
            // Reached on fewer than a third of planned days, with a week of numbers to go on.
            if (planned.size < 10 || values.size < 7 || reached >= planned.size / 3.0) continue
            // The typical value is reached on about a quarter of days.
            val p = Pick(habit, reached, planned.size, values[values.size * 3 / 4])
            if (pick == null || p.rate < pick.rate) pick = p
        }
        val p = pick ?: return base.copy(ready = true, lines = listOf(fits))
        val new = niceGoal(p.typical, p.habit)
        if (new >= p.habit.goal) return base.copy(ready = true, lines = listOf(fits))
        val newText = amount(new, p.habit)
        return base.copy(ready = true, habitID = p.habit.id, suggestedGoal = new, suggestedGoalText = newText, lines = listOf(
            "${p.habit.name} reached ${amount(p.habit.goal, p.habit)} on ${p.reached} of the last ${p.planned} planned days.",
            "A goal of $newText is about what you reached on your better days. You can keep the goal as it is or change it."))
    }

    /** Rounds a suggested goal to a number people pick. */
    private fun niceGoal(value: Double, habit: Habit): Double {
        val step = when (habit.kind) {
            HabitKind.steps -> 500.0
            HabitKind.sleep -> 0.5
            HabitKind.water -> if (data.settings.waterUnit == WaterUnit.glasses) maxOf(data.settings.glassML, 1.0) else 250.0
            else -> if (habit.input == InputType.duration) 5.0 else 1.0
        }
        return maxOf(floor(value / step) * step, step)
    }

    private fun amount(value: Double, habit: Habit): String = when (habit.kind) {
        HabitKind.steps -> "${Format.whole(value)} steps"
        HabitKind.sleep -> "${Format.compact(value)} h of sleep"
        HabitKind.water -> "${data.waterAmount(value)} ${data.waterUnitName}"
        else -> when {
            habit.input == InputType.duration -> "${Format.whole(value)} min"
            habit.unit.isEmpty() -> Format.compact(value)
            else -> "${Format.compact(value)} ${habit.unit}"
        }
    }

    private fun medicines(): Insight? {
        val meds = data.medicines
        if (meds.active.isEmpty()) return null
        val now = DayKey.start(today, zone) ?: return null
        var planned = 0
        var taken = 0
        var onTime = 0
        var daysWithDoses = 0
        val unmarkedByPart = linkedMapOf<String, Int>()
        for (d in DayKey.range(yesterday, 14)) {
            val doses = meds.doses(d, now, zone)
            if (doses.isNotEmpty()) daysWithDoses += 1
            for (dose in doses) {
                planned += 1
                when (val state = dose.state) {
                    is DoseState.Taken -> {
                        taken += 1
                        val off = abs(Duration.between(dose.due, state.at).toMillis())
                        if (off <= dose.medicine.followUpMinutes * 60_000L) onTime += 1
                    }
                    DoseState.NotMarked -> unmarkedByPart.merge(part(dose.slot), 1, Int::plus)
                    else -> Unit
                }
            }
        }
        val lines = mutableListOf<String>()
        var ready = daysWithDoses >= medicineDays
        if (!ready) {
            lines += notYet(medicineDays, daysWithDoses, "doses")
        } else {
            lines += "Last 14 days: $taken of $planned doses marked taken, $onTime of them within the follow-up time."
            val unmarked = unmarkedByPart.values.sum()
            val top = unmarkedByPart.maxByOrNull { it.value }
            if (unmarked >= 2 && top != null && top.value * 2 > unmarked) {
                lines += "${top.key} doses were left unmarked most: ${top.value} of $unmarked."
            } else if (unmarked == 0) {
                lines += "Every dose in those days was marked."
            }
        }
        // Stock and course, which need no history.
        for (m in meds.current(today)) {
            val bits = listOfNotNull(m.courseText(today), meds.stockText(m))
            if (bits.isNotEmpty()) lines += "${m.name}: ${bits.joinToString(", ")}."
        }
        if (lines.size > 1) ready = true
        return Insight(Insight.Kind.medicines, "Medicines", lines, ready)
    }

    private fun part(t: TimeOfDay): String = when (t.hour) {
        in 5..11 -> "Morning"
        in 12..16 -> "Afternoon"
        in 17..22 -> "Evening"
        else -> "Night"
    }
}
