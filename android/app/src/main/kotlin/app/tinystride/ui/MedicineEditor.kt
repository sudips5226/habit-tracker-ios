package app.tinystride.ui

import android.graphics.Bitmap
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.TakePicture
import androidx.compose.foundation.Image
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.PhotoCamera
import androidx.compose.material.icons.outlined.PhotoLibrary
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import app.tinystride.AppModel
import app.tinystride.core.Medicine
import app.tinystride.core.MedicineUnit
import app.tinystride.core.PackReader
import app.tinystride.core.TimeOfDay
import app.tinystride.core.rounded
import app.tinystride.phone.Files
import app.tinystride.phone.PackScanner
import java.time.Instant
import kotlinx.coroutines.launch

private val doseChoices = listOf(0.25, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 7.5, 10.0, 15.0, 20.0)

/**
 * A medicine's form. For a new one the dose starts empty: the person picks it, and it's
 * never taken from the pack.
 */
class MedicineEditorPage(start: Medicine, isNew: Boolean = false, private val reading: PackReader.Reading? = null,
                         private val photo: Bitmap? = null, private val onSaved: () -> Unit = {}) : Page() {
    private var m by mutableStateOf(start)
    private var dose by mutableStateOf(if (isNew || reading != null) null else start.perDose)
    private var counts by mutableStateOf(start.stock != null)
    /** The unit list's choice; "" means Other, typed into the medicine's unit. */
    private var unit by mutableStateOf(if (start.unit in MedicineUnit.choices) start.unit else "")
    /** Names from the photo that are ticked, in the order ticked; they make up the name. */
    private var names by mutableStateOf(listOfNotNull(reading?.name))
    private var expiryNote by mutableStateOf<String?>(null)
    private var confirmDelete by mutableStateOf(false)

    private fun save() {
        val all = m.times.distinct().sorted()
        val saved = m.copy(name = m.name.trim(), expiry = m.expiry.trim(), unit = m.unit.trim().ifEmpty { "tablets" }, perDose = dose ?: return,
            times = all, stock = if (counts) m.stock ?: (reading?.packCount ?: 0).toDouble() else null)
        AppModel.change { medicines.save(saved) }
        Nav.close(this)
        onSaved()
    }

    @Composable override fun Show() {
        val exists = AppModel.medicines.medicine(m.id) != null
        PageScreen(if (exists) m.name.ifBlank { "Medicine" } else "New medicine", "Save", m.name.isNotBlank() && m.times.isNotEmpty() && dose != null, onSave = ::save) {
            if (reading != null) FromPhoto(reading)
            Section(footer = if (reading == null) null
                else "Only the name is needed. Leave the expiry empty if it's not right. The expiry is taken only from a date marked Exp or Expiry, never the made-on date.") {
                FieldRow(m.name, "Name, and strength if you like") { m = m.copy(name = it.take(80)) }
                FieldRow(m.expiry, "Expiry date, MM/YYYY (optional)", KeyboardType.Text) { m = m.copy(expiry = it.take(7)) }
                if (reading != null) {
                    PhotoRow("Photo of the expiry date") { _, found ->
                        if (found.expiry != null) { m = m.copy(expiry = found.expiry!!); expiryNote = null }
                        else expiryNote = "I couldn't find an expiry date in that photo. You can type it in."
                    }
                    expiryNote?.let { BlockCell { Text(it, color = palette.secondary, style = Type.foot) } }
                }
            }
            Section("Dose", "Set the dose your doctor or the label gives you. Tinystride doesn't suggest one.") {
                val choices = (doseChoices + listOfNotNull(dose)).distinct().sorted()
                ChoiceRow<Double?>("Each dose", choices.map { it to m.amount(it) }, dose, "Choose") { dose = it }
                ChoiceRow("Counted in", MedicineUnit.choices.map { it to MedicineUnit.label(it) } + ("" to "Other"), unit) {
                    unit = it
                    if (it.isNotEmpty()) m = m.copy(unit = it) else if (m.unit in MedicineUnit.choices) m = m.copy(unit = "")
                }
                if (unit.isEmpty()) FieldRow(m.unit, "Unit, such as scoops") { m = m.copy(unit = it.take(20)) }
            }
            Section("When", if (m.times.isEmpty()) "Add at least one time." else null) {
                m.times.forEachIndexed { i, time ->
                    TimeRow("Dose ${i + 1}", time, { m = m.copy(times = m.times.filterIndexed { n, _ -> n != i }) }) { new ->
                        m = m.copy(times = m.times.mapIndexed { n, t -> if (n == i) new else t })
                    }
                }
                if (m.times.size < 12) ActionRow("Add a time", Icons.Filled.Add) {
                    val next = (m.times.lastOrNull()?.hour ?: 4) + 4
                    m = m.copy(times = m.times + TimeOfDay(if (next > 23) 21 else next))
                }
                BlockCell { WeekdayPicker(m.weekdays) { m = m.copy(weekdays = it) } }
            }
            Section("Prescribed course", if (m.courseDays == null) null
                else "Day 1 is the day you add it, even if some of today's times have passed. Doses and reminders stop after the last day, and the medicine moves to Finished with its history kept. A missed dose doesn't add a day.") {
                ChoiceRow("Course", listOf(false to "Ongoing", true to "Set number of days"), m.courseDays != null) {
                    m = m.copy(courseDays = if (it) m.courseDays ?: 5 else null)
                }
                m.courseDays?.let { days ->
                    StepperRow("$days day${if (days == 1) "" else "s"}", days.toDouble(), 1.0..365.0, 1.0, "Days in the course") { m = m.copy(courseDays = it.toInt()) }
                    m.lastDay?.let { InfoRow("Last day", dateText(it, "EEEdMMM")) }
                }
            }
            val packed = reading?.packCount
            Section("Stock", when {
                counts -> "Each Taken takes one dose off the count, and Undo puts it back. Use the ⋮ beside a medicine in the list to add a new box."
                packed != null -> "The pack says ${m.amount(packed.toDouble())}. Turn this on to count them."
                else -> null
            }) {
                ToggleRow("Count what's left", counts) { counts = it }
                if (counts) {
                    val left = m.stock ?: (packed ?: 0).toDouble()
                    StepperRow("${m.amount(left.rounded())} left", left, 0.0..9999.0, 1.0, "How many are left") { m = m.copy(stock = it) }
                    StepperRow("Warn at ${m.warnDaysLeft} days left", m.warnDaysLeft, 1..30) { m = m.copy(warnDaysLeft = it) }
                }
            }
            Section("Reminders and privacy", "After the follow-up time an unmarked dose turns orange and you get one more reminder. With the name hidden, notifications, the lock screen and widgets say \"Medicine\".") {
                ToggleRow("Remind me at each dose", m.remind) { on -> m = m.copy(remind = on); if (on) Asking.notifications() }
                ChoiceRow("Follow-up if not marked", Medicine.followUpChoices.map { it to (if (it < 60) "After $it min" else "After ${it / 60} h" + if (it % 60 == 0) "" else " ${it % 60} min") },
                    m.followUpMinutes, "After ${m.followUpMinutes} min") { m = m.copy(followUpMinutes = it) }
                ToggleRow("Hide the name outside the app", m.hideName) { m = m.copy(hideName = it) }
            }
            if (exists) Section { ActionRow("Delete medicine and its history", color = palette.red) { confirmDelete = true } }
        }
        if (confirmDelete) Confirm("Delete ${m.name}?", "This removes the medicine and every dose you marked for it.", "Delete", {
            AppModel.change { medicines.delete(m.id) }
            Nav.close(this)
        }, { confirmDelete = false })
    }

    @Composable
    private fun FromPhoto(reading: PackReader.Reading) = Section("From the photo") {
        Cell {
            if (photo != null) Image(photo.asImageBitmap(), null, Modifier.size(72.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Crop)
            Text(if (reading.isEmpty) "I couldn't read the pack. Type the name below, or try another photo in better light."
                else "This is what I read from your photo. Check it, and fix anything that's wrong, before you save.", Modifier.weight(1f), palette.text, style = Type.sub)
        }
        val all = (listOfNotNull(reading.name) + reading.otherNames).distinct()
        if (all.size > 1) BlockCell {
            Text("Names on the pack. Tick one or more; they join in the order you tick them.", color = palette.secondary, style = Type.foot)
            Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) {
                for (name in all) {
                    val on = name in names
                    FilterChip(on, {
                        names = if (on) names - name else names + name
                        m = m.copy(name = names.joinToString(" "))
                    }, { Text(name, style = Type.sub) }, leadingIcon = if (on) ({ Icon(Icons.Filled.Check, null, Modifier.size(18.dp)) }) else null)
                }
            }
        }
    }
}

