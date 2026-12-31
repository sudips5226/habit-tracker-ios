package app.tinystride.core

import java.time.Instant
import java.time.ZoneId

/** One notification to schedule. */
data class PlannedNotification(
    /** Stable per reminder, day and time, so scheduling again replaces rather than duplicates. */
    val id: String,
    val date: Instant,
    val title: String,
    val body: String,
    val kind: ReminderKind,
    /** Ring as an alarm instead of showing a notification. */
    val alarm: Boolean = false,
)

/**
 * Works out which notifications to schedule. The app sets a few days of them ahead and
 * plans again after every change. Android also lets the app look once more at the moment
 * a reminder is due, so the text carries the latest numbers and a met goal stays quiet.
 */
class ReminderPlanner(private val zone: ZoneId = ZoneId.systemDefault(), daysAhead: Int = 3) {
    private val daysAhead = maxOf(daysAhead, 1)

    data class HabitToday(val name: String, val done: Boolean)
    data class PeriodSoon(val day: String, val daysBefore: Int)

    data class TodayState(
        /** Null when the steps habit is turned off, or today is a rest day for it. */
        val steps: HabitDayStatus? = null,
        /** Null when the water habit is turned off. */
        val water: HabitDayStatus? = null,
        /** For custom-habit reminders: enabled habits, with today's done state. */
        val habits: Map<String, HabitToday> = emptyMap(),
        /** "3 of 8 glasses". */
        val waterProgress: String? = null,
        val proUnlocked: Boolean = false,
        /** Habits planned only on some weekdays: their reminders skip the other days. */
        val habitWeekdays: Map<String, Set<Int>> = emptyMap(),
        val stepsWeekdays: Set<Int>? = null,
        val periodSoon: PeriodSoon? = null,
        /** The progress note for each day ahead it can be worked out for. */
        val dailyNotes: Map<String, String> = emptyMap(),
    )

    fun plan(reminders: List<Reminder>, today: TodayState, now: Instant): List<PlannedNotification> {
        val out = mutableListOf<PlannedNotification>()
        val todayKey = DayKey.key(now, zone)

        for (offset in 0 until daysAhead) {
            val dayKey = DayKey.adding(offset, todayKey)
            val weekday = DayKey.weekday(dayKey)
            for (r in reminders) {
                if (!r.isOn || weekday !in r.weekdays) continue
                if (r.kind == ReminderKind.habit && today.habitWeekdays[r.habitID]?.contains(weekday) == false) continue
                if (r.kind == ReminderKind.stepsBehind && today.stepsWeekdays?.contains(weekday) == false) continue
                val (title, body) = texts(r, today, offset == 0, dayKey) ?: continue
                for (minutes in times(r)) {
                    val slot = TimeOfDay.ofMinutes(minutes)
                    val date = DayKey.at(dayKey, slot, zone) ?: continue
                    if (date <= now) continue
                    val hhmm = "%02d%02d".format(java.util.Locale.ROOT, slot.hour, slot.minute)
                    out += PlannedNotification("${r.id}-$dayKey-$hhmm", date, title, body, r.kind,
                        r.ringsAsAlarm && r.canRingAsAlarm)
                }
            }
        }
        today.periodSoon?.let { soon ->
            val date = DayKey.at(soon.day, TimeOfDay(9), zone)
            val last = DayKey.start(DayKey.adding(daysAhead, todayKey), zone)
            if (date != null && last != null && date > now && date < last) {
                val body = if (soon.daysBefore <= 1) "Your period may start tomorrow."
                           else "Your period may start in about ${soon.daysBefore} days."
                out += PlannedNotification("period-${soon.day}", date, "Cycle", body, ReminderKind.period)
            }
        }
        return out.sortedWith(compareBy({ it.date }, { it.id })).take(maxPending)
    }

    /** Minutes after midnight at which the reminder fires on a day it runs. */
    fun times(r: Reminder): List<Int> {
        if (!r.repeatsInWindow) return listOf(r.time.minutes)
        val start = r.windowStart.minutes
        val end = r.windowEnd.minutes
        if (end < start) return listOf(start)
        return (start..end step maxOf(r.intervalMinutes, 15)).toList()
    }

