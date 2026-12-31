package app.tinystride.ui

import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.EditNote
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.tinystride.AppModel
import app.tinystride.core.CycleData
import app.tinystride.core.CycleDay
import app.tinystride.core.CycleSource
import app.tinystride.core.CycleStats
import app.tinystride.core.CycleSymptom
import app.tinystride.core.DayKey
import app.tinystride.core.Flow
import app.tinystride.core.Format
import app.tinystride.core.LHTest
import app.tinystride.core.OvulationBasis
import app.tinystride.core.Period
import app.tinystride.phone.Lock
import java.time.YearMonth
import kotlinx.coroutines.launch

/** Whether the Cycle tab has been unlocked since the app was last opened. */
object CycleLock {
    var open by mutableStateOf(false)
    val locked: Boolean get() = AppModel.cycle.requireFaceID && !open
}

/**
 * The period tracker: where the cycle stands, a month calendar, logging and history.
 * Everything here stays on this phone.
 */
@Composable
fun CycleScreen() {
    val activity = LocalActivity.current
    val scope = rememberCoroutineScope()
    fun unlock() { activity?.let { a -> scope.launch { if (Lock.unlock(a, "Unlock your cycle data")) CycleLock.open = true } } }

    if (CycleLock.locked) {
        LaunchedEffect(Unit) { unlock() }
        Column(Modifier.fillMaxSize().background(palette.background), Arrangement.spacedBy(16.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            Icon(Icons.Filled.Lock, null, Modifier.size(46.dp), palette.pinkText)
            Text("Cycle is locked", color = palette.text, style = Type.title2)
            Button(::unlock, colors = ButtonDefaults.buttonColors(containerColor = palette.pinkText, contentColor = if (palette.dark) Color.Black else Color.White)) { Text("Unlock", style = Type.headline) }
        }
        return
    }
    Box(Modifier.fillMaxSize()) {
        TabScreen("Cycle", "Your period, predictions and how you feel.", Icons.Filled.WaterDrop,
            start = { BarIcon(Icons.Filled.Tune, "Cycle settings") { Nav.open(CycleSettingsPage()) } }, end = { SettingsButton() }) { CycleContent() }
        UndoBar(Modifier.align(Alignment.BottomCenter))
    }
}

/** Shown for a few seconds after logging or removing a period, so a wrong tap is easy to take back. */
@Composable
private fun UndoBar(modifier: Modifier) {
    val offer = AppModel.cycleUndo
    var last by remember { mutableStateOf("") }
    if (offer != null) last = offer.message
    AnimatedVisibility(offer != null, modifier, enter = slideInVertically { it } + fadeIn(), exit = slideOutVertically { it } + fadeOut()) {
        Row(Modifier.padding(16.dp).fillMaxWidth().shadow(8.dp, CircleShape).background(if (palette.dark) Color(0xFF39393D) else Color.White, CircleShape)
            .padding(start = 20.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(last, Modifier.weight(1f), palette.text, style = Type.sub)
            TextButton({ AppModel.undoCycleChange() }) { Text("Undo", color = palette.pinkText, style = Type.headline) }
        }
    }
}

@Composable
private fun CycleContent() {
    val stats = AppModel.cycleStats
    var month by remember { mutableStateOf(YearMonth.parse(AppModel.today.take(7))) }
    var picking by remember { mutableStateOf(false) }

    Section { StatusCard(stats) }
    Section {
        if (stats.currentPeriod != null) ActionRow("My period ended", Icons.Outlined.WaterDrop, palette.pinkText) { AppModel.cycle { endPeriod(AppModel.today) } }
        else ActionRow("My period started today", Icons.Filled.WaterDrop, palette.pinkText) { AppModel.startPeriod(AppModel.today) }
        ActionRow("It started on another day", Icons.Outlined.CalendarMonth) { picking = true }
        ActionRow("Log today", Icons.Outlined.EditNote) { Nav.open(DayLogPage(AppModel.today)) }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Section { BlockCell { MonthCalendar(month, stats, AppModel.cycle, { month = it }) { Nav.open(DayLogPage(it)) } } }
        Legend()
    }
    if (stats.periods.isNotEmpty()) {
        Section("History", if (stats.learned) null else "Averages use your settings until you've logged two periods.") {
            Cell {
                Average("Average cycle", if (stats.learned) "${stats.averageCycle} days" else "–", Modifier.weight(1f))
                Average("Average period", "${stats.averagePeriod} days", Modifier.weight(1f))
            }
            for (p in stats.periods.takeLast(6).reversed()) InfoRow(shortDate(p.start), if (p.length == 1) "1 day" else "${p.length} days")
        }
    }
    Note((stats.basisText?.let { "$it\n\n" } ?: "") + "Predictions are estimates from your history, ovulation tests and temperatures. They aren't medical advice and can't be used as birth control. Your cycle data stays on this phone.")
    if (picking) DayDialog(AppModel.today, null, AppModel.today, { picking = false }) { AppModel.startPeriod(it) }
}

@Composable
private fun Average(title: String, value: String, modifier: Modifier) = Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
    Text(value, color = palette.text, style = Type.headline)
    Text(title, color = palette.secondary, style = Type.caption)
}

@Composable
private fun StatusCard(stats: CycleStats) = Cell {
    val day = stats.cycleDay
    Ring(if (day == null || stats.averageCycle <= 0) 0.0 else day.toDouble() / stats.averageCycle, palette.pink, 78, 8f) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(day?.toString() ?: "–", color = palette.text, style = Type.title2)
            Text("day", color = palette.secondary, style = Type.caption)
        }
    }
    Column(Modifier.weight(1f).padding(vertical = 4.dp), Arrangement.spacedBy(3.dp)) {
        Text(stats.headline, color = palette.text, style = Type.headline)
        stats.subline?.let { Text(it, color = palette.secondary, style = Type.sub) }
        val early = stats.nextEarliest
        val late = stats.nextLatest
        if (early != null && late != null && stats.currentPeriod == null) {
            Text("Next period ${shortDate(early)} to ${shortDate(late)}", color = palette.secondary, style = Type.sub)
        }
        stats.ovulationDay?.let { Text(ovulation(it, stats.ovulationBasis), color = palette.tealText, style = Type.sub) }
    }
}