/** Take or pick a photo, read it on the phone and hand over what it says. */
@Composable
fun PhotoRow(text: String, camera: Boolean = true, onRead: (Bitmap, PackReader.Reading) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by androidx.compose.runtime.remember { mutableStateOf(false) }
    fun read(uri: Uri) {
        busy = true
        scope.launch {
            val photo = PackScanner.open(context, uri)
            val reading = photo?.let { PackScanner.read(it) }
            Files.clearPhotos(context)
            busy = false
            if (photo != null && reading != null) onRead(photo, reading)
            else Nav.message = Nav.Message("Couldn't open the photo", "Try taking it again, or pick another one.")
        }
    }
    // Remembered by the page's own state would be lost if Android closes the app behind the camera; the file is always the same one.
    val take = rememberLauncherForActivityResult(TakePicture()) { taken -> if (taken) read(Files.uri(context, Files.photo(context))) }
    val pick = rememberLauncherForActivityResult(PickVisualMedia()) { uri -> if (uri != null) read(uri) }
    ActionRow(text, if (camera) Icons.Outlined.PhotoCamera else Icons.Outlined.PhotoLibrary, enabled = !busy) {
        if (camera) {
            try {
                take.launch(Files.uri(context, Files.photo(context).apply { delete() }))
            } catch (e: android.content.ActivityNotFoundException) {
                pick.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
            }
        } else pick.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
    }
    if (busy) Cell {
        CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.5.dp)
        RowText("Reading the pack…")
    }
}

/** Add a medicine from a photo of the strip or box. The person sets the dose and times and saves. */
class PackPhotoPage : Page() {
    private fun edit(photo: Bitmap, r: PackReader.Reading) {
        // The unit read from the pack picks its entry in the list; the person checks it before saving.
        val draft = Medicine(name = r.name ?: "", times = emptyList(), startDay = AppModel.today, unit = r.unit?.let(MedicineUnit::choice) ?: "tablets",
            expiry = r.expiry ?: "", created = Instant.now())
        val page = this
        Nav.open(MedicineEditorPage(draft, isNew = true, reading = r, photo = photo) { Nav.close(page) })
    }

    @Composable override fun Show() = PageScreen("Add from a photo", close = true) {
        Section(footer = "Hold the strip or box flat, with the name in view and no glare. Shiny foil can be hard to read, so you'll check everything before it's saved. The photo is read on this phone and isn't kept.") {
            PhotoRow("Take a photo", onRead = ::edit)
            PhotoRow("Choose a photo", camera = false, onRead = ::edit)
        }
    }
}
