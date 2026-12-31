package app.tinystride.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.tinystride.AppModel
import app.tinystride.core.DayKey
import app.tinystride.core.Format
import app.tinystride.core.Habit
import app.tinystride.core.HabitColor
import app.tinystride.core.HabitKind
import app.tinystride.core.HabitSchedule
import app.tinystride.core.HabitSource
import app.tinystride.core.InputType
import app.tinystride.core.WaterUnit
import app.tinystride.core.allWeekdays
import app.tinystride.core.rounded

/** One habit's history (the last five weeks), streak and daily goal. */
class HabitDetailPage(private val id: String) : Page() {
    private var dialog by mutableStateOf<String?>(null)
    private val weeks = 5

    @Composable override fun Show() {
        val habit = AppModel.habit(id)
        if (habit == null) {
            PageScreen("Habit") { Empty("Habit not found", "It may have been deleted.") }
            return
        }
        val days = gridDays()
        val shown = days.filterNotNull()
        val done = shown.count { AppModel.status(habit, it).done }
        val planned = shown.count { AppModel.isPlanned(habit, it) }
        PageScreen(habit.name) {
            Section {
                Cell {
                    val s = AppModel.status(habit)
                    Ring(s.fraction, palette.tint(habit), 66, 8f) {
                        Icon(if (s.done) Icons.Filled.Check else HabitIcons.of(habit), null, Modifier.size(25.dp), palette.tone(habit))
                    }
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                        Text(AppModel.detail(habit), color = palette.text, style = Type.headline)
                        Text(streakText(AppModel.streak(habit), habit.schedule.isDaily), color = palette.secondary, style = Type.sub)
                    }
                }
            }
            Section("Last $weeks weeks", if (habit.schedule.isDaily) "Done on $done of the days shown."
                else "Done on $done days. $planned of the days shown were planned; the faded ones were rest days.") {
                BlockCell { CalendarGrid(habit, days) }
            }
            if (habit.canHaveRestDays) {
                Section("Days", ScheduleEditor.footer) { ScheduleEditor.Rows(habit.schedule) { AppModel.setSchedule(habit, it) } }
            }
            if (habit.kind == HabitKind.steps || habit.kind == HabitKind.exercise || habit.kind == HabitKind.water ||
                habit.kind == HabitKind.custom && habit.input != InputType.tick) {
                Section("Daily goal") { GoalRow(habit) }
            }
            if (habit.kind in AppModel.healthKinds) {
                Note(if (habit.source == HabitSource.health) "Filled in by the phone. You can switch to logging by hand in Settings."
                    else "Logged by hand. Turn on counting in Settings to fill this in automatically.")
            }
            if (habit.kind == HabitKind.custom) {
                Section(footer = "Archiving takes the habit off Today and keeps its history, so you can bring it back from Settings. Deleting removes the habit and everything logged for it.") {
                    ActionRow("Archive this habit") { dialog = "archive" }
                    ActionRow("Delete this habit", color = palette.red) { dialog = "delete" }
                }
            } else {
                Section(footer = "Built-in habits can't be deleted. You can turn them back on in Settings.") {
                    ActionRow("Hide from Today") {
                        AppModel.setEnabled(habit.kind, false)
                        Nav.close(this@HabitDetailPage)
                    }
                }
            }
        }
        when (dialog) {
            "archive" -> Confirm("Archive ${habit.name}?", null, "Archive", { Nav.close(this); AppModel.archive(habit) }, { dialog = null }, danger = false)
            "delete" -> Confirm("Delete ${habit.name}?", "This removes everything logged for ${habit.name}. It can't be undone, unless you have a backup file.",
                "Delete habit and history", { Nav.close(this); AppModel.delete(habit) }, { dialog = null })
        }
    }

    private fun streakText(streak: Int, daily: Boolean) = when (streak) {
        0 -> "No streak yet"
        1 -> if (daily) "1 day in a row" else "1 day without a miss"
        else -> if (daily) "$streak days in a row" else "$streak days without a miss"
    }

    /** Day keys in weeks of seven, starting on this phone's first weekday. Null marks days after today. */
    private fun gridDays(): List<String?> {
        val today = AppModel.today
        val start = DayKey.adding(-(weekOrder().indexOf(DayKey.weekday(today)) + 7 * (weeks - 1)), today)
        return (0 until 7 * weeks).map { DayKey.adding(it, start) }.map { if (it > today) null else it }
    }

    @Composable
    private fun CalendarGrid(habit: Habit, days: List<String?>) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            for (day in weekOrder()) Text(weekdayLetter(day), Modifier.weight(1f).clearAndSetSemantics { }, palette.secondary,
                style = Type.caption.copy(fontWeight = FontWeight.SemiBold), textAlign = TextAlign.Center)
        }
        for (week in days.chunked(7)) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for (day in week) {
                    if (day == null) { Box(Modifier.weight(1f)); continue }
                    val done = AppModel.status(habit, day).done
                    val rest = !done && !AppModel.isPlanned(habit, day)
                    val shape = RoundedCornerShape(8.dp)
                    Box(Modifier.weight(1f).alpha(if (rest) 0.4f else 1f).background(if (done) palette.tone(habit) else palette.faint, shape)
                        .border(2.dp, if (day == AppModel.today) palette.tint(habit) else Color.Transparent, shape).heightIn(min = 33.dp)
                        .clearAndSetSemantics { contentDescription = "${dateText(day, "EEEEdMMMM")}, ${if (done) "done" else if (rest) "rest day" else "not done"}" },
                        Alignment.Center) {
                        Text(day.takeLast(2).toInt().toString(), color = if (done) (if (palette.dark) Color.Black else Color.White) else palette.text, style = Type.caption)
                    }
                }
            }
        }
    }
}

