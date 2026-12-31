package app.tinystride.core

import java.time.Instant

object Defaults {
    const val stepGoal = 8000.0
    const val exerciseMinutes = 30.0
    const val waterML = 2000.0
    const val sleepHours = 7.0
    const val devMinutes = 60.0
    /** Custom habits in the free app. Pro removes the limit. */
    const val freeCustomHabits = 3

    fun builtInHabit(kind: HabitKind, order: Int, now: Instant = Instant.now()): Habit? = when (kind) {
        HabitKind.steps -> Habit(kind = kind, name = "Steps", icon = "figure.walk", color = "green",
            goal = stepGoal, unit = "steps", input = InputType.count, order = order, created = now)
        HabitKind.exercise -> Habit(kind = kind, name = "Exercise", icon = "figure.run", color = "orange",
            goal = exerciseMinutes, unit = "min", input = InputType.tick, order = order, created = now)
        HabitKind.diet -> Habit(kind = kind, name = "Ate well", icon = "fork.knife", color = "mint",
            goal = 1.0, unit = "", input = InputType.tick, order = order, created = now)
        HabitKind.water -> Habit(kind = kind, name = "Water", icon = "drop.fill", color = "blue",
            goal = waterML, unit = "ml", input = InputType.count, order = order, created = now)
        HabitKind.sleep -> Habit(kind = kind, name = "Sleep", icon = "bed.double.fill", color = "indigo",
            goal = sleepHours, unit = "h", input = InputType.duration, order = order, enabled = false, created = now)
        HabitKind.devTime -> Habit(kind = kind, name = "Dev time", icon = "laptopcomputer", color = "purple",
            goal = devMinutes, unit = "min", input = InputType.duration, order = order, enabled = false, created = now)
        HabitKind.custom -> null
    }

    fun reminder(kind: ReminderKind, habitID: String? = null): Reminder = when (kind) {
        ReminderKind.stepsBehind -> Reminder(kind = kind, time = TimeOfDay(19))
        ReminderKind.water -> Reminder(kind = kind, time = TimeOfDay(9), windowStart = TimeOfDay(9),
            windowEnd = TimeOfDay(20), intervalMinutes = 120)
        ReminderKind.moveBreak -> Reminder(kind = kind, time = TimeOfDay(10), weekdays = setOf(2, 3, 4, 5, 6),
            windowStart = TimeOfDay(10), windowEnd = TimeOfDay(18), intervalMinutes = 60)
        ReminderKind.bedtime -> Reminder(kind = kind, time = TimeOfDay(22, 30))
        ReminderKind.weeklyReview -> Reminder(kind = kind, time = TimeOfDay(19), weekdays = setOf(1))
        ReminderKind.habit -> Reminder(kind = kind, habitID = habitID, time = TimeOfDay(20))
        ReminderKind.period -> Reminder(kind = kind, time = TimeOfDay(9))
        ReminderKind.dailyNote -> Reminder(kind = kind, time = TimeOfDay(8))
        ReminderKind.medicine -> Reminder(kind = kind, time = TimeOfDay(8))
    }

    /** A fresh install: the core habits on, sleep off, every reminder off. */
    fun newData(): AppData = AppData.empty().also { ensureBuiltIns(it) }

    /**
     * Adds any built-in habit or reminder that's missing (first run, or an update that
     * brings a new one). Never changes or removes existing ones. True when it changed something.
     */
    fun ensureBuiltIns(data: AppData): Boolean {
        var changed = retireOldBuiltIns(data)
        for (kind in listOf(HabitKind.steps, HabitKind.exercise, HabitKind.water, HabitKind.sleep)) {
            if (data.habits.any { it.kind == kind }) continue
            val order = (data.habits.maxOfOrNull { it.order } ?: -1) + 1
            data.habits += builtInHabit(kind, order)!!
            changed = true
        }
        for (kind in listOf(ReminderKind.stepsBehind, ReminderKind.water, ReminderKind.moveBreak,
            ReminderKind.bedtime, ReminderKind.weeklyReview, ReminderKind.dailyNote)) {
            if (data.reminders.any { it.kind == kind }) continue
            data.reminders += reminder(kind)
            changed = true
        }
        // One reminder per custom habit.
        for (habit in data.habits) {
            if (habit.kind != HabitKind.custom || habit.archived) continue
            if (data.reminders.any { it.kind == ReminderKind.habit && it.habitID == habit.id }) continue
            data.reminders += reminder(ReminderKind.habit, habit.id)
            changed = true
        }
        return changed
    }

    /**
     * Ate well and Dev time stopped being built-in habits (Dec 30, 2026). On data from
     * before that, one with any history becomes an archived habit of the person's own,
     * with every entry kept; one with no history is removed.
     */
    fun retireOldBuiltIns(data: AppData): Boolean {
        if (data.version >= 2) return false
        for (kind in listOf(HabitKind.diet, HabitKind.devTime)) {
            val old = data.habits.firstOrNull { it.kind == kind } ?: continue
            val hasHistory = data.logs.any { it.habitID == old.id } || data.snapshots.any { it.habitID == old.id }
            data.timers = data.timers.filter { it.habitID != old.id }
            if (hasHistory) {
                val kept = old.copy(kind = HabitKind.custom, source = HabitSource.manual, archived = true,
                    input = if (kind == HabitKind.devTime) InputType.count else InputType.tick,
                    icon = if (kind == HabitKind.devTime) "laptopcomputer" else old.icon)
                data.habits = data.habits.map { if (it.id == old.id) kept else it }
                data.reminders = data.reminders.map { if (it.habitID == old.id) it.copy(isOn = false) else it }
            } else {
                data.habits = data.habits.filter { it.id != old.id }
                data.reminders = data.reminders.filter { it.habitID != old.id }
                data.buddy = data.buddy.copy(sharedHabits = data.buddy.sharedHabits - old.id)
            }
        }
        data.version = 2
        return true
    }
}
