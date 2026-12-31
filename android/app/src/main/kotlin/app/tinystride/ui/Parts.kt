package app.tinystride.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.tinystride.core.DayKey
import app.tinystride.core.Format
import app.tinystride.core.TimeOfDay
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle as DateTextStyle
import java.time.temporal.WeekFields
import java.util.Locale

// MARK: Text sizes, close to the iPhone's

object Type {
    val largeTitle = TextStyle(fontSize = 32.sp, lineHeight = 38.sp, fontWeight = FontWeight.Bold)
    val title = TextStyle(fontSize = 27.sp, lineHeight = 32.sp, fontWeight = FontWeight.Bold)
    val title2 = TextStyle(fontSize = 21.sp, lineHeight = 27.sp, fontWeight = FontWeight.Bold)
    val headline = TextStyle(fontSize = 16.5.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold)
    val body = TextStyle(fontSize = 16.5.sp, lineHeight = 22.sp)
    val sub = TextStyle(fontSize = 14.5.sp, lineHeight = 19.5.sp)
    val foot = TextStyle(fontSize = 13.sp, lineHeight = 17.5.sp)
    val caption = TextStyle(fontSize = 12.sp, lineHeight = 16.sp)
}

/** True when the phone's text is set so large that side-by-side layouts have to stack. */
val hugeText: Boolean @Composable get() = LocalDensity.current.fontScale >= 1.5f

// MARK: Dates and times the way the phone writes them

fun dateText(day: String, skeleton: String): String {
    val date = DayKey.date(day) ?: return day
    val locale = Locale.getDefault()
    return date.format(DateTimeFormatter.ofPattern(android.text.format.DateFormat.getBestDateTimePattern(locale, skeleton), locale))
}

fun shortDate(day: String) = dateText(day, "dMMM")

@Composable
fun timeText(at: Instant): String =
    android.text.format.DateFormat.getTimeFormat(LocalContext.current).format(java.util.Date.from(at))

@Composable
fun timeText(slot: TimeOfDay): String = timeText(LocalDate.now().atTime(slot.hour, slot.minute).atZone(ZoneId.systemDefault()).toInstant())

/** Weekday numbers (1 = Sunday) in the order this phone's calendar runs. */
fun weekOrder(): List<Int> {
    val first = WeekFields.of(Locale.getDefault()).firstDayOfWeek.value % 7 + 1
    return (0..6).map { (first - 1 + it) % 7 + 1 }
}

fun weekdayLetter(day: Int): String = weekday(day).getDisplayName(DateTextStyle.NARROW, Locale.getDefault())
fun weekdayName(day: Int): String = weekday(day).getDisplayName(DateTextStyle.FULL, Locale.getDefault())
private fun weekday(day: Int) = DayOfWeek.of(if (day == 1) 7 else day - 1)

// MARK: Screens

/** The row of buttons over the purple header, or a page's title bar. */
@Composable
private fun Bar(start: @Composable RowScope.() -> Unit, title: String?, end: @Composable RowScope.() -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 6.dp), Alignment.Center) {
        if (title != null) {
            Text(title, Modifier.padding(horizontal = 84.dp).semantics { heading() }, Color.White, style = Type.headline,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
            Row(verticalAlignment = Alignment.CenterVertically, content = start)
            Row(verticalAlignment = Alignment.CenterVertically, content = end)
        }
    }
}

@Composable
fun BarIcon(icon: ImageVector, label: String, onClick: () -> Unit) {
    IconButton(onClick) { Icon(icon, label, tint = Color.White) }
}

@Composable
fun BarText(text: String, enabled: Boolean = true, onClick: () -> Unit) {
    TextButton(onClick, enabled = enabled) {
        Text(text, color = Color.White.copy(alpha = if (enabled) 1f else 0.45f), style = Type.headline)
    }
}

