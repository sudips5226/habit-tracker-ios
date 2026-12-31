package app.tinystride

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import app.tinystride.core.AppData
import app.tinystride.core.Defaults
import app.tinystride.phone.PhonePrefs
import app.tinystride.ui.Nav
import app.tinystride.ui.Tab
import java.io.File

/** What every test on the emulator uses. */
object Device {
    val instrumentation = InstrumentationRegistry.getInstrumentation()!!
    val context: Context = instrumentation.targetContext
    val ui: UiDevice = UiDevice.getInstance(instrumentation)

    fun shell(command: String): String = ui.executeShellCommand(command)
    fun onMain(work: () -> Unit) = instrumentation.runOnMainSync(work)

    /** Starts from a phone that has [data] on it. */
    fun begin(data: AppData = fresh()) {
        onMain {
            Nav.pages.clear()
            Nav.message = null
            Nav.tab = Tab.today
            AppModel.change { copyFrom(data) }
        }
        PhonePrefs.of(context).let { it.countSteps = false; it.healthConnect = false }
        shell("cmd notification cancel_all") // not on every version; the tests check by tag anyway
    }

    fun fresh() = Defaults.newData().apply { settings = settings.copy(onboarded = true) }

    private fun AppData.copyFrom(o: AppData) {
        version = o.version; habits = o.habits; logs = o.logs; snapshots = o.snapshots; reminders = o.reminders
        settings = o.settings; timers = o.timers; cycle = o.cycle; buddy = o.buddy; medicines = o.medicines
    }

    fun open(intent: Intent = Intent(context, MainActivity::class.java)) {
        ui.wakeUp()
        ui.pressHome()
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        ui.wait(Until.hasObject(By.pkg(context.packageName).depth(0)), 15_000)
        ui.waitForIdle()
    }

    fun find(selector: BySelector, seconds: Long = 8): UiObject2 = ui.wait(Until.findObject(selector), seconds * 1000)
        ?: throw AssertionError("Not on the screen: $selector\n${texts()}").also { picture("missing") }

    fun text(text: String, seconds: Long = 8) = find(By.text(text), seconds)
    fun sees(selector: BySelector, seconds: Long = 4) = ui.wait(Until.hasObject(selector), seconds * 1000) == true
    fun texts() = ui.findObjects(By.textContains("")).mapNotNull { try { it.text } catch (e: Exception) { null } }

    fun waitFor(what: String, seconds: Long = 10, test: () -> Boolean) {
        val end = System.currentTimeMillis() + seconds * 1000
        while (!test()) {
            if (System.currentTimeMillis() > end) throw AssertionError("Didn't happen in $seconds s: $what")
            Thread.sleep(150)
        }
    }

    /** Saved where the build machine picks them up. */
    fun picture(name: String): Bitmap {
        ui.waitForIdle()
        val shot = instrumentation.uiAutomation.takeScreenshot()
        save(name, shot)
        return shot
    }

    fun save(name: String, picture: Bitmap) {
        val folder = File(context.getExternalFilesDir(null), "pictures").apply { mkdirs() }
        File(folder, "$name.png").outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }
}
