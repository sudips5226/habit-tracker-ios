package app.tinystride

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import app.tinystride.Device.context
import app.tinystride.Device.shell
import app.tinystride.core.*
import app.tinystride.widget.*
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Widgets on a real home screen, and the Quick Settings tile. */
@RunWith(AndroidJUnit4::class)
class HomeTest {
    private fun water() = AppModel.status(AppModel.data.habit(HabitKind.water)!!).value

    @Before fun ready() {
        Device.begin()
        repeat(3) { AppModel.addWater() }
        AppModel.change {
            medicines.save(Medicine(name = "Secret 5 mg", times = listOf(TimeOfDay(23, 58)), startDay = AppModel.today))
            setTotal(habit(HabitKind.steps)!!.id, AppModel.today, 5230.0)
        }
    }

    @Test fun widgets() {
        val manager = AppWidgetManager.getInstance(context)
        assertTrue(manager.isRequestPinAppWidgetSupported)
        for (kind in listOf(WaterWidgetReceiver::class.java, StepsWidgetReceiver::class.java, TodayWidgetReceiver::class.java, LineWidgetReceiver::class.java)) {
            val name = ComponentName(context, kind)
            val before = manager.getAppWidgetIds(name).size
            Device.open()   // Android only lets the app in front ask for a widget
            Device.onMain { manager.requestPinAppWidget(name, null, null) }
            Device.find(By.text(java.util.regex.Pattern.compile("(?i)add automatically|add to home screen|add")), 12).click()
            Device.waitFor("$kind on the home screen") { manager.getAppWidgetIds(name).size > before }
        }
        Device.ui.pressHome()
        // The launcher puts them on its first page with room, and sometimes shows another one.
        if (!Device.sees(By.desc("Add a glass of water"), 8)) {
            val w = Device.ui.displayWidth
            val h = Device.ui.displayHeight
            Device.ui.swipe(w * 4 / 5, h / 3, w / 5, h / 3, 15)
        }
        Device.find(By.desc("Add a glass of water"), 15)
        Thread.sleep(1500)
        Device.picture("50-widgets")
        assertTrue("the medicine's name is hidden", !Device.sees(By.textContains("Secret"), 1))
        assertEquals(750.0, water(), 0.0)
        Device.find(By.desc("Add a glass of water")).click()
        Device.waitFor("the glass") { water() == 1000.0 }
        Device.text("4", 15)
        Device.picture("51-widget-after-glass")
        shell("cmd uimode night yes")
        Thread.sleep(4000)
        Device.picture("52-widgets-dark")
        shell("cmd uimode night no")
    }

    @Test fun quickSettingsTile() {
        val tile = "app.tinystride/.phone.WaterTile"
        shell("cmd statusbar add-tile $tile")
        Device.ui.openQuickSettings()
        Thread.sleep(2500)
        Device.picture("53-tile")
        shell("cmd statusbar click-tile $tile")
        Device.waitFor("the glass from the tile") { water() == 1000.0 }
        Thread.sleep(1200)
        Device.picture("54-tile-after")
        assertEquals(LogSource.control, AppModel.data.logs.last { it.value == 250.0 }.source)
        shell("cmd statusbar remove-tile $tile")
        shell("cmd statusbar collapse")
    }
}