/** A tab's first screen: the gradient block with the title, one line under it and an icon. */
@Composable
fun TabScreen(title: String, subtitle: String, icon: ImageVector, start: @Composable RowScope.() -> Unit = {},
              end: @Composable RowScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().background(palette.background)) {
        Column(Modifier.fillMaxWidth().background(Brand.gradient).windowInsetsPadding(WindowInsets.statusBars)) {
            Bar(start, null, end)
            Row(Modifier.padding(start = 18.dp, end = 18.dp, bottom = 18.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(title, Modifier.semantics { heading() }, Color.White, style = Type.largeTitle)
                    Text(subtitle, color = Color.White.copy(alpha = 0.9f), style = Type.sub)
                }
                if (!hugeText) {
                    Box(Modifier.size(54.dp).background(Color.White.copy(alpha = 0.16f), CircleShape), Alignment.Center) {
                        Icon(icon, null, Modifier.size(27.dp), Color.White)
                    }
                }
            }
        }
        Sections(content = content)
    }
}

/** A page over the tabs. With [onSave] it's a form: Cancel on the left and the action on the right. */
@Composable
fun PageScreen(title: String, save: String? = null, canSave: Boolean = true, close: Boolean = save != null, back: Boolean = true,
               onSave: () -> Unit = {}, end: @Composable RowScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().background(palette.background)) {
        Box(Modifier.fillMaxWidth().background(Brand.indigo).windowInsetsPadding(WindowInsets.statusBars)) {
            Bar({
                if (back) BarIcon(if (close) Icons.Filled.Close else Icons.AutoMirrored.Filled.ArrowBack, if (close) "Cancel" else "Back") { Nav.back() }
            }, title, {
                end()
                if (save != null) BarText(save, canSave, onSave)
            })
        }
        Sections(bottomBar = false, content = content)
    }
}

/** The scrolling part: rounded white groups on grey, as on the iPhone. */
@Composable
private fun Sections(bottomBar: Boolean = true, content: @Composable ColumnScope.() -> Unit) {
    var m = Modifier.fillMaxSize()
    // On a tab, the bar at the bottom already keeps clear of the phone's own buttons.
    m = m.windowInsetsPadding(if (bottomBar) WindowInsets(0, 0, 0, 0) else WindowInsets.navigationBars.union(WindowInsets.ime))
    Column(m.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(top = 18.dp, bottom = 28.dp),
        Arrangement.spacedBy(22.dp), content = content)
}

/** A group of rows with an optional title above and a note below. The gaps between rows show as hairlines. */
@Composable
fun Section(header: String? = null, footer: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(7.dp)) {
        if (header != null) {
            Text(header, Modifier.padding(horizontal = 14.dp).semantics { heading() }, palette.secondary, style = Type.sub.copy(fontWeight = FontWeight.SemiBold))
        }
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(palette.line), Arrangement.spacedBy(0.8.dp), content = content)
        if (footer != null) Text(footer, Modifier.padding(horizontal = 14.dp), palette.secondary, style = Type.foot)
    }
}

/** A note on its own between groups. */
@Composable
fun Note(text: String, color: Color = palette.secondary) =
    Text(text, Modifier.padding(horizontal = 14.dp), color, style = Type.foot)

// MARK: Rows

@Composable
fun Cell(onClick: (() -> Unit)? = null, enabled: Boolean = true, modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    var m = Modifier.fillMaxWidth().background(palette.card)
    if (onClick != null) m = m.clickable(enabled = enabled, role = Role.Button, onClick = onClick)
    Row(m.then(modifier).heightIn(min = 50.dp).padding(horizontal = 16.dp, vertical = 10.dp).alpha(if (enabled) 1f else 0.45f),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically, content)
}

/** A row that holds a whole block. */
@Composable
fun BlockCell(content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxWidth().background(palette.card).padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(6.dp), content = content)

@Composable
fun RowIcon(icon: ImageVector?, tint: Color = palette.accent) {
    if (icon != null) Icon(icon, null, Modifier.size(23.dp), tint)
}

@Composable
fun RowScope.RowText(text: String, color: Color = palette.text, style: TextStyle = Type.body) =
    Text(text, Modifier.weight(1f), color, style = style)

@Composable
fun ToggleRow(text: String, on: Boolean, icon: ImageVector? = null, iconTint: Color = palette.accent, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Cell(modifier = Modifier.toggleable(on, enabled = enabled, role = Role.Switch, onValueChange = onChange)) {
        RowIcon(icon, iconTint)
        RowText(text)
        Switch(on, null, enabled = enabled, colors = SwitchDefaults.colors(checkedTrackColor = Color(0xFF34C759), checkedThumbColor = Color.White,
            checkedBorderColor = Color.Transparent))
    }
}

