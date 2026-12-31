package app.tinystride.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Medication
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.tinystride.AppModel
import app.tinystride.core.DashboardProgress
import app.tinystride.core.Dose
import app.tinystride.core.DoseMark
import app.tinystride.core.DoseState
import app.tinystride.core.Habit
import app.tinystride.core.HabitKind
import app.tinystride.core.canAddCustomHabit
import app.tinystride.phone.Reminders
import app.tinystride.phone.Steps
import java.time.Duration
import java.time.Instant
import kotlin.math.floor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TodayScreen() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var refreshing by remember { mutableStateOf(false) }
    var limit by remember { mutableStateOf(false) }
    LaunchedEffect(AppModel.today) { AppModel.startDailyLines() }

    Column(Modifier.fillMaxSize().background(palette.background)) {
        Box(Modifier.fillMaxWidth().background(Brand.indigo).windowInsetsPadding(WindowInsets.statusBars)) {
            Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(start = 18.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(dateText(AppModel.today, "EEEEdMMMM"), Modifier.weight(1f), Color.White, style = Type.sub.copy(fontWeight = FontWeight.Medium))
                AddMenu { limit = true }
                SettingsButton()
            }
        }
        PullToRefreshBox(refreshing, {
            scope.launch {
                refreshing = true
                AppModel.noticeDay()
                withContext(Dispatchers.Default) {
                    Steps.refresh(context)
                    Reminders.schedule(context)
                }
                refreshing = false
            }
        }, Modifier.fillMaxSize()) {
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                DayHeader(DashboardProgress.of(AppModel.data, AppModel.index, AppModel.today), AppModel.dailyLine, AppModel.progressNote)
                Column(Modifier.offset(y = (-8).dp).padding(horizontal = 16.dp).padding(bottom = 16.dp), Arrangement.spacedBy(12.dp)) {
                    AppModel.saveError?.let {
                        Row(Modifier.padding(top = 16.dp), Arrangement.spacedBy(8.dp)) {
                            Icon(Icons.Outlined.WarningAmber, null, tint = palette.red)
                            Text(it, color = palette.red, style = Type.sub)
                        }
                    }
                    TodayDoses()
                    HabitGrid()
                }
            }
        }
    }
    if (limit) Confirm("Three custom habits in the free version",
        "Pro removes the limit. You can also archive a habit from its History page to make room.", "See Pro", { Nav.open(PaywallPage()) }, { limit = false }, danger = false)
}

@Composable
fun SettingsButton() = BarIcon(Icons.Outlined.Settings, "Settings") { Nav.open(SettingsPage()) }

@Composable
private fun AddMenu(onLimit: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        BarIcon(Icons.Filled.Add, "Add a habit or a medicine") { open = true }
        DropdownMenu(open, { open = false }) {
            DropdownMenuItem({ Text("Habit", style = Type.body) }, {
                open = false
                if (AppModel.data.canAddCustomHabit) Nav.open(AddHabitPage()) else onLimit()
            }, leadingIcon = { Icon(Icons.Outlined.CheckCircle, null) })
            DropdownMenuItem({ Text("Medicine", style = Type.body) }, { open = false; Nav.open(AddMedicinePage()) },
                leadingIcon = { Icon(Icons.Outlined.Medication, null) })
        }
    }
}