private fun ovulation(day: String, basis: OvulationBasis): String {
    val date = shortDate(day)
    val past = day < AppModel.today
    return when (basis) {
        OvulationBasis.lhTest -> "${if (past) "Ovulated" else "Ovulation"} around $date, from your test"
        OvulationBasis.temperature -> "Ovulated around $date, from your temperature"
        OvulationBasis.estimate -> if (past) "Ovulation was likely around $date" else "Ovulation likely around $date"
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Legend() = FlowRow(Modifier.padding(horizontal = 14.dp), Arrangement.spacedBy(14.dp)) {
    val p = palette
    LegendItem("Period") { drawCircle(p.pink) }
    LegendItem("Expected") { drawCircle(p.pink, size.width / 2 - 1.5f, style = Stroke(3f, pathEffect = PathEffect.dashPathEffect(floatArrayOf(7f, 5f)))) }
    if (AppModel.cycle.showFertileWindow) {
        LegendItem("Fertile") { drawCircle(p.teal.copy(alpha = 0.3f)) }
        LegendItem("Ovulation") { drawCircle(p.teal) }
    }
}

@Composable
private fun LegendItem(text: String, draw: androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit) =
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Canvas(Modifier.size(11.dp), draw)
        Text(text, color = palette.secondary, style = Type.caption)
    }

@Composable
private fun MonthCalendar(month: YearMonth, stats: CycleStats, cycle: CycleData, onMonth: (YearMonth) -> Unit, onDay: (String) -> Unit) {
    val today = AppModel.today
    val predicted = stats.predictedPeriod.toSet()
    val fertile = if (cycle.showFertileWindow) stats.fertileWindow.toSet() else emptySet()
    val ovulations = if (cycle.showFertileWindow) stats.foundOvulations.keys + setOfNotNull(stats.ovulationDay) else emptySet()
    val entries = cycle.days.associateBy { it.day }

    Row(verticalAlignment = Alignment.CenterVertically) {
        IconButton({ onMonth(month.minusMonths(1)) }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "Previous month", tint = palette.accent) }
        Text(dateText("$month-01", "MMMMyyyy"), Modifier.weight(1f), palette.text, style = Type.headline, textAlign = TextAlign.Center)
        IconButton({ onMonth(month.plusMonths(1)) }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, "Next month", tint = palette.accent) }
    }
    val order = weekOrder()
    Row { for (d in order) Text(weekdayLetter(d), Modifier.weight(1f).clearAndSetSemantics { }, palette.secondary, style = Type.caption, textAlign = TextAlign.Center) }
    val lead = order.indexOf(DayKey.weekday(month.atDay(1)))
    val cells = List(lead) { null } + (1..month.lengthOfMonth()).map { DayKey.key(month.atDay(it)) }
    for (week in cells.chunked(7)) Row {
        for (i in 0 until 7) {
            val day = week.getOrNull(i)
            if (day == null) Spacer(Modifier.weight(1f).height(40.dp))
            else DayCell(day, entries[day], day in predicted, day in fertile, day in ovulations, day == today, day > today, Modifier.weight(1f), onDay)
        }
    }
}

