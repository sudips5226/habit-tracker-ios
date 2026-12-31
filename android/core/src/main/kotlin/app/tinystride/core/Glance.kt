package app.tinystride.core

import java.time.Instant
import java.time.ZoneId

/** What the widgets and the Quick Settings tile show, worked out from the saved data. */
data class Glance(
    val day: String,
    val water: Item?,
    val steps: Item?,
    /** When the step count was last read, if it was read from the phone's health data. */
    val stepsUpdated: Instant?,
    /** Habits done today and habits planned today (rest days left out). */
    val habitsDone: Int,
    val habitsPlanned: Int,
    /** The next dose still to mark today, if any. */
    val nextDose: NextDose?,
) {
    data class Item(
        val value: Double,
        val goal: Double,
        val done: Boolean,
        val fraction: Double,
        /** "3 of 8 glasses", "5,230 of 8,000 steps". */
        val text: String,
        val amount: String,
        val goalAmount: String,
        val unit: String,
    )

    data class NextDose(
        /** "9:00 PM". */
        val time: String,
        /** The medicine's name, or "Medicine" when its name is hidden or names are off for widgets. */
        val name: String,
        val overdue: Boolean,
        val at: Instant,
    )

    /** "3 of 5 habits done". */
    val habitsText: String
        get() = if (habitsPlanned == 0) "Nothing planned today" else "$habitsDone of $habitsPlanned habits done"

    /** What the tile says after logging a glass. */
    val waterLogged: String
        get() = when {
            water == null -> "Water isn't one of your habits. Turn it on in the app's Settings."
            water.done -> "Logged. That's ${water.text} today, goal reached."
            else -> "Logged. That's ${water.text} today."
        }

    companion object {
        fun of(data: AppData, day: String, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Glance {
            val index = DayIndex(data)
            val waterHabit = data.habit(HabitKind.water)?.takeIf { it.enabled && !it.archived }
            val stepsHabit = data.habit(HabitKind.steps)?.takeIf { it.enabled && !it.archived }
            val water = waterHabit?.let {
                val s = index.status(it, day)
                Item(s.value, s.goal, s.done, s.fraction, data.waterProgress(s), data.waterAmount(s.value),
                    data.waterAmount(s.goal), data.waterUnitName)
            }
            val steps = stepsHabit?.let {
                val s = index.status(it, day)
                Item(s.value, s.goal, s.done, s.fraction, "${Format.whole(s.value)} of ${Format.whole(s.goal)} steps",
                    Format.whole(s.value), Format.whole(s.goal), "steps")
            }
            val updated = stepsHabit?.takeIf { it.source == HabitSource.health }
                ?.let { h -> index.snapshot(h.id, day)?.updated }
            val progress = DashboardProgress.of(data, index, day)
            val open = data.medicines.doses(day, now, zone)
                .firstOrNull { it.state is DoseState.Upcoming || it.state is DoseState.Overdue }
            val next = open?.let {
                val showName = data.settings.widgetMedicineNames && !it.medicine.hideName
                NextDose(clock(it.slot), if (showName) it.medicine.name else "Medicine",
                    it.state is DoseState.Overdue, it.due)
            }
            return Glance(day, water, steps, updated, progress.done, progress.planned, next)
        }
    }
}