@Composable
private fun DayHeader(progress: DashboardProgress, line: String?, note: String?) {
    Column(Modifier.fillMaxWidth().background(Brand.gradient).padding(start = 18.dp, end = 18.dp, top = 2.dp, bottom = 26.dp), Arrangement.spacedBy(12.dp)) {
        val text = @Composable { modifier: Modifier ->
            Column(modifier, Arrangement.spacedBy(5.dp)) {
                Text("Today", Modifier.semantics { heading() }, Color.White, style = Type.largeTitle)
                if (line != null) {
                    Text("DAILY LINE", color = Color.White.copy(alpha = 0.85f), style = Type.caption.copy(fontSize = 11.5.sp, letterSpacing = 1.1.sp, fontWeight = FontWeight.Bold))
                    Text(line, color = Color.White, style = Type.headline)
                }
                val small = when {
                    progress.planned == 0 -> if (progress.resting > 0) "Rest day" else "Nothing planned yet"
                    progress.resting > 0 -> "${progress.resting} resting today"
                    else -> null
                }
                if (small != null) Text(small, color = Color.White, style = Type.sub)
            }
        }
        if (hugeText) {
            text(Modifier.fillMaxWidth())
            if (progress.planned > 0) {
                Text("${progress.done} of ${progress.planned} done", color = Color.White, style = Type.headline)
                Bar(progress.fraction, Color.White)
            }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                text(Modifier.weight(1f))
                if (progress.planned > 0) {
                    Box(Modifier.clearAndSetSemantics { contentDescription = "${progress.done} of ${progress.planned} habits done" }) {
                        Ring(progress.fraction, Color.White, 96, 10f, Color.White.copy(alpha = 0.27f)) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Text("${progress.done}/${progress.planned}", color = Color.White, style = Type.title2.copy(fontFeatureSettings = "tnum"), maxLines = 1)
                                Text("done", color = Color.White, style = Type.caption.copy(fontWeight = FontWeight.Medium))
                            }
                        }
                    }
                }
            }
        }
        if (note != null) {
            Row(Modifier.fillMaxWidth().background(Color.White.copy(alpha = 0.14f), RoundedCornerShape(15.dp)).padding(12.dp),
                Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                Icon(Icons.Filled.LocalFireDepartment, null, Modifier.size(21.dp), Color(0xFFFFD60A))
                Text(note, color = Color.White, style = Type.sub.copy(fontWeight = FontWeight.SemiBold))
            }
        }
    }
}

/** Steps and water sit side by side on the default layout. An order of the person's own is left alone. */
private fun dashboardOrder(): List<Habit> {
    val items = AppModel.habits.toMutableList()
    val water = items.indexOfFirst { it.kind == HabitKind.water && it.order == 3 }
    if (water > 1 && items[0].kind == HabitKind.steps && items[0].order == 0) items.add(1, items.removeAt(water))
    return items
}

