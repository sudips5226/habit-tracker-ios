package app.tinystride

import android.os.Build
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import app.tinystride.Device.context
import app.tinystride.core.HabitKind
import app.tinystride.core.HabitSource
import app.tinystride.core.habit
import app.tinystride.ui.Asking
import app.tinystride.ui.Nav
import app.tinystride.ui.SettingsPage
import java.util.regex.Pattern
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Starts without the health permissions: run-tests.sh takes them away first, since that ends the app. */
@RunWith(AndroidJUnit4::class)
class HealthSwitchTest {
    /** The switch in Settings, through Health Connect's own permission screen. */
    @Test fun healthConnectSwitchAsksAndTurnsOn() {
        assumeTrue("Built in from Android 14", Build.VERSION.SDK_INT >= 34)
        Device.begin()
        Device.open()
        Device.onMain { Nav.open(SettingsPage()) }
        Device.text("Read from Health Connect").click()
        // The first time, Health Connect introduces itself.
        val words = { s: String -> By.text(Pattern.compile(s, Pattern.CASE_INSENSITIVE)) }
        if (Device.sees(words("get started"), 6)) Device.find(words("get started")).click()
        Device.find(words("allow all"), 12)
        Device.picture("47-health-connect")
        Device.find(words("allow all")).click()
        Device.find(words("allow")).click()
        // Reading in the background is asked on a page of its own on newer versions.
        if (Device.sees(words("allow"), 3)) Device.find(words("allow")).click()
        Device.waitFor("the switch to turn on", 15) { Asking.healthConnect }
        assertEquals(HabitSource.health, AppModel.data.habit(HabitKind.steps)!!.source)
        Device.picture("48-health-connect-on")
    }
}
