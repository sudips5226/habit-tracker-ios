package app.tinystride.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Medication
import androidx.compose.material.icons.outlined.PictureAsPdf
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.SwapHoriz
import androidx.compose.material.icons.outlined.TrackChanges
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.tinystride.AppModel
import app.tinystride.core.Activity
import app.tinystride.core.DayKey
import app.tinystride.core.DoctorReport
import app.tinystride.core.Habit
import app.tinystride.core.Insight
import app.tinystride.core.Insights
import app.tinystride.core.MonthReport
import app.tinystride.core.WeekReview
import app.tinystride.core.activity
import app.tinystride.phone.DoctorPdf
import app.tinystride.phone.Files
import app.tinystride.phone.Lock
import java.io.File
import java.io.IOException
import java.time.YearMonth
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun InsightsScreen() = TabScreen("Insights", "What stands out, your last seven days and your month.", Icons.Filled.BarChart, end = { SettingsButton() }) {
    val insights = remember(AppModel.data, AppModel.today) { Insights.all(AppModel.data, AppModel.index, AppModel.today) }
    if (insights.isNotEmpty()) {
        Section("What stands out", "Worked out on your phone from what you logged. It describes what happened and doesn't give health or dose advice.") {
            for (i in insights) InsightRow(i)
        }
    }
    val days = DayKey.range(AppModel.today, 7)
    if (AppModel.habits.isEmpty()) Empty("No habits yet", "Add a habit on Today to see its progress.")
    else Section("Last 7 days", "Checks show completed days. A dash means rest, and a blank means the habit hadn't started.") {
        for (h in AppModel.habits) ActivityRow(h, days)
    }
    Section("Reports") {
        LinkRow("Your month and doctor summary", Icons.Outlined.CalendarMonth, if (AppModel.isPro) null else "Pro") { Nav.open(MonthPage()) }
        LinkRow("Weekly review", Icons.Filled.BarChart, if (AppModel.isPro) null else "Pro") { Nav.open(LookBackPage()) }
    }
}

@Composable
private fun InsightRow(i: Insight) = BlockCell {
    var changed by remember(i.habitID, i.suggestedGoal) { mutableStateOf(false) }
    val color = if (i.ready) palette.accent else palette.secondary
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(when (i.kind) {
            Insight.Kind.weakSpot -> Icons.Outlined.Search
            Insight.Kind.week -> Icons.Outlined.SwapHoriz
            Insight.Kind.goal -> Icons.Outlined.TrackChanges
            Insight.Kind.medicines -> Icons.Outlined.Medication
        }, null, Modifier.size(21.dp), color)
        Text(i.title, color = color, style = Type.headline)
    }
    for (line in i.lines) Text(line, color = if (i.ready) palette.text else palette.secondary, style = Type.sub)
    val id = i.habitID
    val goal = i.suggestedGoal
    if (id != null && goal != null && !changed) {
        // Only ever changed on this tap.
        OutlinedButton({ AppModel.setGoal(id, goal); changed = true }) { Text("Change the goal to ${i.suggestedGoalText}", style = Type.sub) }
    }
}

@Composable
private fun ActivityRow(habit: Habit, days: List<String>) = Cell({ Nav.open(HabitDetailPage(habit.id)) }) {
    val tone = palette.tone(habit)
    val states = days.map { AppModel.index.activity(habit, it, AppModel.today, AppModel.data.settings.weekStartsOn) }
    val done = states.count { it == Activity.done }
    fun words(i: Int) = dateText(days[i], "EEEEdMMMM") + when (states[i]) {
        Activity.done -> ", done"
        Activity.rest -> ", rest day"
        Activity.open -> ", incomplete"
        Activity.beforeStart -> ", before start"
    }
    Column(Modifier.weight(1f).padding(vertical = 4.dp), Arrangement.spacedBy(8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(HabitIcons.of(habit), null, Modifier.size(21.dp), tone)
            Text(habit.name, color = tone, style = Type.headline)
        }
        Text(if (done == 1) "1 day completed" else "$done days completed", color = palette.text, style = Type.sub)
        if (hugeText) {
            for (i in days.indices) Text(words(i), color = palette.text, style = Type.foot)
        } else Row {
            for (i in days.indices) Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = words(i) }, Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
                Text(weekdayLetter(DayKey.weekday(days[i])), color = palette.secondary, style = Type.caption)
                Box(Modifier.size(21.dp), Alignment.Center) {
                    when (states[i]) {
                        Activity.done -> Icon(Icons.Filled.CheckCircle, null, tint = tone)
                        Activity.rest -> Icon(Icons.Filled.Remove, null, tint = palette.secondary)
                        Activity.open -> Icon(Icons.Outlined.Circle, null, tint = palette.secondary)
                        Activity.beforeStart -> Unit
                    }
                }
            }
        }
    }
    Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = palette.secondary.copy(alpha = 0.6f))
}

