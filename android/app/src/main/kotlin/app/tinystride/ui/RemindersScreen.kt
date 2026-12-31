package app.tinystride.ui

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Accessibility
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.outlined.Alarm
import androidx.compose.material.icons.outlined.BatterySaver
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import app.tinystride.AppModel
import app.tinystride.core.Reminder
import app.tinystride.core.ReminderKind

private val mainKinds = listOf(ReminderKind.stepsBehind, ReminderKind.water, ReminderKind.moveBreak, ReminderKind.bedtime, ReminderKind.dailyNote)

/** Every reminder with its own switch, time and days. All start off. */
@Composable
fun RemindersScreen() = TabScreen("Reminders", "Each one has its own switch and time.", Icons.Filled.Notifications, end = { SettingsButton() }) {
    val context = LocalContext.current
    val data = AppModel.data
    val anyOn = data.reminders.any { it.isOn } || data.medicines.active.any { it.remind } || data.cycle.enabled && data.cycle.remindBeforePeriod
    if (Asking.notificationsOff && anyOn) Section {
        BlockCell { Text("Notifications are turned off for this app, so reminders can't show.", color = palette.text, style = Type.sub) }
        ActionRow("Allow notifications") { Asking.openNotificationSettings(context) }
    }
    if (Asking.exactOff && anyOn) Section(footer = "Without it, Android may show a reminder some minutes late.") {
        ActionRow("Allow reminders at the exact time", Icons.Outlined.Alarm) { Asking.openAlarmSettings(context) }
    }
    for (kind in mainKinds) AppModel.reminder(kind)?.let { ReminderSection(it) }
    for (r in data.reminders) {
        if (r.kind == ReminderKind.habit && data.habits.any { it.id == r.habitID && !it.archived }) ReminderSection(r)
    }
    val weekly = AppModel.reminder(ReminderKind.weeklyReview)
    if (AppModel.isPro && weekly != null) ReminderSection(weekly)
    else Section { LinkRow("Sunday look-back", Icons.Filled.BarChart, "Pro") { Nav.open(PaywallPage()) } }

    Section(footer = "Some phones, Motorola included, hold reminders back to save battery. If yours come late, open Tinystride's settings here, tap Battery and choose Unrestricted.") {
        ActionRow("If reminders come late", Icons.Outlined.BatterySaver) { Asking.openAppSettings(context) }
    }
}

@Composable
private fun ReminderSection(r: Reminder) {
    val habit = r.habitID?.let { AppModel.habit(it) }
    val (title, icon, about) = when (r.kind) {
        ReminderKind.stepsBehind -> Triple("Behind on steps", Icons.AutoMirrored.Filled.DirectionsWalk, "Fires only if you're under your step goal, and says how many steps are left.")
        ReminderKind.water -> Triple("Water", Icons.Filled.WaterDrop, "Every few hours inside the window. Stops for the day once you reach your water goal.")
        ReminderKind.moveBreak -> Triple("Move break", Icons.Filled.Accessibility, "A nudge to stand up and move inside your work hours.")
        ReminderKind.bedtime -> Triple("Bedtime", Icons.Filled.Bedtime, "A nudge to start winding down.")
        ReminderKind.weeklyReview -> Triple("Sunday look-back", Icons.Filled.BarChart, "Opens your weekly look-back.")
        ReminderKind.dailyNote -> Triple("Morning progress note", Icons.Filled.AutoAwesome, "The same line as at the top of Today, as a notification. Skipped on days with nothing to say.")
        else -> Triple(habit?.name ?: "Habit", habit?.let { HabitIcons.of(it.icon) } ?: Icons.Filled.Notifications, "Skipped once you've done this habit for the day.")
    }
    fun update(new: Reminder) = AppModel.update(new)
    val rings = r.isOn && r.ringsAsAlarm && r.canRingAsAlarm
    Section(footer = if (rings) "$about Rings like a clock alarm, even when the phone is silent, until you tap Done." else about) {
        ToggleRow(title, r.isOn, icon) { on ->
            update(r.copy(isOn = on))
            if (on) Asking.notifications()
        }
        if (r.isOn) Options(r, ::update)
    }
}

@Composable
private fun ColumnScope.Options(r: Reminder, update: (Reminder) -> Unit) {
    if (r.repeatsInWindow) {
        TimeRow("From", r.windowStart) { update(r.copy(windowStart = it)) }
        TimeRow("Until", r.windowEnd) { update(r.copy(windowEnd = it)) }
        ChoiceRow("Every", listOf(30 to "30 minutes", 45 to "45 minutes", 60 to "1 hour", 90 to "90 minutes", 120 to "2 hours", 180 to "3 hours"),
            r.intervalMinutes, "${r.intervalMinutes} minutes") { update(r.copy(intervalMinutes = it)) }
    } else {
        TimeRow("Time", r.time) { update(r.copy(time = it)) }
    }
    BlockCell { WeekdayPicker(r.weekdays) { update(r.copy(weekdays = it)) } }
    if (r.canRingAsAlarm) ToggleRow("Ring as an alarm", r.ringsAsAlarm, Icons.Outlined.Alarm) { update(r.copy(ringsAsAlarm = it)) }
}