@Composable
private fun HabitGrid() {
    val items = dashboardOrder()
    if (items.isEmpty()) {
        Empty("No habits on", "Turn habits on in Settings, or add your own.")
        return
    }
    BoxWithConstraints {
        val columns = if (maxWidth < 323.dp || LocalDensity.current.fontScale > 1.25f) 1 else 2
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            for (row in items.chunked(columns)) {
                Row(Modifier.height(IntrinsicSize.Max), Arrangement.spacedBy(10.dp)) {
                    for (habit in row) HabitCard(habit, Modifier.weight(1f).fillMaxHeight())
                    if (row.size < columns) Spacer(Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
fun Empty(title: String, text: String) {
    Column(Modifier.fillMaxWidth().background(palette.card, RoundedCornerShape(18.dp)).padding(28.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        Text(title, color = palette.text, style = Type.title2)
        Text(text, color = palette.secondary, style = Type.sub)
    }
}

// MARK: Doses

/** The clock, once a minute and exactly on the minute, for "due" and "not marked yet". */
@Composable
fun minuteClock(): Instant {
    val now by produceState(Instant.now()) {
        while (true) {
            delay(60_000 - System.currentTimeMillis() % 60_000 + 50)
            value = Instant.now()
        }
    }
    return demoNow ?: now
}

/** For pictures: the time shown instead of the real one. */
var demoNow by mutableStateOf<Instant?>(null)

/** A dose due within this many minutes shows on Today too, so it can be ticked there. */
private const val dueSoonMinutes = 30L

/** Doses past their time and not marked, or due soon. Everything else is on the Medicines tab. */
@Composable
private fun TodayDoses() {
    if (AppModel.medicines.current(AppModel.today).isEmpty()) return
    val now = minuteClock()
    val doses = AppModel.medicines.doses(AppModel.today, now)
    if (doses.isEmpty()) return
    for (dose in doses) {
        val soon = dose.state is DoseState.Upcoming && Duration.between(now, dose.due) <= Duration.ofMinutes(dueSoonMinutes)
        if (dose.state is DoseState.Overdue || soon) DoseCard(dose)
    }
    Row(Modifier.fillMaxWidth().shadow(2.dp, RoundedCornerShape(18.dp)).background(palette.card).clickable(role = Role.Button) { Nav.tab = Tab.medicines }
        .padding(13.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Icon(Icons.Outlined.Medication, null, Modifier.size(20.dp), palette.accent)
        Text("${doses.count { it.isMarked }} of ${doses.size} dose${if (doses.size == 1) "" else "s"} marked today", Modifier.weight(1f), palette.text,
            style = Type.sub.copy(fontWeight = FontWeight.Medium))
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, Modifier.size(20.dp), palette.secondary)
    }
}

@Composable
fun DoseCard(dose: Dose) {
    val time = timeText(dose.due)
    val m = dose.medicine
    val overdue = dose.state is DoseState.Overdue
    val low = AppModel.medicines.isRunningLow(m, AppModel.today)
    val shape = RoundedCornerShape(22.dp)
    Column(Modifier.fillMaxWidth().shadow(2.dp, shape).background(palette.card, shape)
        .border(1.dp, if (overdue) palette.orange else palette.accent.copy(alpha = 0.14f), shape).padding(13.dp), Arrangement.spacedBy(6.dp)) {
        val about = @Composable { modifier: Modifier ->
            Row(modifier, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                if (!hugeText) {
                    Box(Modifier.size(40.dp).background(palette.accent.copy(alpha = 0.12f), RoundedCornerShape(13.dp)), Alignment.Center) {
                        Icon(Icons.Outlined.Medication, null, tint = palette.accent)
                    }
                }
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Text(m.name, color = palette.text, style = Type.headline)
                    val parts = listOfNotNull(time, m.courseText(dose.day), m.stock?.takeIf { low }?.let { "${m.amount(floor(it))} left" })
                    Text(parts.joinToString(" · "), color = palette.secondary, style = Type.foot)
                    when (val s = dose.state) {
                        is DoseState.Taken -> Text("Taken at ${timeText(s.at)}", color = palette.green, style = Type.foot.copy(fontWeight = FontWeight.Bold))
                        DoseState.Skipped -> Text("Skipped", color = palette.text, style = Type.foot.copy(fontWeight = FontWeight.Bold))
                        DoseState.Overdue -> Text("Not marked yet", color = palette.orange, style = Type.foot.copy(fontWeight = FontWeight.Bold))
                        DoseState.NotMarked -> Text("Not marked", color = palette.text, style = Type.foot)
                        DoseState.Upcoming -> Unit
                    }
                }
            }
        }
        if (LocalDensity.current.fontScale > 1.3f) {
            about(Modifier.fillMaxWidth())
            DoseButtons(dose, time)
        } else {
            Row(verticalAlignment = Alignment.CenterVertically) {
                about(Modifier.weight(1f))
                DoseButtons(dose, time)
            }
        }
        AppModel.medicines.stockText(m)?.takeIf { low }?.let {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.WarningAmber, null, Modifier.size(17.dp), palette.orange)
                Text("Running low: $it", color = palette.orange, style = Type.foot.copy(fontWeight = FontWeight.Medium))
            }
        }
    }
}

@Composable
private fun DoseButtons(dose: Dose, time: String) {
    val name = dose.medicine.name
    var more by remember { mutableStateOf(false) }
    when (dose.state) {
        is DoseState.Taken, DoseState.Skipped ->
            TextButton({ AppModel.undo(dose) }, Modifier.semantics { contentDescription = "Undo $name at $time" }) { Text("Undo", style = Type.body) }
        DoseState.Upcoming, DoseState.Overdue -> Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.clip(CircleShape).background(Brand.taken).clickable(role = Role.Button) { AppModel.mark(dose, DoseMark.taken) }
                .heightIn(min = 46.dp).padding(horizontal = 18.dp).semantics { contentDescription = "Mark $name at $time as taken" }, Alignment.Center) {
                Text("Taken", Modifier.clearAndSetSemantics { }, Color.White, style = Type.headline)
            }
            Box {
                IconButton({ more = true }) { Icon(Icons.Filled.MoreHoriz, "More for $name at $time", tint = palette.accent) }
                DropdownMenu(more, { more = false }) {
                    DropdownMenuItem({ Text("Skip this dose", style = Type.body) }, { more = false; AppModel.mark(dose, DoseMark.skipped) })
                }
            }
        }
        DoseState.NotMarked -> Unit
    }
}
