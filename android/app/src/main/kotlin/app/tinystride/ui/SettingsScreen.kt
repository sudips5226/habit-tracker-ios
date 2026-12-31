package app.tinystride.ui

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.CreateDocument
import androidx.activity.result.contract.ActivityResultContracts.OpenDocument
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Archive
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.FormatQuote
import androidx.compose.material.icons.outlined.Medication
import androidx.compose.material.icons.outlined.Restore
import androidx.compose.material.icons.outlined.Save
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.Sync
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.tinystride.AppModel
import app.tinystride.BuildConfig
import app.tinystride.core.AppData
import app.tinystride.core.Backup
import app.tinystride.core.CSVExport
import app.tinystride.core.CSVImport
import app.tinystride.core.Defaults
import app.tinystride.core.Format
import app.tinystride.core.Habit
import app.tinystride.core.HabitKind
import app.tinystride.core.WaterUnit
import app.tinystride.core.habit
import app.tinystride.phone.Files
import app.tinystride.phone.Syncing
import java.io.IOException

/** Opened from the gear at the top right of every tab. */
class SettingsPage : Page() {
    private var deleting by mutableStateOf<Habit?>(null)

    @Composable override fun Show() {
        PageScreen("Settings") {
            ProSection()
            CountingSection()
            GoalsSection()
            HabitsSection()
            TopOfTodaySection()
            MedicinesSection()
            CycleSection()
            Section("Sync", "Optional. Keeps an iPhone and an Android phone the same.") {
                LinkRow("Sync with your other phone", Icons.Outlined.Sync, if (Syncing.status.stopped) "Stopped" else if (Syncing.isOn) "On" else "Off") { Nav.open(SyncPage()) }
            }
            BackupSection()
            Section("About", if (Syncing.isOn) "No ads, no tracking. Only what you sync leaves this phone." else "Everything stays on this phone unless you turn on Sync. No ads, no tracking.") {
                InfoRow("App", "Tinystride for Android")
                InfoRow("Version", "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
            }
        }
        deleting?.let { h ->
            Confirm("Delete ${h.name}?", "This removes the habit, everything logged for it and its reminder.", "Delete habit and history",
                { AppModel.delete(h) }, { deleting = null })
        }
    }

    @Composable
    private fun ProSection() = Section(footer = if (AppModel.isPro) null else "One-time purchase: sleep, the Sunday look-back, the month report, the doctor summary, export and unlimited habits.") {
        LinkRow(if (AppModel.isPro) "Pro is unlocked" else "Unlock Pro", Icons.Filled.Star) { Nav.open(PaywallPage()) }
        if (AppModel.isPro) {
            val context = LocalContext.current
            ActionRow("Export data as CSV", Icons.Outlined.Share) {
                val file = Files.shareFile(context, "Tinystride export ${AppModel.today}.csv")
                file.writeText(CSVExport.make(AppModel.data))
                Files.share(context, file, "text/csv")
            }
        }
    }

    @Composable
    private fun GoalsSection() {
        val data = AppModel.data
        val settings = data.settings
        Section("Goals and units") {
            data.habit(HabitKind.steps)?.let { GoalRow(it, "Steps: ") }
            data.habit(HabitKind.exercise)?.let { GoalRow(it, "Exercise: ") }
            data.habit(HabitKind.water)?.let { GoalRow(it, "Water: ") }
            ChoiceRow("Water in", listOf(WaterUnit.glasses to "Glasses", WaterUnit.millilitres to "Millilitres"), settings.waterUnit) { unit -> AppModel.settings { it.copy(waterUnit = unit) } }
            ChoiceRow("Glass size", listOf(200.0, 250.0, 300.0, 350.0, 400.0, 500.0).map { it to "${Format.whole(it)} ml" }, settings.glassML, "${Format.whole(settings.glassML)} ml") { ml ->
                AppModel.settings { it.copy(glassML = ml) }
            }
        }
    }

    @Composable
    private fun HabitsSection() {
        val data = AppModel.data
        val add = "Add habits of your own with + on the Today screen. Delete or archive one from its History page."
        Section("Habits on the Today screen", if (AppModel.isPro) add else "Free version: up to ${Defaults.freeCustomHabits} habits of your own. $add") {
            for (kind in listOf(HabitKind.steps, HabitKind.exercise, HabitKind.water)) data.habit(kind)?.let { h ->
                ToggleRow(h.name, h.enabled, HabitIcons.of(h.icon), palette.tone(h)) { AppModel.setEnabled(kind, it) }
            }
            for (h in data.habits.filter { it.kind == HabitKind.custom && !it.archived }) {
                ToggleRow(h.name, h.enabled, HabitIcons.of(h.icon), palette.tone(h)) { AppModel.update(h.copy(enabled = it)) }
            }
            val archived = data.habits.count { it.kind == HabitKind.custom && it.archived }
            if (archived > 0) LinkRow("Archived habits", Icons.Outlined.Archive, "$archived") { Nav.open(ArchivedPage()) }
            val sleep = data.habit(HabitKind.sleep)
            if (AppModel.isPro && sleep != null) ToggleRow(sleep.name, sleep.enabled, Icons.Filled.Bedtime, palette.tone(sleep)) { AppModel.setEnabled(HabitKind.sleep, it) }
            else LinkRow("Sleep", Icons.Filled.Bedtime, "Pro") { Nav.open(PaywallPage()) }
        }
    }

    @Composable
    private fun TopOfTodaySection() {
        val s = AppModel.data.settings
        Section("Top of Today", "The progress note is one line about your own habits, worked out from what you logged up to yesterday. The daily line is a short line that changes each day; the Daily line widget shows the same one.") {
            ToggleRow("Progress note", s.showProgressNote, Icons.Outlined.AutoAwesome) { on -> AppModel.settings { it.copy(showProgressNote = on) } }
            ToggleRow("Daily line", s.showDailyLine, Icons.Outlined.FormatQuote) { on -> AppModel.settings { it.copy(showDailyLine = on) } }
        }
    }

    @Composable
    private fun MedicinesSection() {
        val count = AppModel.medicines.active.size
        Section("Medicines", "Widgets and the lock screen say \"Medicine\" unless you turn names on, and a medicine with a hidden name always stays hidden. The doctor summary is a PDF of what you logged, with only the parts you pick.") {
            LinkRow("Medicines", Icons.Outlined.Medication, if (count == 0) "None" else "$count") { Nav.open(MedicinesPage()) }
            ToggleRow("Names in widgets and on the lock screen", AppModel.data.settings.widgetMedicineNames, Icons.Outlined.VisibilityOff) { on -> AppModel.settings { it.copy(widgetMedicineNames = on) } }
            LinkRow("Doctor summary (PDF)", Icons.Outlined.Description, if (AppModel.isPro) null else "Pro") { Nav.open(DoctorPage()) }
        }
    }

    @Composable
    private fun CycleSection() = Section("Cycle", "Adds a Cycle tab for logging periods and seeing predictions. Turning it off hides the tab and keeps what you've logged.") {
        ToggleRow("Period tracker", AppModel.cycle.enabled, Icons.Outlined.WaterDrop, palette.pinkText) { on ->
            AppModel.cycle { enabled = on }
            if (!on && Nav.tab == Tab.cycle) Nav.tab = Tab.today
        }
        if (AppModel.cycle.enabled) LinkRow("Cycle settings", Icons.Outlined.Tune) { Nav.open(CycleSettingsPage()) }
    }
}

/** Where steps, exercise and sleep come from on this phone. Shared with the welcome page. */
@Composable
fun CountingSection() {
    val context = LocalContext.current
    Section("Steps, exercise and sleep",
        "This phone counts steps by itself, also while the app is closed. Health Connect adds steps, exercise and, with Pro, sleep from a watch or another fitness app; Tinystride only reads from it. With both on, the higher step count is used. With both off, you type them in.") {
        ToggleRow("Count steps with this phone", Asking.counting, Icons.AutoMirrored.Filled.DirectionsWalk, enabled = !Asking.busy) { Asking.countSteps(context, it) }
        ToggleRow("Read from Health Connect", Asking.healthConnect, Icons.Outlined.FavoriteBorder, enabled = !Asking.busy) { Asking.useHealthConnect(context, it) }
        if (Asking.counting || Asking.healthConnect) Cell({ Asking.refreshSteps(context) }, !Asking.busy) {
            RowText("Update now", palette.accent)
            if (Asking.busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.5.dp)
        }
        Asking.stepsNote?.let { note ->
            BlockCell { Text(note, color = palette.orange, style = Type.foot) }
            ActionRow("Open Tinystride's settings in Android", Icons.Outlined.Settings) { Asking.openAppSettings(context) }
        }
    }
}

/** Archived habits: bring one back to Today, or delete it for good. */
class ArchivedPage : Page() {
    private var deleting by mutableStateOf<Habit?>(null)

