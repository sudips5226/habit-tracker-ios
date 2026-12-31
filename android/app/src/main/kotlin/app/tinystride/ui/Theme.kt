package app.tinystride.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import app.tinystride.core.Habit
import app.tinystride.core.HabitColor

/** The Bright look: an indigo-to-violet header with white text, pastel cards below. */
object Brand {
    val indigo = Color(0.255f, 0.18f, 0.69f)
    val violet = Color(0.46f, 0.22f, 0.83f)
    val gradient = Brush.linearGradient(listOf(indigo, violet), Offset(0f, 0f), Offset.Infinite)
    val taken = Color(0.405f, 0.235f, 0.855f)
}

/** The iPhone's system colours, so a habit has the same colour on both phones. */
class Palette(val dark: Boolean) {
    val background = if (dark) Color.Black else Color(0xFFF2F2F7)
    val card = if (dark) Color(0xFF1C1C1E) else Color.White
    val line = if (dark) Color(0xFF38383A) else Color(0xFFE1E1E6)
    val text = if (dark) Color.White else Color(0xFF111114)
    val secondary = if (dark) Color(0xFFA1A1A8) else Color(0xFF68686E)
    val faint = secondary.copy(alpha = 0.14f)
    val accent = if (dark) Color(0.69f, 0.585f, 1f) else Color(0.405f, 0.235f, 0.855f)
    val onAccent = if (dark) Color(0xFF1B0F45) else Color.White
    val red = if (dark) Color(0xFFFF6961) else Color(0xFFC9241B)
    val orange = if (dark) Color(0xFFFFB071) else Color(0xFFAF4809)
    val green = if (dark) Color(0xFF63E6A5) else Color(0xFF087646)
    val pink = if (dark) Color(0xFFFF375F) else Color(0xFFFF2D55)
    /** Pink that stays readable as text. */
    val pinkText = if (dark) Color(0xFFFF97BA) else Color(0xFFBA2455)
    val teal = if (dark) Color(0xFF40C8E0) else Color(0xFF30B0C7)
    val tealText = if (dark) Color(0xFF5DE5D2) else Color(0xFF026F68)

    /** The clear colour, for fills and rings. */
    fun tint(name: String): Color = when (HabitColor.of(name) ?: HabitColor.purple) {
        HabitColor.green -> if (dark) Color(0xFF30D158) else Color(0xFF34C759)
        HabitColor.blue -> if (dark) Color(0xFF0A84FF) else Color(0xFF007AFF)
        HabitColor.orange -> if (dark) Color(0xFFFF9F0A) else Color(0xFFFF9500)
        HabitColor.teal -> teal
        HabitColor.purple -> if (dark) Color(0xFFBF5AF2) else Color(0xFFAF52DE)
        HabitColor.pink -> pink
        HabitColor.yellow -> if (dark) Color(0xFFFFD60A) else Color(0xFFFFCC00)
        HabitColor.red -> if (dark) Color(0xFFFF453A) else Color(0xFFFF3B30)
        HabitColor.indigo -> if (dark) Color(0xFF5E5CE6) else Color(0xFF5856D6)
        HabitColor.mint -> if (dark) Color(0xFF63E6E2) else Color(0xFF00C7BE)
    }

    /** The deeper one, readable as text on a pastel card. */
    fun tone(name: String): Color {
        val (light, night) = when (HabitColor.of(name) ?: HabitColor.purple) {
            HabitColor.green -> 0xFF087646 to 0xFF63E6A5
            HabitColor.blue -> 0xFF145DC0 to 0xFF86C3FF
            HabitColor.orange -> 0xFFAF4809 to 0xFFFFB071
            HabitColor.mint, HabitColor.teal -> 0xFF026F68 to 0xFF5DE5D2
            HabitColor.pink -> 0xFFBA2455 to 0xFFFF97BA
            HabitColor.red -> 0xFFB6252D to 0xFFFFA39D
            HabitColor.yellow -> 0xFF856007 to 0xFFFBDD78
            HabitColor.purple -> 0xFF6933BE to 0xFFDBABFF
            HabitColor.indigo -> 0xFF4F43C9 to 0xFFAEA8FF
        }
        return Color(if (dark) night else light)
    }

    fun tint(habit: Habit) = tint(habit.color)
    fun tone(habit: Habit) = tone(habit.color)
}

val LocalPalette = staticCompositionLocalOf { Palette(false) }

val palette: Palette @Composable get() = LocalPalette.current

@Composable
fun TinystrideTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val p = Palette(dark)
    val scheme = (if (dark) darkColorScheme() else lightColorScheme()).copy(
        primary = p.accent, onPrimary = p.onAccent, primaryContainer = p.accent.copy(alpha = 0.18f), onPrimaryContainer = p.text,
        secondary = p.accent, onSecondary = p.onAccent,
        secondaryContainer = if (dark) Color(0xFF3A2F66) else Color(0xFFE6DFFC), onSecondaryContainer = if (dark) Color.White else Brand.indigo,
        tertiary = p.accent, onTertiary = p.onAccent,
        tertiaryContainer = if (dark) Color(0xFF3A2F66) else Color(0xFFE6DFFC), onTertiaryContainer = if (dark) Color.White else Brand.indigo,
        background = p.background, onBackground = p.text, surface = p.card, onSurface = p.text, onSurfaceVariant = p.secondary,
        surfaceVariant = if (dark) Color(0xFF2C2C2E) else Color(0xFFECECF1),
        surfaceContainerLowest = p.card, surfaceContainerLow = p.card,
        surfaceContainer = if (dark) Color(0xFF1C1C1E) else Color(0xFFFBFAFE),
        surfaceContainerHigh = if (dark) Color(0xFF2C2C2E) else Color(0xFFF7F5FC),
        surfaceContainerHighest = if (dark) Color(0xFF39393D) else Color(0xFFE8E6EF),
        outline = p.secondary, outlineVariant = p.line, error = p.red,
    )
    CompositionLocalProvider(LocalPalette provides p) {
        // There's no Surface around the screens, so say here that icons and text are light in dark mode.
        MaterialTheme(colorScheme = scheme) { CompositionLocalProvider(LocalContentColor provides p.text, content = content) }
    }
}
