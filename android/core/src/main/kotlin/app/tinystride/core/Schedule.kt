package app.tinystride.core

import java.time.format.TextStyle
import java.time.DayOfWeek
import java.util.Locale
import kotlinx.serialization.Serializable

/**
 * Which days a habit is meant for. Days it isn't meant for are rest days: they don't
 * break a streak, and a tick on one still counts.
 */
@Serializable
data class HabitSchedule(
    val kind: Kind = Kind.daily,
    /** For weekdays: 1 = Sunday … 7 = Saturday. */
    val weekdays: Set<Int> = allWeekdays,
    /** For perWeek: 1…6. */
    val timesPerWeek: Int = 4,
) {
    @Serializable
    enum class Kind { daily, weekdays, perWeek }

    /** What's actually in force: an empty weekday set or 7 times a week is every day. */
    val effective: HabitSchedule
        get() = when (kind) {
            Kind.daily -> daily
            Kind.weekdays -> {
                val days = weekdays.filter { it in 1..7 }.toSet()
                if (days.isEmpty() || days.size == 7) daily else on(days)
            }
            Kind.perWeek -> {
                val n = timesPerWeek.coerceIn(1, 7)
                if (n == 7) daily else perWeek(n)
            }
        }

    val isDaily: Boolean get() = effective.kind == Kind.daily

    /** The weekdays it's planned on, for reminders. Null for daily and per-week habits. */
    val plannedWeekdays: Set<Int>?
        get() = effective.let { if (it.kind == Kind.weekdays) it.weekdays else null }

    /** "Every day", "Mon, Wed, Fri", "Weekdays", "4 days a week". */
    fun describe(weekStartsOn: Int = 2, locale: Locale = Locale.ENGLISH): String {
        val e = effective
        return when (e.kind) {
            Kind.daily -> "Every day"
            Kind.perWeek -> if (e.timesPerWeek == 1) "Once a week" else "${e.timesPerWeek} days a week"
            Kind.weekdays -> when (e.weekdays) {
                setOf(2, 3, 4, 5, 6) -> "Weekdays"
                setOf(1, 7) -> "Weekends"
                else -> ordered(e.weekdays, weekStartsOn).joinToString(", ") { shortWeekday(it, locale) }
            }
        }
    }

    companion object {
        val daily = HabitSchedule()
        fun on(weekdays: Set<Int>) = HabitSchedule(Kind.weekdays, weekdays = weekdays)
        fun perWeek(times: Int) = HabitSchedule(Kind.perWeek, timesPerWeek = times)

        /** Weekdays in the order the user's week runs. */
        fun ordered(days: Set<Int>, weekStartsOn: Int): List<Int> = days.sortedBy { (it - weekStartsOn + 7) % 7 }

        fun shortWeekday(day: Int, locale: Locale = Locale.ENGLISH): String =
            DayOfWeek.of(if (day == 1) 7 else day - 1).getDisplayName(TextStyle.SHORT, locale)
    }
}

/** Where a habit stands in its week, for habits with rest days. */
data class ScheduleDay(val isRest: Boolean, val doneThisWeek: Int? = null, val timesPerWeek: Int? = null)

/** The first day of the week that holds [day]. */
fun weekStart(day: String, weekStartsOn: Int): String {
    if (DayKey.date(day) == null) return day
    return DayKey.adding(-((DayKey.weekday(day) - weekStartsOn + 7) % 7), day)
}

/** Days done in the week that holds [day], counting only up to [through]. */
fun DayIndex.doneInWeek(habit: Habit, day: String, through: String, weekStartsOn: Int): Int {
    val start = weekStart(day, weekStartsOn)
    return DayKey.range(DayKey.adding(6, start), 7).count { it <= through && status(habit, it).done }
}

/** Whether [day] is planned for the habit, seen from [today]. */
fun DayIndex.scheduleDay(habit: Habit, day: String, today: String, weekStartsOn: Int): ScheduleDay {
    val s = habit.schedule.effective
    return when (s.kind) {
        HabitSchedule.Kind.daily -> ScheduleDay(false)
        HabitSchedule.Kind.weekdays -> ScheduleDay(DayKey.weekday(day) !in s.weekdays)
        HabitSchedule.Kind.perWeek -> {
            // Count the week up to the day itself (or today, for the current week).
            val through = minOf(today, DayKey.adding(6, weekStart(day, weekStartsOn)))
            val done = doneInWeek(habit, day, through, weekStartsOn)
            val before = doneInWeek(habit, day, DayKey.adding(-1, day), weekStartsOn)
            // A rest day once the week's target was met before this day.
            ScheduleDay(before >= s.timesPerWeek, done, s.timesPerWeek)
        }
    }
}

/**
 * The streak, in days, for a habit with rest days. Done days add one. Rest days are
 * skipped: planned-off weekdays, and for "N days a week" habits up to 7 − N missed days
 * in each week. Today not being done yet never breaks it.
 */
fun DayIndex.streak(habit: Habit, today: String, weekStartsOn: Int,
                    zone: java.time.ZoneId = java.time.ZoneId.systemDefault(), limit: Int = 3650): Int {
    val s = habit.schedule.effective
    if (s.kind == HabitSchedule.Kind.daily) return streak(habit, today, limit)

    // Before the habit existed (or its first entry, for restored history) nothing was missed.
    val created = startDay(habit, zone)
    var count = 0
    var day = today
    repeat(limit) {
        if (status(habit, day).done) {
            count += 1
        } else if (day == today) {
            // Not done yet today: doesn't count, doesn't break.
        } else if (day < created) {
            return count
        } else if (s.kind == HabitSchedule.Kind.weekdays) {
            if (DayKey.weekday(day) in s.weekdays) return count
        } else {
            val start = weekStart(day, weekStartsOn)
            val allowed = 7 - s.timesPerWeek
            // Missed days earlier in the week are the rest days; a miss breaks the
            // streak once there are more than the week allows.
            val earlier = DayKey.range(day, 7).count { it >= start && it >= created && !status(habit, it).done }
            if (earlier > allowed) return count
        }
        day = DayKey.adding(-1, day)
    }
    return count
}
