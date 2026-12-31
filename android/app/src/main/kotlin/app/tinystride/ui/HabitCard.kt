package app.tinystride.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.outlined.Sensors
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.tinystride.AppModel
import app.tinystride.AppModel.Tap
import app.tinystride.core.DashboardProgress
import app.tinystride.core.DayKey
import app.tinystride.core.Format
import app.tinystride.core.Habit
import app.tinystride.core.HabitDayStatus
import app.tinystride.core.HabitKind
import app.tinystride.core.HabitSource
import app.tinystride.core.InputType
import app.tinystride.core.RunningTimer
import app.tinystride.core.WaterUnit
import app.tinystride.core.timer
import app.tinystride.core.waterAmount
import app.tinystride.core.waterUnitName
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The name opens history; only the round button logs. Tapping a number never changes it. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun HabitCard(habit: Habit, modifier: Modifier = Modifier) {
    val s = AppModel.status(habit)
    val tap = AppModel.tap(habit)
    val tone = palette.tone(habit)
    val timer = AppModel.data.timer(habit.id)
    val shape = RoundedCornerShape(23.dp)
    var menu by remember { mutableStateOf(false) }
    var dialog by remember { mutableStateOf<String?>(null) }
    fun detail() = Nav.open(HabitDetailPage(habit.id))

    Box(modifier.shadow(2.dp, shape).background(palette.card).background(palette.tint(habit).copy(alpha = if (palette.dark) 0.17f else 0.115f))
        .combinedClickable(role = Role.Button, onClickLabel = "Open history and goal", onLongClickLabel = "More for ${habit.name}",
            onLongClick = { menu = true }, onClick = ::detail)) {
        Column(Modifier.fillMaxWidth().heightIn(min = 132.dp).padding(start = 13.dp, end = 11.dp, top = 11.dp, bottom = 12.dp), Arrangement.spacedBy(4.dp)) {
            Row(Modifier.heightIn(min = 26.dp).clearAndSetSemantics { contentDescription = "${habit.name}, ${AppModel.detail(habit)}" },
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                Icon(HabitIcons.of(habit), null, Modifier.size(21.dp), tone)
                Text(habit.name, Modifier.weight(1f), tone, style = Type.sub.copy(fontWeight = FontWeight.Bold))
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, Modifier.size(18.dp), tone)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    BasicText(metric(habit, s, timer), Modifier.clearAndSetSemantics { }, Type.title.copy(color = palette.text, fontFeatureSettings = "tnum"), maxLines = 1,
                        autoSize = TextAutoSize.StepBased(16.sp, 27.sp, 1.sp))
                    Text(caption(habit, s, timer), Modifier.clearAndSetSemantics { }, palette.secondary, style = Type.foot.copy(fontWeight = FontWeight.Medium))
                }
                RoundButton(habit, tap, s, timer) { dialog = "amount" }
            }
            Graphic(habit, s, tone)
            Details(habit, s, tone)
        }
        CardMenu(habit, tap, menu, { menu = false }, ::detail) { dialog = it }
    }
    when (dialog) {
        "amount" -> {
            val glasses = habit.kind == HabitKind.water && AppModel.data.settings.waterUnit == WaterUnit.glasses
            val glass = if (glasses) maxOf(AppModel.data.settings.glassML, 1.0) else 1.0
            AmountDialog(habit.name, if (habit.kind == HabitKind.water) AppModel.data.waterUnitName else habit.unit, s.value / glass, { dialog = null }) {
                AppModel.setTotal(habit, it * glass)
            }
        }
        "note" -> NoteDialog("Note for today", AppModel.note(habit) ?: "", { dialog = null }) { AppModel.setNote(habit, it) }
        "delete" -> Confirm("Delete ${habit.name}?", "Deleting removes the habit, everything logged for it and its reminder. Archiving keeps the history.",
            "Delete habit and history", { AppModel.delete(habit) }, { dialog = null }, other = "Archive instead" to { AppModel.archive(habit) })
    }
}

/** Seconds since the timer started, ticking. */
@Composable
private fun running(timer: RunningTimer): String {
    val now by produceState(Instant.now(), timer) {
        while (true) {
            value = Instant.now()
            delay(1000 - System.currentTimeMillis() % 1000)
        }
    }
    val s = maxOf(Duration.between(timer.start, now).seconds, 0)
    return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60)
}