/** The goal as a stepper, in the person's own unit. Also used in Settings. */
@Composable
fun GoalRow(habit: Habit, label: String = "") {
    val settings = AppModel.data.settings
    fun set(goal: Double) = AppModel.setGoal(habit.id, goal)
    when {
        habit.kind == HabitKind.steps -> StepperRow("$label${Format.whole(habit.goal)}${if (label.isEmpty()) " steps" else ""}", habit.goal, 1000.0..50000.0, 500.0, "Steps a day", ::set)
        habit.kind == HabitKind.exercise -> StepperRow("$label${Format.whole(habit.goal)} ${if (label.isEmpty()) "minutes" else "min"}", habit.goal, 5.0..240.0, 5.0, onChange = ::set)
        habit.kind == HabitKind.water && settings.waterUnit == WaterUnit.glasses -> {
            val glass = maxOf(settings.glassML, 1.0)
            val glasses = (habit.goal / glass).rounded()
            StepperRow("$label${Format.compact(glasses)} glasses${if (label.isEmpty()) " of ${Format.whole(glass)} ml" else ""}", glasses, 1.0..20.0, 1.0) { set(it * glass) }
        }
        habit.kind == HabitKind.water -> StepperRow("$label${Format.whole(habit.goal)} ml", habit.goal, 250.0..6000.0, 250.0, onChange = ::set)
        else -> StepperRow("$label${Format.compact(habit.goal)} ${habit.unit}".trim(), habit.goal, 1.0..10000.0, 1.0, "Daily goal", ::set)
    }
}

/** Every day, some weekdays, or a number of days a week. */
object ScheduleEditor {
    const val footer = "Rest days don't break the streak, and a tick on a rest day still counts."