    /** The title and text, or null when the reminder should be skipped that day. */
    private fun texts(r: Reminder, today: TodayState, isToday: Boolean, day: String): Pair<String, String>? {
        return when (r.kind) {
            ReminderKind.stepsBehind -> {
                val s = today.steps ?: return null
                if (!isToday) return "Steps" to "Evening check on your steps. If you're short of your goal, a short walk now gets you there."
                if (s.done) return null
                "Steps" to "You're at ${Format.whole(s.value)} steps, ${Format.whole(s.remaining)} to go to reach ${Format.whole(s.goal)}. A short walk gets you there."
            }
            ReminderKind.water -> {
                val w = today.water ?: return null
                if (isToday && w.done) return null
                if (isToday && today.waterProgress != null) "Water" to "Time for a glass of water. ${today.waterProgress} so far today."
                else "Water" to "Time for a glass of water."
            }
            ReminderKind.moveBreak -> "Move break" to "Stand up and move for a couple of minutes."
            ReminderKind.bedtime -> "Bedtime" to "Time to wind down for bed."
            ReminderKind.weeklyReview -> if (today.proUnlocked) "Your week" to "Your weekly look-back is ready." else null
            ReminderKind.period, ReminderKind.medicine -> null   // planned from the cycle and the medicines
            ReminderKind.dailyNote -> today.dailyNotes[day]?.let { "Today" to it }
            ReminderKind.habit -> {
                val h = today.habits[r.habitID] ?: return null
                if (isToday && h.done) null else h.name to "Still to do today: ${h.name}."
            }
        }
    }

    companion object {
        /** The iPhone app stays under 64 for iOS. Kept here so both apps plan the same. */
        const val maxPending = 60

        /** Everything [plan] needs to know about today, from the saved data. */
        fun todayState(data: AppData, now: Instant, zone: ZoneId = ZoneId.systemDefault()): TodayState {
            val today = DayKey.key(now, zone)
            val index = DayIndex(data)
            val week = data.settings.weekStartsOn
            fun active(kind: HabitKind) = data.habit(kind)?.takeIf { it.enabled && !it.archived }
            fun rest(h: Habit) = index.scheduleDay(h, today, today, week).isRest

            // No "behind on steps" nudge on a rest day.
            val stepsHabit = active(HabitKind.steps)
            val water = active(HabitKind.water)?.let { index.status(it, today) }
            val own = data.habits.filter { it.kind == HabitKind.custom && it.enabled && !it.archived }
            val soon = if (data.cycle.enabled && data.cycle.remindBeforePeriod) {
                val stats = CycleStats.of(data.cycle, today)
                val next = stats.nextStart
                if (stats.currentPeriod == null && next != null) {
                    val before = data.cycle.remindDaysBefore.coerceIn(1, 7)
                    PeriodSoon(DayKey.adding(-before, next), before)
                } else null
            } else null
            val notes = listOf(today, DayKey.adding(1, today))
                .mapNotNull { day -> ProgressNote.note(data, day, zone)?.let { day to it } }.toMap()
            return TodayState(
                steps = stepsHabit?.takeIf { !rest(it) }?.let { index.status(it, today) },
                water = water,
                // A per-week habit whose week is already met has nothing to remind about today.
                habits = own.associate { it.id to HabitToday(it.name, index.status(it, today).done || rest(it)) },
                waterProgress = water?.let { data.waterProgress(it) },
                proUnlocked = data.settings.proUnlocked,
                habitWeekdays = own.mapNotNull { h -> h.schedule.plannedWeekdays?.let { h.id to it } }.toMap(),
                stepsWeekdays = stepsHabit?.schedule?.plannedWeekdays,
                periodSoon = soon,
                dailyNotes = notes,
            )
        }

        /** Every notification to have waiting: the reminders' and the medicines'. */
        fun everything(data: AppData, now: Instant, zone: ZoneId = ZoneId.systemDefault()): List<PlannedNotification> =
            ReminderPlanner(zone).plan(data.reminders, todayState(data, now, zone), now) +
                data.medicines.plannedNotifications(now, zone = zone)
    }
}