// MARK: Sunday look-back

class LookBackPage : Page() {
    @Composable override fun Show() {
        if (!AppModel.isPro) return Paywall("Your week")
        val review = remember(AppModel.data, AppModel.today) { WeekReview.of(AppModel.data, AppModel.today) }
        PageScreen("Your week") {
            Section(footer = "The 7 days up to today.") {
                BlockCell {
                    Text(review.headline, color = palette.text, style = Type.headline)
                    Text(if (review.perfectDays == 1) "1 day with every habit done." else "${review.perfectDays} days with every habit done.", color = palette.secondary, style = Type.sub)
                }
            }
            for (row in review.rows) Section(row.name) {
                BlockCell {
                    WeekChart(row)
                    Text(row.summary, color = palette.text, style = Type.body)
                    Text(row.change, color = palette.secondary, style = Type.foot)
                }
            }
        }
    }

    @Composable
    private fun WeekChart(row: WeekReview.Row) {
        val tint = palette.tint(row.color)
        val line = palette.line
        val rest = palette.secondary.copy(alpha = 0.25f)
        Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "${row.name}: ${row.summary}" }) {
            Column(Modifier.weight(1f)) {
                Canvas(Modifier.fillMaxWidth().height(96.dp).padding(top = 6.dp)) {
                    for (i in 0..2) {
                        val y = size.height * i / 2
                        drawLine(line, Offset(0f, y), Offset(size.width, y), 1.dp.toPx())
                    }
                    val slot = size.width / 7
                    row.days.forEachIndexed { i, d ->
                        val h = (size.height * d.fraction).toFloat().coerceAtLeast(if (d.rest) 3.dp.toPx() else 0f)
                        drawRoundRect(if (d.done) tint else if (d.rest) rest else tint.copy(alpha = 0.35f), Offset(slot * (i + 0.18f), size.height - h), Size(slot * 0.64f, h), CornerRadius(4.dp.toPx()))
                    }
                }
                Row(Modifier.padding(top = 4.dp)) {
                    for (d in row.days) Text(dateText(d.day, "EEE"), Modifier.weight(1f), palette.secondary, style = Type.caption, textAlign = TextAlign.Center)
                }
            }
            Column(Modifier.height(104.dp).padding(start = 6.dp), Arrangement.SpaceBetween) {
                for (t in listOf("100%", "50%", "0%")) Text(t, color = palette.secondary, style = Type.caption)
            }
        }
    }
}

// MARK: Your month

class MonthPage : Page() {
    private var month by mutableStateOf(AppModel.today.take(7))