    @Composable override fun Show() {
        val list = AppModel.data.habits.filter { it.kind == HabitKind.custom && it.archived }
        PageScreen("Archived habits") {
            if (list.isEmpty()) Empty("Nothing archived", "Habits you archive are kept here with their history.")
            else Section {
                for (h in list) Cell {
                    RowIcon(HabitIcons.of(h.icon), palette.tone(h))
                    RowText(h.name)
                    TextButton({
                        if (!AppModel.unarchive(h)) Nav.message = Nav.Message("You're at the free limit", "Archive or delete another habit first, or unlock Pro for unlimited habits.")
                    }) { Text("Restore", style = Type.body) }
                    MoreMenu("More for ${h.name}", "Delete" to { deleting = h })
                }
            }
        }
        deleting?.let { h -> Confirm("Delete ${h.name}?", "This removes the habit and everything logged for it.", "Delete habit and history", { AppModel.delete(h) }, { deleting = null }) }
    }
}

// MARK: Backup

/** Reading a picked file and asking before anything is replaced. Also used for a file opened from another app. */
object Restoring {
    var pending by mutableStateOf<AppData?>(null)
        private set
    private const val maxBytes = 40 * 1024 * 1024

    fun open(context: android.content.Context, uri: Uri) {
        val bytes = try { Files.read(context, uri, maxBytes) } catch (e: Exception) {
            return say("Couldn't open the file", "Try saving it on this phone first, then pick it again.")
        }
        read(bytes.decodeToString().removePrefix("\uFEFF"))
    }

