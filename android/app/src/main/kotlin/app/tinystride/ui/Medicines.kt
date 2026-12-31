package app.tinystride.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Medication
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.Keyboard
import androidx.compose.material.icons.outlined.PhotoCamera
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.tinystride.AppModel
import app.tinystride.core.Medicine
import app.tinystride.core.MedicineShare
import app.tinystride.core.TimeOfDay
import app.tinystride.core.newId
import app.tinystride.phone.Files
import java.time.Instant

private const val noAdvice = "Tinystride records what you enter and when you mark a dose. It doesn't give dose advice."

/** The Medicines tab: all of today's doses, then the list. Shown once a medicine is added. */
@Composable
fun MedicinesScreen() = TabScreen("Medicines", "Today's doses, and everything you take.", Icons.Filled.Medication, end = {
    BarIcon(Icons.Filled.Add, "Add a medicine") { Nav.open(AddMedicinePage()) }
    SettingsButton()
}) {
    val doses = AppModel.medicines.doses(AppModel.today, minuteClock())
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Today", Modifier, palette.secondary, style = Type.sub.copy(fontWeight = FontWeight.SemiBold))
        if (doses.isEmpty()) Text("No doses planned today.", color = palette.secondary, style = Type.body)
        for (dose in doses) DoseCard(dose)
    }
    MedicineList()
}

/** Settings > Medicines, for when the tab isn't there yet. */
class MedicinesPage : Page() {
    @Composable override fun Show() = PageScreen("Medicines") { MedicineList() }
}

@Composable
private fun MedicineList() {
    val today = AppModel.today
    val data = AppModel.medicines
    var refill by remember { mutableStateOf<Medicine?>(null) }
    val current = data.current(today)

    Section("Your medicines".takeIf { current.isNotEmpty() },
        "$noAdvice If you miss a dose or aren't sure what to do, ask your doctor or pharmacist.") {
        for (m in current) Cell({ Nav.open(MedicineEditorPage(m)) }) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                Text(m.name, color = palette.text, style = Type.headline)
                val course = m.courseText(today)
                if (course != null) Text(course, color = palette.accent, style = Type.sub.copy(fontWeight = FontWeight.Medium))
                else if (m.courseDays != null && m.startDay > today) Text("Starts ${shortDate(m.startDay)}", color = palette.secondary, style = Type.sub)
                Text(m.times.map { timeText(it) }.joinToString(", "), color = palette.secondary, style = Type.sub)
                if (m.expiry.isNotEmpty()) Text("Expires ${m.expiry}", color = palette.secondary, style = Type.foot)
                data.stockText(m)?.let { Text(it, color = if (data.isRunningLow(m, today)) palette.orange else palette.secondary, style = Type.foot) }
            }
            if (m.stock != null) MoreMenu("More for ${m.name}", "Add a new box" to { refill = m }, "Change" to { Nav.open(MedicineEditorPage(m)) })
        }
        ActionRow("Add from a photo of the pack", Icons.Outlined.PhotoCamera) { Nav.open(PackPhotoPage()) }
        ActionRow("Type it in", Icons.Filled.Add) { Nav.open(MedicineEditorPage(blankMedicine(), isNew = true)) }
        if (current.isNotEmpty()) ActionRow("Share medicines as a file", Icons.Outlined.Share) { Nav.open(ShareMedicinesPage()) }
    }

    val finished = data.finished(today)
    if (finished.isNotEmpty()) Section("Finished") {
        for (m in finished) Cell {
            Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                Text(m.name, color = palette.text, style = Type.headline)
                m.lastDay?.let { Text("${m.courseDays}-day course, ended ${shortDate(it)}", color = palette.secondary, style = Type.sub) }
            }
            MoreMenu("More for ${m.name}",
                "Extend the course" to { Nav.open(MedicineEditorPage(m)) },
                "Start a new course" to { Nav.open(MedicineEditorPage(m.copy(id = newId(), startDay = today, created = Instant.now()))) })
        }
    }

    refill?.let { m ->
        AmountDialog("Add to ${m.name}", m.unit, 0.0, { refill = null }) { amount -> AppModel.change { medicines.refill(m.id, amount) } }
    }
}