    @Composable override fun Show() {
        if (!AppModel.isPro) return Paywall("Your month")
        val report = remember(AppModel.data, AppModel.today, month) { MonthReport.of(AppModel.data, month, AppModel.today) }
        fun move(by: Long) { month = YearMonth.parse(month).plusMonths(by).toString() }
        PageScreen("Your month") {
            Section {
                BlockCell {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IconButton({ move(-1) }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "Previous month", tint = palette.accent) }
                        Text(report.title, Modifier.weight(1f), palette.text, style = Type.headline, textAlign = TextAlign.Center)
                        val last = month >= AppModel.today.take(7)
                        IconButton({ move(1) }, enabled = !last) {
                            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, "Next month", tint = palette.accent.copy(alpha = if (last) 0.3f else 1f))
                        }
                    }
                    Text(report.headline, color = palette.text, style = Type.sub)
                }
            }
            if (report.rows.isNotEmpty()) Section("Habits") { for (row in report.rows) MonthRow(row) }
            if (report.medicines.isNotEmpty()) Section("Medicines", "\"Not marked\" means nothing was recorded for that dose.") {
                for (m in report.medicines) Cell {
                    Column(Modifier.weight(1f)) {
                        Text(m.name, color = palette.text, style = Type.body)
                        Text(m.text, color = palette.secondary, style = Type.sub)
                    }
                }
            }
            Section { ActionRow("Make a summary for your doctor", Icons.Outlined.Description) { Nav.open(DoctorPage()) } }
        }
    }

    @Composable
    private fun MonthRow(row: MonthReport.Row) = BlockCell {
        val tint = palette.tint(row.color)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(HabitIcons.of(row.icon), null, Modifier.size(21.dp), palette.tone(row.color))
            Text(row.name, Modifier.weight(1f), palette.text, style = Type.headline)
            Text(row.doneText, color = palette.secondary, style = Type.sub)
        }
        Column(Modifier.clearAndSetSemantics { contentDescription = row.doneText }, Arrangement.spacedBy(3.dp)) {
            for (cells in row.cells.chunked(16)) Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                for (i in 0 until 16) {
                    val shape = RoundedCornerShape(3.dp)
                    val m = Modifier.weight(1f).aspectRatio(1f)
                    when (cells.getOrNull(i)) {
                        MonthReport.Cell.done -> Box(m.background(tint, shape))
                        MonthReport.Cell.rest -> Box(m.background(palette.secondary.copy(alpha = 0.2f), shape))
                        MonthReport.Cell.open -> Box(m.border(1.dp, palette.secondary.copy(alpha = 0.45f), shape))
                        else -> Box(m)
                    }
                }
            }
        }
        val more = listOfNotNull(if (row.bestRun >= 2) "Best run ${row.bestRun} days" else null, row.average)
        if (more.isNotEmpty()) Text(more.joinToString("   "), color = palette.secondary, style = Type.foot)
    }
}

// MARK: Doctor summary

class DoctorPage : Page() {
    private var options by mutableStateOf(DoctorReport.Options(DayKey.adding(-29, AppModel.today), AppModel.today))
    private var file by mutableStateOf<File?>(null)
    private var problem by mutableStateOf<String?>(null)

    private fun set(new: DoctorReport.Options) { options = new; file = null }

    @Composable override fun Show() {
        if (!AppModel.isPro) return Paywall("Doctor summary")
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        val o = options
        PageScreen("Doctor summary") {
            Section {
                DateRow("From", o.from, to = o.through) { set(o.copy(from = it)) }
                DateRow("To", o.through, o.from, AppModel.today) { set(o.copy(through = it)) }
                FieldRow(o.name, "Your name on the page (optional)") { set(o.copy(name = it.take(60))) }
            }
            Section("What goes in", "It lists what you logged. Days with nothing logged say so, and doses with no mark say \"not marked\". It draws no conclusions. The PDF is made on this phone and only leaves it when you share it.") {
                ToggleRow("Medicines", o.medicines) { set(o.copy(medicines = it)) }
                ToggleRow("Water", o.water) { set(o.copy(water = it)) }
                ToggleRow("Other habits", o.habits) { set(o.copy(habits = it)) }
                if (AppModel.cycle.enabled) ToggleRow("Cycle", o.cycle) { set(o.copy(cycle = it)) }
            }
            Section {
                val made = file
                if (made == null) ActionRow("Make PDF", Icons.Outlined.PictureAsPdf, enabled = o.hasAny) {
                    scope.launch {
                        problem = null
                        if (o.cycle && CycleLock.locked && !Lock.unlock(context, "Include your cycle data")) {
                            problem = "Cycle data stays out without your fingerprint, face or phone PIN."
                            return@launch
                        }
                        try {
                            file = withContext(Dispatchers.Default) { DoctorPdf.write(context, DoctorReport.of(AppModel.data, o, AppModel.today)) }
                        } catch (e: IOException) {
                            problem = "Couldn't make the PDF. The phone may be out of space."
                        }
                    }
                } else {
                    Cell { Icon(Icons.Filled.Check, null, tint = palette.green); RowText("The PDF is ready") }
                    ActionRow("Share or save the PDF", Icons.Outlined.Share) { Files.share(context, made, "application/pdf") }
                }
            }
            problem?.let { Note(it, palette.orange) }
        }
    }
}