    @Composable
    fun Rows(schedule: HabitSchedule, onChange: (HabitSchedule) -> Unit) {
        BlockCell {
            Segments(listOf(HabitSchedule.Kind.daily to "Every day", HabitSchedule.Kind.weekdays to "Set days", HabitSchedule.Kind.perWeek to "Days a week"), schedule.kind) { kind ->
                // Set days starts from Mon, Wed, Fri rather than every day.
                val days = if (kind == HabitSchedule.Kind.weekdays && (schedule.weekdays.isEmpty() || schedule.weekdays == allWeekdays)) setOf(2, 4, 6) else schedule.weekdays
                val times = if (schedule.timesPerWeek in 1..6) schedule.timesPerWeek else 4
                onChange(HabitSchedule(kind, days, times))
            }
            if (schedule.kind == HabitSchedule.Kind.weekdays) WeekdayPicker(schedule.weekdays) { onChange(schedule.copy(weekdays = it)) }
        }
        if (schedule.kind == HabitSchedule.Kind.perWeek) {
            StepperRow(if (schedule.timesPerWeek == 1) "Once a week" else "${schedule.timesPerWeek} days a week", schedule.timesPerWeek, 1..6) {
                onChange(schedule.copy(timesPerWeek = it))
            }
        }
    }
}

/** Add a habit of your own: a yes/no tick or a count with a daily target. */
class AddHabitPage : Page() {
    private var name by mutableStateOf("")
    private var input by mutableStateOf(InputType.tick)
    private var goal by mutableStateOf(10.0)
    private var unit by mutableStateOf("")
    private var icon by mutableStateOf("star.fill")
    private var color by mutableStateOf(HabitColor.purple)
    private var schedule by mutableStateOf(HabitSchedule.daily)

    @Composable override fun Show() = PageScreen("New habit", "Add", name.isNotBlank(), onSave = {
        AppModel.addHabit(name.trim(), icon, color, input, goal, unit.trim(), schedule)
        Nav.close(this)
    }) {
        Section {
            FieldRow(name, "Name, e.g. Read 10 pages") { name = it.take(60) }
            BlockCell { Segments(listOf(InputType.tick to "Done or not", InputType.count to "Count"), input) { input = it } }
            if (input == InputType.count) {
                StepperRow("Daily target: ${Format.compact(goal)}", goal, 1.0..1000.0, 1.0, "Daily target") { goal = it }
                FieldRow(unit, "Unit, e.g. pages") { unit = it.take(20) }
            }
        }
        Section("Days", ScheduleEditor.footer) { ScheduleEditor.Rows(schedule) { schedule = it } }
        Section("Icon") {
            BlockCell {
                for (row in HabitIcons.choices.chunked(6)) Row(Modifier.fillMaxWidth()) {
                    for (i in 0 until 6) {
                        val symbol = row.getOrNull(i)
                        Box(Modifier.weight(1f), Alignment.Center) {
                            if (symbol != null) Box(Modifier.size(46.dp).clip(CircleShape).background(if (icon == symbol) palette.tint(color.name).copy(alpha = 0.25f) else Color.Transparent)
                                .selectable(icon == symbol, role = Role.RadioButton) { icon = symbol }
                                .semantics { contentDescription = symbol.removeSuffix(".fill").replace('.', ' ') }, Alignment.Center) {
                                Icon(HabitIcons.of(symbol), null, Modifier.size(26.dp), palette.tone(color.name))
                            }
                        }
                    }
                }
            }
        }
        Section("Colour") {
            BlockCell {
                for (row in HabitColor.entries.chunked(5)) Row(Modifier.fillMaxWidth()) {
                    for (c in row) Box(Modifier.weight(1f), Alignment.Center) {
                        Box(Modifier.size(46.dp).clip(CircleShape).selectable(color == c, role = Role.RadioButton) { color = c }.semantics { contentDescription = c.name }, Alignment.Center) {
                            Box(Modifier.size(34.dp).background(palette.tint(c.name), CircleShape).border(if (color == c) 3.dp else 0.dp, if (color == c) palette.text else Color.Transparent, CircleShape))
                        }
                    }
                }
            }
        }
    }
}