@Composable
private fun DayCell(day: String, entry: CycleDay?, predicted: Boolean, fertile: Boolean, ovulation: Boolean, isToday: Boolean, future: Boolean,
                    modifier: Modifier, onDay: (String) -> Unit) {
    val p = palette
    val flow = entry?.flow
    val words = listOfNotNull(dateText(day, "dMMMM"), when {
        flow != null -> "${flow.label} flow"
        predicted -> "period expected"
        ovulation -> "ovulation, estimate"
        fertile -> "fertile window estimate"
        else -> null
    }).joinToString(", ")
    Box(modifier.height(42.dp).clip(CircleShape).clickable(!future, role = Role.Button) { onDay(day) }.semantics { contentDescription = words }, Alignment.Center) {
        Canvas(Modifier.size(38.dp)) {
            when {
                flow != null -> drawCircle(p.pink.copy(alpha = if (flow == Flow.spotting) 0.35f else if (flow == Flow.light) 0.6f else 1f))
                predicted -> drawCircle(p.pink, size.width / 2 - 1.dp.toPx(), style = Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 2.dp.toPx()))))
                ovulation -> drawCircle(p.teal)
                fertile -> drawCircle(p.teal.copy(alpha = 0.3f))
            }
            if (isToday) drawCircle(p.text, size.width / 2 - 1.dp.toPx(), style = Stroke(2.dp.toPx()))
            if (entry != null && flow == null && !entry.isEmpty) drawCircle(p.pink, 2.dp.toPx(), Offset(size.width / 2, size.height - 5.dp.toPx()))
        }
        val color = when {
            flow != null -> if (flow == Flow.spotting) p.text else Color.White
            ovulation && !predicted -> Color.White
            future -> p.secondary
            else -> p.text
        }
        Text(day.takeLast(2).toInt().toString(), Modifier.clearAndSetSemantics { }, color, style = Type.body)
    }
}

// MARK: Logging a day

private fun range(p: Period) = if (p.start == p.end) shortDate(p.start) else "${shortDate(p.start)} to ${shortDate(p.end)}"

class DayLogPage(private val day: String) : Page() {
    private val old = AppModel.cycle.entry(day)
    private var flow by mutableStateOf(old?.flow)
    private var symptoms by mutableStateOf(old?.symptoms ?: emptySet())
    private var note by mutableStateOf(old?.note ?: "")
    private var test by mutableStateOf(old?.lhTest)
    private var temperature by mutableStateOf(old?.temperature?.let { Format.decimals(it, 2) } ?: "")
    private var confirm by mutableStateOf(false)

    private fun save() {
        val degrees = temperature.replace(',', '.').toDoubleOrNull()?.takeIf { it in 34.0..43.0 }
        val source = if (flow == old?.flow) old?.source ?: CycleSource.app else CycleSource.app
        AppModel.cycle { set(CycleDay(day, flow, symptoms, note.trim().ifEmpty { null }, source, test, degrees)) }
        Nav.close(this)
    }