fun blankMedicine() = Medicine(name = "", times = listOf(TimeOfDay(8)), startDay = AppModel.today, created = Instant.now())

/** The + menu's Medicine choice: from a photo of the pack, or typed in. */
class AddMedicinePage : Page() {
    @Composable override fun Show() = PageScreen("Add a medicine", close = true) {
        Section(footer = noAdvice) {
            ActionRow("Take or pick a photo of the pack", Icons.Outlined.PhotoCamera) { Nav.close(this@AddMedicinePage); Nav.open(PackPhotoPage()) }
            ActionRow("Type it in", Icons.Outlined.Keyboard) { Nav.close(this@AddMedicinePage); Nav.open(MedicineEditorPage(blankMedicine(), isNew = true)) }
        }
    }
}

// MARK: Sharing

/** Pick medicines and send them as a .tinystride file, for example on WhatsApp. */
class ShareMedicinesPage : Page() {
    private var picked by mutableStateOf(emptySet<String>())

    @Composable override fun Show() {
        val context = LocalContext.current
        val list = AppModel.medicines.current(AppModel.today)
        PageScreen("Share medicines") {
            Section(footer = "The file holds each medicine's name, dose, unit, times, days and course. It doesn't hold what you marked, your stock or anything else. The person who opens it checks each medicine before it's added on their phone, Android or iPhone.") {
                for (m in list) {
                    val on = m.id in picked
                    Cell({ picked = if (on) picked - m.id else picked + m.id }, modifier = Modifier.ticked(on)) {
                        Icon(if (on) Icons.Filled.CheckCircle else Icons.Outlined.Circle, null, tint = if (on) palette.accent else palette.secondary)
                        Column(Modifier.weight(1f)) {
                            Text(m.name, color = palette.text, style = Type.body)
                            Text(summary(m), color = palette.secondary, style = Type.foot)
                        }
                    }
                }
            }
            Section {
                ActionRow("Send the file", Icons.AutoMirrored.Outlined.Send, enabled = list.any { it.id in picked }) {
                    val file = Files.shareFile(context, MedicineShare.fileName(AppModel.data.buddy.displayName))
                    file.writeText(MedicineShare.make(list.filter { it.id in picked }))
                    Files.share(context, file, "application/octet-stream")
                }
            }
        }
    }
}

@Composable
private fun summary(m: Medicine, withEnd: Boolean = false): String = listOfNotNull(m.amount(m.perDose), m.times.map { timeText(it) }.joinToString(", "),
    m.courseDays?.let { "$it-day course" + if (withEnd) " to ${shortDate(m.lastDay!!)}" else "" }).joinToString(" · ")

/** What a shared medicine file holds. Nothing is saved until each medicine is checked in the usual form. */
class ImportMedicinesPage(private val items: List<Medicine>) : Page() {
    private var added by mutableStateOf(emptySet<String>())

    @Composable override fun Show() = PageScreen("Medicines to add", if (added.isEmpty()) null else "Done", close = true, onSave = { Nav.close(this) }) {
        Section("In this file", "Tap each medicine to check its dose, times and course, then save it. Nothing is added and no reminders start until you do. Tinystride doesn't give dose advice; follow what your doctor or the label says.") {
            for (m in items) {
                val done = m.id in added
                Cell({ Nav.open(MedicineEditorPage(m) { added = added + m.id }) }, !done) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                        Text(m.name, color = palette.text, style = Type.headline)
                        Text(summary(m, withEnd = true), color = palette.secondary, style = Type.sub)
                        val mine = MedicineShare.existing(m, AppModel.medicines)
                        if (mine != null && !done) Text("You already have ${mine.name}. Adding this makes a second one.", color = palette.orange, style = Type.foot)
                    }
                    if (done) Icon(Icons.Filled.CheckCircle, "Added", tint = palette.green)
                    else Text("Check", color = palette.accent, style = Type.sub.copy(fontWeight = FontWeight.SemiBold))
                }
            }
        }
    }
}
