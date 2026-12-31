package app.tinystride.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.tinystride.AppModel
import app.tinystride.BuildConfig
import app.tinystride.core.HabitKind
import app.tinystride.core.ReminderKind
import app.tinystride.core.habit

class PaywallPage : Page() {
    @Composable override fun Show() = Paywall("Pro")
}

/** What Pro adds. There's no Play Store product yet, so nothing can be bought here. */
@Composable
fun Paywall(title: String) = PageScreen(title) {
    Section {
        BlockCell {
            Text(if (AppModel.isPro) "Pro is unlocked" else "Tinystride Pro", color = palette.text, style = Type.title2)
            Text(if (AppModel.isPro) "Thank you. Everything below is yours." else "Pay once, keep it. No subscription and no ads.", color = palette.secondary, style = Type.body)
        }
    }
    Section {
        for ((icon, text) in listOf(Icons.Filled.BarChart to "Sunday look-back with charts of your week", Icons.Outlined.CalendarMonth to "Your month report, and a summary PDF for your doctor",
            Icons.Filled.Bedtime to "Sleep from Health Connect",
            Icons.Filled.AddCircle to "As many habits of your own as you like", Icons.Outlined.Share to "Export everything as a CSV file")) {
            Cell { RowIcon(icon); RowText(text) }
        }
    }
    if (!AppModel.isPro) Note("Pro can't be bought on Android yet.")
    if (BuildConfig.PRO_TEST_SWITCH) {
        Section("Test build", "This switch is only in builds you install yourself, so the Pro features can be tried before there's a purchase. It never shows in a Play Store version.") {
            ToggleRow("Pro for testing", AppModel.isPro) { AppModel.setPro(it) }
        }
    }
}

/** First run: how steps are counted, the step goal, and the two main reminders. All of it can be changed later. */
class WelcomePage : Page() {
    private var steps by mutableStateOf(false)
    private var water by mutableStateOf(false)

    private fun finish() {
        AppModel.change {
            for ((kind, on) in listOf(ReminderKind.stepsBehind to steps, ReminderKind.water to water)) {
                if (on) reminders = reminders.map { if (it.kind == kind) it.copy(isOn = true) else it }
            }
            settings = settings.copy(onboarded = true)
        }
        if (steps || water) Asking.notifications()
        Nav.close(this)
    }

    @Composable override fun Show() = PageScreen("Welcome", "Start", close = false, back = false, onSave = ::finish) {
        Section {
            BlockCell {
                Text("Steps, exercise and water, with as little tapping as possible.", color = palette.text, style = Type.body)
                Text("Everything stays on this phone unless you turn on Sync.", color = palette.secondary, style = Type.body)
            }
        }
        CountingSection()
        AppModel.data.habit(HabitKind.steps)?.let { Section("Daily step goal") { GoalRow(it) } }
        Section("Reminders", "Every reminder has its own switch and time in the Reminders tab.") {
            ToggleRow("At 7 PM if I'm behind on steps", steps) { steps = it }
            ToggleRow("Water every 2 hours, 9 AM to 8 PM", water) { water = it }
        }
        Note("Moving from an iPhone? Tap Start, then Settings at the top right, then Restore from a file, and pick your Tinystride backup. Using both phones? Settings, Sync keeps them the same.")
    }
}