    @Composable override fun Show() {
        PageScreen(if (day == AppModel.today) "Today" else dateText(day, "EEEdMMM"), "Save", onSave = ::save) {
            Section("Flow") {
                BlockCell { Segments(listOf<Pair<Flow?, String>>(null to "None") + Flow.entries.map { it to it.label }, flow, palette.pinkText) { flow = it } }
            }
            Section("How you feel") {
                BlockCell {
                    for (pair in CycleSymptom.entries.chunked(if (hugeText) 1 else 2)) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (s in pair) {
                            val on = s in symptoms
                            Box(Modifier.weight(1f).clip(CircleShape).background(if (on) palette.pink.copy(alpha = 0.2f) else palette.faint)
                                .toggleable(on, role = Role.Checkbox) { symptoms = if (on) symptoms - s else symptoms + s }.heightIn(min = 40.dp).padding(horizontal = 8.dp), Alignment.Center) {
                                Text(s.label, color = if (on) palette.pinkText else palette.text, style = Type.sub, fontWeight = if (on) FontWeight.SemiBold else null)
                            }
                        }
                    }
                }
            }
            Section("Ovulation signs", "Optional. A positive test or a temperature that rises and stays up helps the app find your ovulation day.") {
                ChoiceRow("Ovulation test", listOf<Pair<LHTest?, String>>(null to "Not taken") + LHTest.entries.map { it to it.label }, test) { test = it }
                FieldRow(temperature, "Temperature on waking, °C", KeyboardType.Decimal) { temperature = it.take(6) }
            }
            Section("Note") { FieldRow(note, "Anything to remember", lines = 5) { note = it.take(500) } }
            val period = AppModel.cycle.period(day)
            if (period != null) {
                Section(footer = "For a period logged by mistake. Clears flow from ${range(period)}. Symptoms, notes, tests and temperatures stay.") {
                    ActionRow("Remove this period", color = palette.red) { confirm = true }
                }
                if (confirm) Confirm("Remove the period from ${range(period)}?", "You can undo this for a few seconds after.", "Remove period",
                    { AppModel.removePeriod(day); Nav.close(this@DayLogPage) }, { confirm = false })
            }
        }
    }
}

// MARK: Settings

class CycleSettingsPage : Page() {
    private var confirm by mutableStateOf(false)

    @Composable override fun Show() {
        val c = AppModel.cycle
        val activity = LocalActivity.current
        val scope = rememberCoroutineScope()
        PageScreen("Cycle settings") {
            Section("Usual lengths", "Used for predictions until you've logged two periods. After that, the app uses your own average.") {
                StepperRow("Cycle length: ${c.typicalCycleLength} days", c.typicalCycleLength, 20..45) { AppModel.cycle { typicalCycleLength = it } }
                StepperRow("Period length: ${c.typicalPeriodLength} days", c.typicalPeriodLength, 2..10) { AppModel.cycle { typicalPeriodLength = it } }
            }
            Section(footer = "An estimate from your cycles, ovulation tests and temperatures. It can't tell you when it's safe to have sex without contraception.") {
                ToggleRow("Show fertile window", c.showFertileWindow) { AppModel.cycle { showFertileWindow = it } }
            }
            Section(footer = "The notification just says \"Cycle\" on the lock screen.") {
                ToggleRow("Remind me before my period", c.remindBeforePeriod) { on -> AppModel.cycle { remindBeforePeriod = on }; if (on) Asking.notifications() }
                if (c.remindBeforePeriod) StepperRow("${c.remindDaysBefore} day${if (c.remindDaysBefore == 1) "" else "s"} before", c.remindDaysBefore, 1..7) { AppModel.cycle { remindDaysBefore = it } }
            }
            Section("Privacy", "Asks for your fingerprint, face or phone PIN before showing the Cycle tab. Your cycle data stays on this phone: it isn't shared with Health Connect, and widgets never show it.") {
                ToggleRow("Lock the Cycle tab", c.requireFaceID) { on ->
                    // Turning the lock off asks first, or anyone holding the phone could.
                    if (on) AppModel.cycle { requireFaceID = true }
                    else activity?.let { a -> scope.launch { if (Lock.unlock(a, "Turn off the Cycle lock")) AppModel.cycle { requireFaceID = false } } }
                }
            }
            Section(footer = "Removes every period day, symptom and note from this app.") { ActionRow("Delete all cycle data", color = palette.red) { confirm = true } }
        }
        if (confirm) Confirm("Delete all cycle data?", "This can't be undone, unless you have a backup file.", "Delete all cycle data", { AppModel.cycle { clear() } }, { confirm = false })
    }
}