@Composable
fun LinkRow(text: String, icon: ImageVector? = null, value: String? = null, iconTint: Color = palette.accent, onClick: () -> Unit) {
    Cell(onClick) {
        RowIcon(icon, iconTint)
        RowText(text)
        if (value != null) Text(value, color = palette.secondary, style = Type.body)
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = palette.secondary.copy(alpha = 0.6f))
    }
}

@Composable
fun ActionRow(text: String, icon: ImageVector? = null, color: Color = palette.accent, enabled: Boolean = true, onClick: () -> Unit) {
    Cell(onClick, enabled) {
        RowIcon(icon, color)
        RowText(text, color)
    }
}

@Composable
fun InfoRow(label: String, value: String) = Cell {
    RowText(label)
    Text(value, color = palette.secondary, style = Type.body, textAlign = TextAlign.End)
}

/** − and + buttons. With [typed], tapping the text opens a box to type the number. */
@Composable
fun StepperRow(text: String, value: Double, range: ClosedFloatingPointRange<Double>, step: Double, typed: String? = null, onChange: (Double) -> Unit) {
    var typing by remember { mutableStateOf(false) }
    Cell(if (typed != null) ({ typing = true }) else null) {
        RowText(text)
        Row(Modifier.clip(RoundedCornerShape(10.dp)).background(palette.faint), verticalAlignment = Alignment.CenterVertically) {
            IconButton({ onChange((value - step).coerceIn(range)) }, enabled = value > range.start) { Icon(Icons.Filled.Remove, "Less: $text") }
            Box(Modifier.size(1.dp, 20.dp).background(palette.secondary.copy(alpha = 0.3f)))
            IconButton({ onChange((value + step).coerceIn(range)) }, enabled = value < range.endInclusive) { Icon(Icons.Filled.Add, "More: $text") }
        }
    }
    if (typing) AmountDialog(typed ?: text, "", value, { typing = false }) { onChange(it.coerceIn(range)) }
}

@Composable
fun StepperRow(text: String, value: Int, range: IntRange, step: Int = 1, onChange: (Int) -> Unit) =
    StepperRow(text, value.toDouble(), range.first.toDouble()..range.last.toDouble(), step.toDouble()) { onChange(it.toInt()) }

@Composable
fun <T> ChoiceRow(text: String, options: List<Pair<T, String>>, selected: T, other: String = "", onPick: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Cell({ open = true }) {
        RowText(text)
        Box {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(options.firstOrNull { it.first == selected }?.second ?: other, color = palette.accent, style = Type.body)
                Icon(Icons.Filled.UnfoldMore, null, Modifier.size(18.dp), palette.accent)
            }
            DropdownMenu(open, { open = false }) {
                for ((option, label) in options) {
                    DropdownMenuItem({ Text(label, style = Type.body, fontWeight = if (option == selected) FontWeight.Bold else null) },
                        { open = false; onPick(option) })
                }
            }
        }
    }
}

