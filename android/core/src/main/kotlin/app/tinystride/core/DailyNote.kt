package app.tinystride.core

import java.time.ZoneId
import kotlin.math.floor

/**
 * One short, true line about the person's own habits, worked out from what was logged up
 * to yesterday, so it stays the same all day. It only mentions what went well, never
 * counts a planned rest day as a miss, and is null when there's nothing to say.
 */
object ProgressNote {
    fun note(data: AppData, today: String, zone: ZoneId = ZoneId.systemDefault()): String? {
        val picks = candidates(data, today, zone)
        if (picks.isEmpty()) return null
        val n = dayNumber(today, zone)
        var pick = picks[n % picks.size]
        // Don't repeat yesterday's line when there's anything else to say.
        if (picks.size > 1) {
            val before = candidates(data, DayKey.adding(-1, today), zone)
            if (before.isNotEmpty() && before[(n - 1 + before.size * 1000) % before.size] == pick) {
                pick = picks[(n + 1) % picks.size]
            }
        }
        return pick
    }

    private fun dayNumber(day: String, zone: ZoneId): Int =
        DayKey.start(day, zone)?.let { floor(it.epochSecond / 86_400.0).toInt() } ?: 0

    internal fun candidates(data: AppData, today: String, zone: ZoneId): List<String> {
        val index = DayIndex(data)
        val week = data.settings.weekStartsOn
        val yesterday = DayKey.adding(-1, today)
        val habits = data.activeHabits
        val out = mutableListOf<String>()

        for (habit in habits) {
            // The streak up to yesterday; today not being done yet never counts.
            val streak = index.streak(habit, yesterday, week, zone)
            val name = habit.name
            if (streak >= 3) {
                val daily = habit.schedule.isDaily
                val best = if (daily) bestRun(habit, index, yesterday) else 0
                out += when {
                    daily && streak > best && best >= 2 ->
                        "$streak days of ${inSentence(name)} in a row up to yesterday, your best yet."
                    daily -> "$name: $streak days in a row up to yesterday."
                    else -> "$name: $streak planned days in a row up to yesterday."
                }
            }
            // Most of the last 7 days (rest days left out of the count).
            val days = DayKey.range(yesterday, 7)
            val done = days.count { index.status(habit, it).done }
            val planned = days.count { data.isPlanned(habit, it, index, today) }
            if (planned >= 4 && done >= 4 && done < planned && streak < 3) {
                out += "$name on $done of your last $planned planned days."
            }
        }

        // Yesterday, every planned habit done.
        val plannedYesterday = habits.filter { !index.scheduleDay(it, yesterday, today, week).isRest }
        if (plannedYesterday.size >= 2 && plannedYesterday.all { index.status(it, yesterday).done }) {
            out += "Yesterday you did all ${plannedYesterday.size} of your planned habits."
        }

        // Ticks so far this month, from the 8th on, so it's a real number.
        val monthStart = yesterday.take(8) + "01"
        if (yesterday >= yesterday.take(8) + "07") {
            val total = DayKey.range(yesterday, 31).filter { it >= monthStart }
                .sumOf { day -> habits.count { index.status(it, day).done } }
            if (total >= 10) out += "$total habits done so far this month."
        }
        return out
    }

    /** The longest run of done days that ended before the current one, for everyday habits. */
    private fun bestRun(habit: Habit, index: DayIndex, before: String, lookBack: Int = 400): Int {
        var best = 0
        var run = 0
        var counting = false
        for (day in DayKey.range(before, lookBack).asReversed()) {
            val done = index.status(habit, day).done
            if (!counting) {
                // Skip the current run that ends on `before`, then measure earlier runs.
                if (!done) counting = true
                continue
            }
            if (done) {
                run += 1
                best = maxOf(best, run)
            } else {
                run = 0
            }
        }
        return best
    }

    /** "Water" → "water" inside a sentence; names with capitals inside stay as they are. */
    private fun inSentence(name: String): String =
        if (name.drop(1).any { it.isUpperCase() }) name else name.take(1).lowercase() + name.drop(1)
}
