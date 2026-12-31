package app.tinystride.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.ActionParameters
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import androidx.glance.background
import androidx.glance.color.ColorProvider
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import app.tinystride.AppModel
import app.tinystride.MainActivity
import app.tinystride.R
import app.tinystride.core.Glance
import app.tinystride.core.LogSource
import java.util.Date

object Widgets {
    suspend fun update(context: Context) {
        WaterWidget().updateAll(context)
        StepsWidget().updateAll(context)
        TodayWidget().updateAll(context)
        LineWidget().updateAll(context)
    }
}

class WaterWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget = WaterWidget() }
class StepsWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget = StepsWidget() }
class TodayWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget = TodayWidget() }
class LineWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget = LineWidget() }

/** The + button on the water widget: adds a glass without opening the app. */
class AddGlass : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        AppModel.noticeDay()
        AppModel.addWater(LogSource.widget)
        AppModel.flush()
        Widgets.update(context)
    }
}

// MARK: Pieces

private val ink = ColorProvider(Color(0xFF1C1C1E), Color.White)
private val soft = ColorProvider(Color(0xFF5F5F66), Color(0xFFB4B4BB))
private val blue = ColorProvider(Color(0xFF145DC0), Color(0xFF86C3FF))
private val green = ColorProvider(Color(0xFF087646), Color(0xFF63E6A5))
private val blueWash = ColorProvider(Color(0xFFE0EEFF), Color(0xFF16283D))
private val greenWash = ColorProvider(Color(0xFFE2F7E9), Color(0xFF15301F))
private val white = ColorProvider(Color.White, Color.White)
private val whiteSoft = ColorProvider(Color(0xFFDCD4F7), Color(0xFFDCD4F7))
private val yellow = ColorProvider(Color(0xFFFFE066), Color(0xFFFFE066))

private fun style(size: TextUnit, color: ColorProvider = ink, bold: Boolean = false) =
    TextStyle(color, size, if (bold) FontWeight.Bold else FontWeight.Normal)

/** A widget's outside: the pastel or the purple, rounded like the phone's other widgets, opening the app on a tap. */
@Composable
private fun Shell(place: String, wash: ColorProvider? = null, content: @Composable () -> Unit) {
    val context = LocalContext.current
    val m = GlanceModifier.fillMaxSize().cornerRadius(android.R.dimen.system_app_widget_background_radius)
        .clickable(actionStartActivity(MainActivity.open(context, place))).padding(14.dp)
    Box(if (wash != null) m.background(wash) else m.background(ImageProvider(R.drawable.preview_brand)), Alignment.CenterStart) { content() }
}

@Composable
private fun Off(icon: Int, text: String) = Column {
    Image(ImageProvider(icon), null, GlanceModifier.size(22.dp), colorFilter = ColorFilter.tint(soft))
    Spacer(GlanceModifier.height(6.dp))
    Text(text, style = style(12.sp, soft))
}

@Composable
private fun Ring(fraction: Double, day: Color, night: Color, size: Dp, content: @Composable () -> Unit) {
    val dark = LocalContext.current.resources.configuration.isNightModeActive
    val px = (size.value * LocalContext.current.resources.displayMetrics.density).toInt().coerceIn(40, 400)
    Box(GlanceModifier.size(size), Alignment.Center) {
        Image(ImageProvider(ring(fraction, if (dark) night else day, px)), null, GlanceModifier.size(size))
        content()
    }
}

private fun ring(fraction: Double, color: Color, px: Int): Bitmap {
    val out = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
    val w = px * 0.1f
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = w; strokeCap = Paint.Cap.ROUND }
    val canvas = Canvas(out)
    paint.color = color.copy(alpha = 0.22f).toArgb()
    canvas.drawArc(w / 2, w / 2, px - w / 2, px - w / 2, 0f, 360f, false, paint)
    paint.color = color.toArgb()
    if (fraction > 0) canvas.drawArc(w / 2, w / 2, px - w / 2, px - w / 2, -90f, (360 * fraction.coerceIn(0.0, 1.0)).toFloat(), false, paint)
    return out
}

@Composable
private fun glance(): Glance = Glance.of(AppModel.data, AppModel.today)

private val wide: Boolean @Composable get() = LocalSize.current.width >= 220.dp

// MARK: Water

class WaterWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override suspend fun provideGlance(context: Context, id: GlanceId) = provideContent {
        AppModel.noticeDay()
        Shell("today", blueWash) {
            val water = glance().water
            if (water == null) Off(R.drawable.ic_water, "Water is turned off. Turn it on in the app's Settings.")
            else if (wide) Row(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                Ring(water.fraction, Color(0xFF007AFF), Color(0xFF0A84FF), 78.dp) {
                    Image(ImageProvider(R.drawable.ic_water), null, GlanceModifier.size(26.dp), colorFilter = ColorFilter.tint(blue))
                }
                Spacer(GlanceModifier.width(14.dp))
                Column(GlanceModifier.defaultWeight()) {
                    Text("Water", style = style(16.sp, bold = true))
                    Text(if (water.done) "${water.text}, goal reached" else water.text, style = style(13.sp, soft))
                    Spacer(GlanceModifier.height(8.dp))
                    GlassButton()
                }
            } else Column(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                Text("Water", style = style(13.sp, blue, true))
                Text(water.amount, style = style(32.sp, bold = true), maxLines = 1)
                Text(if (water.done) "goal reached" else "of ${water.goalAmount} ${water.unit}", style = style(12.sp, soft), maxLines = 1)
                Spacer(GlanceModifier.height(6.dp))
                GlassButton()
            }
        }
    }

    @Composable
    private fun GlassButton() = Row(GlanceModifier.fillMaxWidth().height(38.dp).cornerRadius(19.dp).background(ColorProvider(Color(0xFF145DC0), Color(0xFF2B7DE9)))
        .clickable(actionRunCallback<AddGlass>()).semantics { contentDescription = "Add a glass of water" }, Alignment.CenterHorizontally, Alignment.CenterVertically) {
        Image(ImageProvider(R.drawable.ic_add), null, GlanceModifier.size(18.dp), colorFilter = ColorFilter.tint(white))
        Text(" Glass", style = style(14.sp, white, true))
    }
}

// MARK: Steps

class StepsWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override suspend fun provideGlance(context: Context, id: GlanceId) = provideContent {
        AppModel.noticeDay()
        val g = glance()
        val steps = g.steps
        Shell("today", greenWash) {
            if (steps == null) Off(R.drawable.ic_walk, "Steps are turned off. Turn them on in the app's Settings.")
            else Column(GlanceModifier.fillMaxSize(), Alignment.CenterVertically, Alignment.CenterHorizontally) {
                val room = minOf(LocalSize.current.width - 28.dp, LocalSize.current.height - 48.dp)
                val updated = g.stepsUpdated?.let { "Updated " + android.text.format.DateFormat.getTimeFormat(LocalContext.current).format(Date.from(it)) } ?: "Steps"
                if (room >= 84.dp) {
                    Ring(steps.fraction, Color(0xFF34C759), Color(0xFF30D158), minOf(room, 130.dp)) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(steps.amount, style = style(19.sp, bold = true), maxLines = 1)
                            Text("of ${steps.goalAmount}", style = style(11.sp, soft), maxLines = 1)
                        }
                    }
                    Spacer(GlanceModifier.height(4.dp))
                } else {
                    Text(steps.amount, style = style(24.sp, bold = true), maxLines = 1)
                    Text("of ${steps.goalAmount} steps", style = style(12.sp, soft), maxLines = 1)
                }
                Text(updated, style = style(11.sp, if (g.stepsUpdated == null) green else soft), maxLines = 1)
            }
        }
    }
}

// MARK: Today

/** Habits done today and the next dose. Medicine names show only when turned on; cycle details never show here. */
class TodayWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override suspend fun provideGlance(context: Context, id: GlanceId) = provideContent {
        AppModel.noticeDay()
        val g = glance()
        Shell("today") {
            if (wide) Row(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                Ring(if (g.habitsPlanned > 0) g.habitsDone.toDouble() / g.habitsPlanned else 0.0, Color.White, Color.White, 78.dp) {
                    Text("${g.habitsDone}/${g.habitsPlanned}", style = style(18.sp, white, true))
                }
                Spacer(GlanceModifier.width(14.dp))
                Column(GlanceModifier.defaultWeight()) {
                    Text("Today", style = style(16.sp, white, true))
                    Text(g.habitsText, style = style(13.sp, whiteSoft))
                    g.nextDose?.let { Spacer(GlanceModifier.height(6.dp)); DoseLine(it) }
                }
            } else Column(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                Text("Today", style = style(13.sp, whiteSoft, true))
                Text("${g.habitsDone} of ${g.habitsPlanned}", style = style(28.sp, white, true), maxLines = 1)
                Text("habits done", style = style(12.sp, whiteSoft))
                g.nextDose?.let { Spacer(GlanceModifier.height(8.dp)); DoseLine(it) }
            }
        }
    }

    @Composable
    private fun DoseLine(dose: Glance.NextDose) = Row(verticalAlignment = Alignment.CenterVertically) {
        val color = if (dose.overdue) yellow else white
        Image(ImageProvider(R.drawable.ic_pill), null, GlanceModifier.size(15.dp), colorFilter = ColorFilter.tint(color))
        Text(" ${dose.name} ${dose.time}", style = style(12.sp, color, true), maxLines = 1)
    }
}

// MARK: Daily line

class LineWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override suspend fun provideGlance(context: Context, id: GlanceId) = provideContent {
        AppModel.noticeDay()
        Shell("today") {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (wide) {
                    Image(ImageProvider(R.drawable.ic_quote), null, GlanceModifier.size(22.dp), colorFilter = ColorFilter.tint(whiteSoft))
                    Spacer(GlanceModifier.width(8.dp))
                }
                Text(AppModel.dailyLine ?: "The daily line is off in Tinystride's Settings.", style = style(if (wide) 17.sp else 15.sp, white, true))
            }
        }
    }
}