@Composable
fun FieldRow(value: String, placeholder: String, keyboard: KeyboardType = KeyboardType.Text, lines: Int = 1, code: Boolean = false, onChange: (String) -> Unit) {
    Cell {
        BasicTextField(value, onChange, Modifier.weight(1f).semantics { contentDescription = placeholder },
            textStyle = Type.body.copy(color = palette.text), cursorBrush = SolidColor(palette.accent),
            singleLine = lines == 1, maxLines = lines,
            keyboardOptions = if (code) KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false) else KeyboardOptions(if (keyboard == KeyboardType.Text) KeyboardCapitalization.Sentences else KeyboardCapitalization.None, keyboardType = keyboard),
            decorationBox = { inner ->
                Box(Modifier.fillMaxWidth(), Alignment.CenterStart) {
                    if (value.isEmpty()) Text(placeholder, color = palette.secondary.copy(alpha = 0.75f), style = Type.body)
                    inner()
                }
            })
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TimeRow(text: String, time: TimeOfDay, onRemove: (() -> Unit)? = null, onChange: (TimeOfDay) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Cell({ open = true }) {
        RowText(text)
        Text(timeText(time), Modifier.clip(RoundedCornerShape(9.dp)).background(palette.faint).padding(10.dp, 6.dp), palette.text, style = Type.body)
        if (onRemove != null) IconButton(onRemove, Modifier.size(32.dp)) { Icon(Icons.Filled.Close, "Remove $text", tint = palette.secondary) }
    }
    if (open) {
        val state = rememberTimePickerState(time.hour, time.minute, android.text.format.DateFormat.is24HourFormat(LocalContext.current))
        AlertDialog({ open = false }, { TextButton({ open = false; onChange(TimeOfDay(state.hour, state.minute)) }) { Text("OK") } },
            dismissButton = { TextButton({ open = false }) { Text("Cancel") } },
            title = { Text(text, style = Type.headline) }, text = { TimePicker(state) })
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DateRow(text: String, day: String, from: String? = null, to: String? = null, onChange: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Cell({ open = true }) {
        RowText(text)
        Text(dateText(day, "dMMMyyyy"), Modifier.clip(RoundedCornerShape(9.dp)).background(palette.faint).padding(10.dp, 6.dp), palette.text, style = Type.body)
    }
    if (open) DayDialog(day, from, to, { open = false }, onChange)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DayDialog(day: String, from: String?, to: String?, onClose: () -> Unit, onPick: (String) -> Unit) {
    fun key(ms: Long) = DayKey.key(Instant.ofEpochMilli(ms).atZone(ZoneOffset.UTC).toLocalDate())
    val state = rememberDatePickerState(DayKey.start(day, ZoneOffset.UTC)?.toEpochMilli(), selectableDates = object : SelectableDates {
        override fun isSelectableDate(utcTimeMillis: Long) = key(utcTimeMillis).let { (from == null || it >= from) && (to == null || it <= to) }
    })
    DatePickerDialog(onClose, { TextButton({ onClose(); state.selectedDateMillis?.let { onPick(key(it)) } }) { Text("OK") } },
        dismissButton = { TextButton(onClose) { Text("Cancel") } }) { DatePicker(state) }
}

/** A few choices side by side, or under each other in very large text. */
@Composable
fun <T> Segments(options: List<Pair<T, String>>, selected: T, color: Color = palette.accent, onPick: (T) -> Unit) {
    val box = Modifier.fillMaxWidth().clip(RoundedCornerShape(11.dp)).background(palette.faint).padding(3.dp)
    if (hugeText) Column(box, Arrangement.spacedBy(2.dp)) {
        for ((option, label) in options) Segment(label, option == selected, color, Modifier.fillMaxWidth()) { onPick(option) }
    } else Row(box, Arrangement.spacedBy(2.dp)) {
        for ((option, label) in options) Segment(label, option == selected, color, Modifier.weight(1f)) { onPick(option) }
    }
}

@Composable
private fun Segment(label: String, on: Boolean, color: Color, modifier: Modifier, onPick: () -> Unit) {
    Box(modifier.clip(RoundedCornerShape(9.dp)).background(if (on) color else Color.Transparent)
        .selectable(on, role = Role.RadioButton, onClick = onPick).heightIn(min = 38.dp).padding(horizontal = 3.dp, vertical = 5.dp), Alignment.Center) {
        Text(label, color = if (on) (if (color == palette.accent) palette.onAccent else Color.White) else palette.text, style = Type.foot,
            fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
    }
}

/** Seven small buttons for picking the days a reminder, habit or medicine runs on. At least one stays on. */
@Composable
fun WeekdayPicker(selection: Set<Int>, onChange: (Set<Int>) -> Unit) {
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp)) {
        for (day in weekOrder()) {
            val on = day in selection
            Box(Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).background(if (on) palette.accent else palette.faint)
                .toggleable(on, role = Role.Checkbox) { onChange(if (!on) selection + day else if (selection.size > 1) selection - day else selection) }
                .heightIn(min = 42.dp).semantics { contentDescription = weekdayName(day) }, Alignment.Center) {
                Text(weekdayLetter(day), Modifier.clearAndSetSemantics { }, if (on) palette.onAccent else palette.text, style = Type.foot, fontWeight = FontWeight.Bold)
            }
        }
    }
}

/** The ⋮ button with a short list, where the iPhone has a swipe. */
@Composable
fun MoreMenu(label: String, vararg items: Pair<String, () -> Unit>) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true }) { Icon(Icons.Filled.MoreVert, label, tint = palette.secondary) }
        DropdownMenu(open, { open = false }) {
            for ((text, action) in items) DropdownMenuItem({ Text(text, style = Type.body) }, { open = false; action() })
        }
    }
}

