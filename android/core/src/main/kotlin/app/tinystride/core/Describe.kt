package app.tinystride.core

// Short texts for cards, widgets and notifications, shared so they read the same everywhere.

/** Water in the user's unit: "3" glasses or "750" ml. */
fun AppData.waterAmount(ml: Double): String = when (settings.waterUnit) {
    WaterUnit.glasses -> Format.oneDecimal(ml / maxOf(settings.glassML, 1.0))
    WaterUnit.millilitres -> Format.whole(ml)
}

val AppData.waterUnitName: String get() = if (settings.waterUnit == WaterUnit.glasses) "glasses" else "ml"

/** "3 of 8 glasses", "750 of 2,000 ml". */
fun AppData.waterProgress(s: HabitDayStatus): String =
    "${waterAmount(s.value)} of ${waterAmount(s.goal)} $waterUnitName"

/** The line under a habit's name. */
fun AppData.detail(habit: Habit, s: HabitDayStatus): String = when (habit.kind) {
    HabitKind.steps -> "${Format.whole(s.value)} of ${Format.whole(s.goal)} steps"
    HabitKind.exercise -> when {
        habit.source == HabitSource.health ->
            if (s.done && s.value < s.goal) "Done" else "${Format.whole(s.value)} of ${Format.whole(s.goal)} min"
        s.done -> "Done"
        else -> "Tap when you've exercised"
    }
    HabitKind.water -> waterProgress(s)
    HabitKind.sleep -> "${Format.compact(s.value)} of ${Format.compact(s.goal)} h"
    else -> if (habit.input == InputType.tick) {
        if (s.done) "Done" else if (habit.kind == HabitKind.diet) "Tap when you've eaten well" else "Not done yet"
    } else {
        "${Format.compact(s.value)} of ${Format.compact(s.goal)}" + if (habit.unit.isEmpty()) "" else " ${habit.unit}"
    }
}

/** The detail line with the habit's week in it: "Rest day", or "Done · 2 of 4 this week". */
fun AppData.detail(habit: Habit, s: HabitDayStatus, index: DayIndex, day: String, today: String): String {
    val base = detail(habit, s)
    val sd = index.scheduleDay(habit, day, today, settings.weekStartsOn)
    val parts = mutableListOf<String>()
    if (sd.isRest && !s.done) {
        parts += if (s.value > 0) base else "Rest day"
        if (s.value > 0) parts += "rest day"
    } else {
        parts += base
    }
    if (sd.doneThisWeek != null && sd.timesPerWeek != null) parts += "${sd.doneThisWeek} of ${sd.timesPerWeek} this week"
    return parts.joinToString(" · ")
}

/** True when the habit is planned for [day]: not a rest day, or already done anyway. */
fun AppData.isPlanned(habit: Habit, day: String, index: DayIndex, today: String): Boolean =
    index.status(habit, day).done || !index.scheduleDay(habit, day, today, settings.weekStartsOn).isRest
