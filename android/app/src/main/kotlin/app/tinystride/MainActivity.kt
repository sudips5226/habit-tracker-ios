package app.tinystride

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.BarChart
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Medication
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import app.tinystride.core.HabitKind
import app.tinystride.core.MedicineShare
import app.tinystride.core.habit
import app.tinystride.phone.Files
import app.tinystride.phone.Steps
import app.tinystride.phone.Syncing
import app.tinystride.ui.Asker
import app.tinystride.ui.Asking
import app.tinystride.ui.CycleLock
import app.tinystride.ui.CycleScreen
import app.tinystride.ui.CycleSettingsPage
import app.tinystride.ui.DayLogPage
import app.tinystride.ui.ImportMedicinesPage
import app.tinystride.ui.InsightsScreen
import app.tinystride.ui.MedicinesScreen
import app.tinystride.ui.Nav
import app.tinystride.ui.RemindersScreen
import app.tinystride.ui.Restoring
import app.tinystride.ui.Tab
import app.tinystride.ui.TinystrideTheme
import app.tinystride.ui.TodayScreen
import app.tinystride.ui.Type
import app.tinystride.ui.WelcomePage
import app.tinystride.ui.palette
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private lateinit var asker: Asker

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // White status bar icons: the top of every screen is purple.
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT))
        asker = Asker(this).also { Asking.host = it }
        if (!AppModel.data.settings.onboarded && Nav.pages.none { it is WelcomePage }) Nav.open(WelcomePage())
        if (savedInstanceState == null) handle(intent)
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                Asking.look(this@MainActivity)
                AppModel.rescheduleSoon()
                var days = 35
                var round = 0
                while (true) {
                    AppModel.noticeDay()
                    launch(Dispatchers.Default) { Steps.refresh(this@MainActivity, days) }.join()
                    days = 2
                    if (round++ % 3 == 0) Syncing.now()   // once a minute, for what the other phone does meanwhile
                    delay(20_000)
                }
            }
        }
        setContent { TinystrideTheme { Root() } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    override fun onStop() {
        super.onStop()
        Syncing.now()
        CycleLock.open = false
        if (AppModel.cycle.requireFaceID) Nav.pages.removeAll { it is DayLogPage || it is CycleSettingsPage }
    }

    override fun onDestroy() {
        super.onDestroy()
        if (Asking.host === asker) Asking.host = null
    }

    private fun handle(intent: Intent) {
        when (intent.action) {
            openPlace -> intent.data?.schemeSpecificPart?.let { Nav.go(it) }
            addWater -> {
                Nav.go("today")
                if (AppModel.data.habit(HabitKind.water)?.enabled == true) AppModel.addWater()
            }
            Intent.ACTION_VIEW -> intent.data?.let { if (!Syncing.cameBack(it)) openFile(it) }
            Intent.ACTION_SEND -> intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)?.let { openFile(it) }
            "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE", Intent.ACTION_VIEW_PERMISSION_USAGE ->
                Nav.message = Nav.Message("What Tinystride reads", "With Health Connect on, Tinystride reads your steps, exercise sessions and sleep to fill in those habits. " +
                    "It never writes anything there. What it reads stays on this phone: it is never synced or sent anywhere, and there are no ads.")
        }
        // Handled once, not again when the screen turns or the app comes back.
        this.intent = Intent(this, MainActivity::class.java)
    }

    /**
     * A medicine file or a backup from WhatsApp, mail or a file app. It's only read here:
     * each medicine is checked by the person before it's saved, and a backup asks first.
     */
    private fun openFile(uri: Uri) {
        lifecycleScope.launch {
            val bytes = try {
                kotlinx.coroutines.withContext(Dispatchers.IO) { Files.read(this@MainActivity, uri, MedicineShare.maxBytes) }
            } catch (e: Exception) {
                Nav.message = Nav.Message("Couldn't open the file", "Try saving it on this phone first, then open it again.")
                return@launch
            }
            if (bytes.take(2_000).toByteArray().decodeToString().contains("app.habittracker.backup")) return@launch Restoring.open(this@MainActivity, uri)
            try {
                Nav.open(ImportMedicinesPage(MedicineShare.read(bytes, AppModel.today)))
            } catch (e: MedicineShare.Failure) {
                Nav.message = Nav.Message("Couldn't open the medicine file", e.problem.message)
            }
        }
    }

    companion object {
        private const val openPlace = "app.tinystride.OPEN"
        private const val addWater = "app.tinystride.ADD_WATER"

        /** Opens the app at a tab, from a notification or a widget. */
        fun open(context: Context, place: String): Intent = Intent(context, MainActivity::class.java).setAction(openPlace)
            .setData(Uri.fromParts("tinystride", place, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}

@Composable
fun Root() {
    val holder = rememberSaveableStateHolder()
    BackHandler(Nav.pages.isNotEmpty()) { if (Nav.pages.lastOrNull() !is WelcomePage) Nav.back() }
    BackHandler(Nav.pages.isEmpty() && Nav.tab != Tab.today) { Nav.tab = Tab.today }

    Box(Modifier.fillMaxSize()) {
        AnimatedContent(Nav.pages.lastOrNull(), transitionSpec = {
            val deeper = (targetState?.key ?: 0) > (initialState?.key ?: 0)
            (slideInHorizontally { if (deeper) it / 4 else -it / 4 } + fadeIn()) togetherWith (slideOutHorizontally { if (deeper) -it / 4 else it / 4 } + fadeOut())
        }, contentKey = { it?.key ?: 0 }, label = "page") { page ->
            holder.SaveableStateProvider(page?.key ?: 0) { if (page == null) Tabs() else page.Show() }
        }
    }

    Nav.message?.let { m ->
        AlertDialog({ Nav.message = null }, { TextButton({ Nav.message = null }) { Text("OK") } }, title = { Text(m.title, style = Type.title2) }, text = { Text(m.text, style = Type.sub) })
    } ?: Restoring.Dialog()
    if (Nav.message == null && Restoring.pending == null && Asking.host != null && !Asking.busy && AppModel.needsStepSource) StepSourceDialog()
}

/** After restoring an iPhone backup: its steps came from Apple Health, so this phone needs its own way. */
@Composable
private fun StepSourceDialog() {
    val context = androidx.compose.ui.platform.LocalContext.current
    AlertDialog({}, { TextButton({ Asking.countSteps(context, true) }) { Text("Count with this phone") } },
        dismissButton = { TextButton({ Steps.settle(context) }) { Text("Type them in") } },
        title = { Text("How should this phone count your steps?", style = Type.title2) },
        text = { Text("On the iPhone they came from Apple Health. This phone can count them itself, or you can type them in. You can change this in Settings.", style = Type.sub) })
}

@Composable
private fun Tabs() {
    val tabs = Tab.entries.filter { it != Tab.medicines || AppModel.showsMedicines }.filter { it != Tab.cycle || AppModel.cycle.enabled }
    val tab = if (Nav.tab in tabs) Nav.tab else Tab.today
    val holder = rememberSaveableStateHolder()
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f)) {
            holder.SaveableStateProvider(tab) {
                when (tab) {
                    Tab.today -> TodayScreen()
                    Tab.insights -> InsightsScreen()
                    Tab.medicines -> MedicinesScreen()
                    Tab.cycle -> CycleScreen()
                    Tab.reminders -> RemindersScreen()
                }
            }
        }
        // Five names side by side don't fit in very large text, so theirs stops growing, as it does on the iPhone.
        val full = LocalDensity.current
        val small = Density(full.density, full.fontScale.coerceAtMost(1.15f))
        NavigationBar(containerColor = palette.card) {
            for (t in tabs) {
                val (icon, name) = when (t) {
                    Tab.today -> Icons.Outlined.CheckCircle to "Today"
                    Tab.insights -> Icons.Outlined.BarChart to "Insights"
                    Tab.medicines -> Icons.Outlined.Medication to "Medicines"
                    Tab.cycle -> Icons.Outlined.WaterDrop to "Cycle"
                    Tab.reminders -> Icons.Outlined.Notifications to "Reminders"
                }
                NavigationBarItem(t == tab, { Nav.tab = t }, { Icon(icon, null) },
                    label = { CompositionLocalProvider(LocalDensity provides small) { Text(name, style = Type.caption, fontWeight = FontWeight.Medium, maxLines = 1, softWrap = false, overflow = TextOverflow.Visible) } },
                    colors = NavigationBarItemDefaults.colors(selectedIconColor = palette.accent, selectedTextColor = palette.accent,
                        unselectedIconColor = palette.secondary, unselectedTextColor = palette.secondary))
            }
        }
    }
}