// MARK: Dialogs

@Composable
fun Confirm(title: String, text: String?, yes: String, onYes: () -> Unit, onClose: () -> Unit, danger: Boolean = true,
            other: Pair<String, () -> Unit>? = null) {
    AlertDialog(onClose, {
        TextButton({ onClose(); onYes() }) { Text(yes, color = if (danger) palette.red else palette.accent, fontWeight = FontWeight.SemiBold) }
    }, dismissButton = {
        Row {
            if (other != null) TextButton({ onClose(); other.second() }) { Text(other.first) }
            TextButton(onClose) { Text("Cancel") }
        }
    }, title = { Text(title, style = Type.title2) }, text = text?.let { { Text(it, style = Type.sub) } })
}

/** Typing a number: steps by hand, minutes, a count, a refill. */
@Composable
fun AmountDialog(title: String, unit: String, initial: Double, onClose: () -> Unit, onSave: (Double) -> Unit) {
    val start = if (initial > 0) Format.compact(initial) else ""
    var text by remember { mutableStateOf(TextFieldValue(start, TextRange(0, start.length))) }
    val focus = remember { FocusRequester() }
    val number = text.text.replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 }
    AlertDialog(onClose, {
        TextButton({ onClose(); onSave(number ?: 0.0) }, enabled = number != null || text.text.isEmpty()) { Text("Save") }
    }, dismissButton = { TextButton(onClose) { Text("Cancel") } }, title = { Text(title, style = Type.title2) }, text = {
        OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth().focusRequester(focus), singleLine = true, textStyle = Type.title2,
            suffix = if (unit.isEmpty()) null else ({ Text(unit) }), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
    })
    LaunchedEffect(Unit) { focus.requestFocus() }
}

@Composable
fun NoteDialog(title: String, initial: String, onClose: () -> Unit, onSave: (String) -> Unit) {
    var text by remember { mutableStateOf(initial) }
    AlertDialog(onClose, { TextButton({ onClose(); onSave(text) }) { Text("Save") } }, dismissButton = { TextButton(onClose) { Text("Cancel") } },
        title = { Text(title, style = Type.title2) }, text = {
            OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth(), placeholder = { Text("One line") }, maxLines = 3,
                keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences))
        })
}

// MARK: Drawings

@Composable
fun Ring(fraction: Double, color: Color, size: Int, width: Float, track: Color = color.copy(alpha = 0.18f), content: @Composable () -> Unit = {}) {
    val shown by androidx.compose.animation.core.animateFloatAsState(fraction.toFloat().coerceIn(0f, 1f), label = "ring")
    Box(Modifier.size(size.dp), Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val w = width.dp.toPx()
            val box = Size(this.size.width - w, this.size.height - w)
            drawArc(track, 0f, 360f, false, Offset(w / 2, w / 2), box, style = Stroke(w))
            if (shown > 0f) drawArc(color, -90f, 360 * shown, false, Offset(w / 2, w / 2), box, style = Stroke(w, cap = StrokeCap.Round))
        }
        content()
    }
}

@Composable
fun Bar(fraction: Double, color: Color) {
    val shown by androidx.compose.animation.core.animateFloatAsState(fraction.toFloat().coerceIn(0f, 1f), label = "bar")
    Canvas(Modifier.fillMaxWidth().height(6.dp).clearAndSetSemantics { }) {
        val h = size.height
        drawLine(color.copy(alpha = 0.2f), Offset(h / 2, h / 2), Offset(size.width - h / 2, h / 2), h, StrokeCap.Round)
        if (shown > 0f) drawLine(color, Offset(h / 2, h / 2), Offset(h / 2 + (size.width - h) * shown, h / 2), h, StrokeCap.Round)
    }
}

/** Reads out "on" and "off" for a tick drawn by hand. */
fun Modifier.ticked(on: Boolean) = semantics { stateDescription = if (on) "Selected" else "Not selected" }

@Composable
fun noRipple() = remember { MutableInteractionSource() }