    fun read(text: String) = try {
        if (text.startsWith("date,habit", ignoreCase = true)) say("History added", describe(AppModel.importCSV(text)))
        else pending = Backup.read(text)
    } catch (e: Backup.Failure) {
        if (e.problem == Backup.Problem.newerVersion) say("Made by a newer version", "Update the app, then restore this backup.")
        else say("Not a backup", "Pick a backup file or the CSV export from this app.")
    }

    private fun say(title: String, text: String) { Nav.message = Nav.Message(title, text) }

    private fun describe(r: CSVImport.Result) = listOfNotNull("Filled in ${r.daysAdded} habit days.",
        if (r.daysSkipped > 0) "Left ${r.daysSkipped} days that already had something logged." else null,
        if (r.habitsAdded.isNotEmpty()) "Added ${r.habitsAdded.joinToString(", ")}." else null,
        if (r.habitsLeftOut.isNotEmpty()) "Left out ${r.habitsLeftOut.joinToString(", ")}: the free version has room for 3 habits of your own." else null).joinToString(" ")

    @Composable
    fun Dialog() {
        val b = pending ?: return
        val days = remember(b) { (b.logs.map { it.day } + b.snapshots.map { it.day }).toSet().size }
        Confirm("Restore ${b.habits.count { !it.archived }} habits and $days days of history?",
            "This replaces the habits, history, medicines and reminders on this phone. " + (if (Syncing.isOn) "The next sync adds back what your other phone has. " else "") +
                "Back up first if you might want them.", "Replace with the backup", {
                AppModel.restore(b)
                Nav.message = Nav.Message("Restored", "Your habits, history and reminders are back.")
            }, { pending = null })
    }
}

@Composable
private fun BackupSection() {
    val context = LocalContext.current
    val save = rememberLauncherForActivityResult(CreateDocument("application/json")) { uri ->
        if (uri != null) try {
            Files.write(context, uri, Backup.make(AppModel.data))
            Nav.message = Nav.Message("Backup saved", "Keep the file somewhere safe. It opens on an iPhone or an Android phone with Tinystride.")
        } catch (e: IOException) {
            Nav.message = Nav.Message("Backup not saved", "Try another folder.")
        }
    }
    val open = rememberLauncherForActivityResult(OpenDocument()) { uri -> if (uri != null) Restoring.open(context, uri) }
    Section("Backup", "Save the backup on this phone or in Google Drive. The file works on iPhone and Android, so it also moves everything between the two. Restoring a backup replaces what's on this phone. Restoring the CSV export only fills in days that have nothing logged.") {
        ActionRow("Back up to a file", Icons.Outlined.Save) { save.launch(Backup.fileName(AppModel.today)) }
        ActionRow("Restore from a file", Icons.Outlined.Restore) { open.launch(arrayOf("*/*")) }
    }
}