@Composable
private fun metric(habit: Habit, s: HabitDayStatus, timer: RunningTimer?): String = when {
    timer != null -> running(timer)
    habit.input == InputType.tick -> if (s.done) "Done" else "To do"
    habit.kind == HabitKind.water -> AppModel.data.waterAmount(s.value)
    habit.kind == HabitKind.sleep -> "${Format.compact(s.value)} h"
    habit.kind == HabitKind.steps -> Format.whole(s.value)
    else -> "${Format.compact(s.value)}/${Format.compact(s.goal)}"
}

private fun caption(habit: Habit, s: HabitDayStatus, timer: RunningTimer?): String = when {
    habit.kind == HabitKind.water -> "of ${AppModel.data.waterAmount(s.goal)} ${AppModel.data.waterUnitName}"
    habit.kind == HabitKind.steps -> "of ${Format.whole(s.goal)}"
    habit.kind == HabitKind.sleep -> "of ${Format.compact(s.goal)} h"
    habit.kind == HabitKind.exercise && habit.source == HabitSource.health && s.value > 0 -> "${Format.whole(s.value)} of ${Format.whole(s.goal)} min"
    habit.kind == HabitKind.devTime && timer != null -> "${Format.compact(s.value)} min logged"
    habit.input != InputType.tick -> if (habit.unit.isEmpty()) "Today" else "${habit.unit} today"
    !AppModel.isPlanned(habit) -> "Rest day"
    s.done -> AppModel.streak(habit).let { if (it > 1) "$it day streak" else "Completed today" }
    else -> "Tap to complete"
}

@Composable
private fun Details(habit: Habit, s: HabitDayStatus, tone: Color) {
    val schedule = AppModel.scheduleDay(habit)
    val small = Type.caption
    if (schedule.isRest && !s.done && habit.input != InputType.tick) Text("Rest day", color = palette.secondary, style = small)
    if (schedule.doneThisWeek != null && schedule.timesPerWeek != null) {
        Text("${schedule.doneThisWeek} of ${schedule.timesPerWeek} this week", color = palette.secondary, style = small)
    }
    if (habit.input != InputType.tick || habit.kind == HabitKind.exercise && habit.source == HabitSource.health && s.value > 0 || !s.done) {
        val days = AppModel.streak(habit)
        if (days >= 2) {
            Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.LocalFireDepartment, null, Modifier.size(15.dp), tone)
                Text("$days day streak", color = tone, style = small)
            }
        }
    }
    AppModel.note(habit)?.takeIf { it.isNotEmpty() }?.let {
        Text(it, color = palette.secondary, style = small, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun Graphic(habit: Habit, s: HabitDayStatus, tone: Color) {
    val settings = AppModel.data.settings
    val glasses = if (habit.kind == HabitKind.water && settings.waterUnit == WaterUnit.glasses) DashboardProgress.glasses(s, settings.glassML) else null
    when {
        habit.kind == HabitKind.steps -> {
            val values = DayKey.range(AppModel.today, 7).map { AppModel.status(habit, it).value }
            val words = "Steps over seven days, ending today: " + values.joinToString(", ") { Format.whole(it) }
            Canvas(Modifier.fillMaxWidth().height(20.dp).semantics { contentDescription = words }) {
                val peak = maxOf(s.goal, values.max(), 1.0)
                val gap = 4.dp.toPx()
                val w = (size.width - gap * 6) / 7
                values.forEachIndexed { i, v ->
                    val h = maxOf(2.dp.toPx(), (size.height * v / peak).toFloat())
                    drawRoundRect(tone.copy(alpha = if (i == 6) 1f else 0.42f), Offset(i * (w + gap), size.height - h), Size(w, h), CornerRadius(minOf(w, h) / 2))
                }
            }
        }
        glasses != null -> Row(Modifier.fillMaxWidth().clearAndSetSemantics { }, Arrangement.spacedBy(3.dp)) {
            for (fill in glasses) {
                val f by androidx.compose.animation.core.animateFloatAsState(fill.toFloat(), tween(300), label = "glass")
                Canvas(Modifier.weight(1f, fill = false).widthIn(max = 14.dp).fillMaxWidth().height(16.dp)) {
                    val r = CornerRadius(2.5.dp.toPx())
                    if (f > 0f) drawRoundRect(tone, Offset(0f, size.height * (1 - f)), Size(size.width, size.height * f), r)
                    val line = 1.2.dp.toPx()
                    drawRoundRect(tone.copy(alpha = 0.65f), Offset(line / 2, line / 2), Size(size.width - line, size.height - line), r, Stroke(line))
                }
            }
        }
        habit.input != InputType.tick -> Bar(s.fraction, tone)
    }
}

@Composable
private fun RoundButton(habit: Habit, tap: Tap, s: HabitDayStatus, timer: RunningTimer?, onAmount: () -> Unit) {
    val tone = palette.tone(habit)
    if (tap == Tap.none || AppModel.exerciseDoneByPhone(habit)) {
        Box(Modifier.size(46.dp).semantics { contentDescription = "Counted by the phone" }, Alignment.Center) {
            Icon(if (s.done) Icons.Filled.CheckCircle else Icons.Outlined.Sensors, null, Modifier.size(27.dp), tone)
        }
        return
    }
    val haptics = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val scale = remember { Animatable(1f) }
    val ripple = remember { Animatable(0f) }
    var wasDone by remember(habit.id, AppModel.today) { mutableStateOf(s.done) }
    LaunchedEffect(s.done) {
        if (s.done && !wasDone) {
            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
            scope.launch {
                ripple.snapTo(0.01f)
                ripple.animateTo(1f, tween(600))
                ripple.snapTo(0f)
            }
            scale.animateTo(1.14f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium))
            scale.animateTo(1f, spring(Spring.DampingRatioLowBouncy, Spring.StiffnessMedium))
        }
        wasDone = s.done
    }
    val label = when (tap) {
        Tap.toggle -> if (s.done) "Undo ${habit.name}" else "Complete ${habit.name}"
        Tap.addWater -> "Add a glass of water"
        Tap.addOne -> "Add one to ${habit.name}"
        Tap.timer -> if (timer == null) "Start ${habit.name}" else "Stop ${habit.name}"
        else -> "Enter amount for ${habit.name}"
    }
    Box(Modifier.size(46.dp).clip(CircleShape).clickable(role = Role.Button) {
        when (tap) {
            Tap.toggle -> AppModel.toggle(habit)
            Tap.addWater -> AppModel.addWater()
            Tap.addOne -> AppModel.addOne(habit)
            Tap.timer -> AppModel.startOrStopTimer(habit)
            else -> onAmount()
        }
    }.semantics { contentDescription = label }, Alignment.Center) {
        if (ripple.value > 0f) {
            Box(Modifier.size(34.dp).scale(1f + 0.6f * ripple.value).border(3.dp, tone.copy(alpha = 0.6f * (1 - ripple.value)), CircleShape))
        }
        if (tap == Tap.toggle && !s.done) {
            Box(Modifier.size(35.dp).border(2.dp, tone, CircleShape))
        } else {
            Box(Modifier.size(35.dp).scale(scale.value).background(tone, CircleShape), Alignment.Center) {
                Icon(when (tap) {
                    Tap.toggle -> Icons.Filled.Check
                    Tap.timer -> if (timer == null) Icons.Filled.PlayArrow else Icons.Filled.Stop
                    Tap.setAmount -> Icons.Filled.Edit
                    else -> Icons.Filled.Add
                }, null, Modifier.size(21.dp), if (palette.dark) Color.Black else Color.White)
            }
        }
    }
}

@Composable
private fun CardMenu(habit: Habit, tap: Tap, open: Boolean, close: () -> Unit, onDetail: () -> Unit, onDialog: (String) -> Unit) {
    DropdownMenu(open, close) {
        @Composable fun item(text: String, danger: Boolean = false, action: () -> Unit) =
            DropdownMenuItem({ Text(text, color = if (danger) palette.red else palette.text, style = Type.body) }, { close(); action() })
        if (tap == Tap.timer && AppModel.data.timer(habit.id) != null) item("Cancel timer", true) { AppModel.cancelTimer(habit) }
        if (tap != Tap.none && !AppModel.exerciseDoneByPhone(habit)) item("Undo last") { AppModel.undoLast(habit) }
        if (tap != Tap.toggle && tap != Tap.none) item("Set today's amount") { onDialog("amount") }
        if (habit.kind == HabitKind.custom || habit.kind == HabitKind.exercise) item("Note for today") { onDialog("note") }
        item("History and goal", action = onDetail)
        HorizontalDivider()
        if (habit.kind == HabitKind.custom) item("Delete habit", true) { onDialog("delete") }
        else item("Hide from Today") { AppModel.setEnabled(habit.kind, false) }
    }
}
