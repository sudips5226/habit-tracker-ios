package app.tinystride

import android.content.Intent
import android.net.Uri
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import app.tinystride.Device.context
import app.tinystride.Device.onMain
import app.tinystride.Device.shell
import app.tinystride.Device.ui
import app.tinystride.core.*
import app.tinystride.phone.Syncing
import app.tinystride.ui.Nav
import app.tinystride.ui.SyncPage
import java.net.HttpURLConnection
import java.net.URI
import java.util.UUID
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The Sync page in the real app, against a real Supabase on the machine the emulator runs on
 * (supabase/test/start.sh), with a second phone played by the same code. Only Google's own page is a stand-in.
 */
@RunWith(AndroidJUnit4::class)
class SyncPhoneTest {
    private val server = SyncServer("http://10.0.2.2:54321", "test")
    private val today get() = AppModel.today
    private val who = UUID.randomUUID().toString().take(8) + "@example.com"

    private class Other(server: SyncServer) : SyncShelf, SyncHost {
        var data = Defaults.newData()
        private val kept = HashMap<String, String>()
        override fun read(name: String) = kept[name]
        override fun write(name: String, text: String?) { if (text == null) kept.remove(name) else kept[name] = text }
        override fun edit(work: (AppData) -> Boolean, saved: () -> Unit) {
            val fresh = data.copyForChange()
            if (work(fresh)) data = fresh
            saved()
        }
        val keeper = SyncKeeper(server, this, this)
        fun change(edit: AppData.() -> Unit) { data = data.copyForChange().apply(edit) }
        fun water(day: String) = DayIndex(data).manualTotal(data.habit(HabitKind.water)!!.id, day)
    }

    /** What the browser does with the page. The stand-in for Google signs in whoever is hinted. */
    private fun browse(page: String): String {
        var url = "$page&login_hint=$who"
        while (url.startsWith("http:")) {
            val c = URI(url.replace("ts-idp:8080", "10.0.2.2:54322").replace("127.0.0.1:54321", "10.0.2.2:54321")).toURL().openConnection() as HttpURLConnection
            c.instanceFollowRedirects = false
            url = c.getHeaderField("Location") ?: error("${c.responseCode} at $url")
        }
        return url
    }

    private fun online(on: Boolean) {
        if (!on) shell("cmd connectivity airplane-mode enable")   // some versions go on over the mobile line otherwise
        else shell("cmd connectivity airplane-mode disable")
        shell("svc wifi ${if (on) "enable" else "disable"}")
        Device.waitFor("the line to be ${if (on) "up" else "down"}", 60) {
            try { SyncWeb.send("GET", server.url + "/auth/v1/health", emptyMap(), null).second == 200 } catch (e: java.io.IOException) { false } == on
        }
    }

    private fun water() = DayIndex(AppModel.data).manualTotal(AppModel.data.habit(HabitKind.water)!!.id, today)
    private fun type(code: String) {
        Device.find(By.desc("20 letters and numbers")).click()
        shell("input text $code")
    }
    private fun openSync() { onMain { Nav.pages.clear(); Nav.open(SyncPage()) }; ui.waitForIdle() }
    /** The page fits on this screen; on a smaller one it scrolls. */
    private fun scrollTo(what: BySelector): UiObject2 = ui.wait(Until.findObject(what), 3_000)
        ?: Device.find(By.scrollable(true)).scrollUntil(Direction.DOWN, Until.findObject(what)) ?: Device.find(what)

    @Before fun begin() {
        Device.begin()
        online(true)
        Syncing.use(context, server)
    }
    @After fun end() {
        shell("cmd connectivity airplane-mode disable")
        shell("svc wifi disable")
        shell("svc data disable")
        Syncing.use(context, SyncServer.main)
    }

    @Test fun signInSyncAndDelete() {
        Device.open()
        openSync()
        Device.picture("70-sync-off")
        Device.text("Continue with Google").click()
        assertTrue("The browser opens", ui.wait(Until.gone(By.pkg(context.packageName).depth(0)), 20_000))
        Device.picture("71-browser")
        Device.open()

        // The page comes back to the app by its address, as a browser does it.
        Syncing.signIn(context, "keycloak") { page ->
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(browse(page))).addCategory(Intent.CATEGORY_BROWSABLE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        Device.waitFor("signed in", 30) { Syncing.status.lastSync != null && !Syncing.busy }
        openSync()
        Device.text(who)
        Device.picture("72-sync-on")

        val other = Other(server)
        other.keeper.finishSignIn(browse(other.keeper.signInPage("keycloak")))
        other.change { logGlassOfWater(today, LogSource.app); addCustomHabit("Stretch", "star", HabitColor.green, InputType.tick, 1.0, "") }
        other.keeper.sync()
        Device.text("Sync now").click()
        Device.waitFor("the other phone's glass", 20) { water() == 250.0 }
        assertTrue(AppModel.data.habits.any { it.name == "Stretch" })

        // A tap here goes by itself.
        onMain { Nav.pages.clear() }
        Device.find(By.desc("Add a glass of water")).click()
        Device.waitFor("this phone's glass to arrive", 30) { other.keeper.sync(); other.water(today) == 500.0 }

        // Without a line the app carries on, and the taps go later.
        online(false)
        Device.find(By.desc("Add a glass of water")).click()
        Device.find(By.desc("Water, 3 of 8 glasses"))
        Syncing.now(); Syncing.finish()
        assertEquals(SyncKeeper.offline, Syncing.status.note)
        openSync()
        Device.picture("73-sync-offline")
        online(true)
        Syncing.now()
        Device.waitFor("the waiting glass to arrive", 30) { other.keeper.sync(); other.water(today) == 750.0 }

        // Medicines and Cycle: a code made here opens them there.
        other.change { medicines.save(Medicine(name = "Thyrox", times = listOf(TimeOfDay(8)), startDay = today)) }
        openSync()
        scrollTo(By.text("Sync medicines and Cycle")).click()
        Device.text("Your code", 20)
        Device.picture("74-code")
        assertEquals(SyncKeeper.Private.needsCode, other.keeper.turnOnPrivate())
        assertEquals(SyncKeeper.Private.on, other.keeper.turnOnPrivate(Syncing.status.code))
        Syncing.now()
        Device.waitFor("the medicine", 30) { AppModel.medicines.active.any { it.name == "Thyrox" } }
        // Its reminder rings only on the phone it was made on.
        assertTrue(AppModel.medicines.active.none { it.remind })

        openSync()
        scrollTo(By.text("Delete account")).click()
        Device.text("Delete the account?")
        Device.picture("75-delete")
        // The page's own row may still be in the list behind the question.
        ui.findObjects(By.text("Delete account")).maxBy { it.visibleCenter.x }.click()
        Device.waitFor("the account to be gone", 20) { Syncing.status.name == null }
        other.keeper.sync()
        assertNull(other.keeper.status.name)
        assertEquals(750.0, water(), 0.0)
        Device.picture("76-deleted")
    }

    @Test fun codeFromTheOtherPhone() {
        val other = Other(server)
        other.keeper.finishSignIn(browse(other.keeper.signInPage("keycloak")))
        other.change { cycle.enabled = true; cycle.startPeriod(today, today) }
        assertEquals(SyncKeeper.Private.on, other.keeper.turnOnPrivate())
        Device.open()
        Syncing.signIn(context, "keycloak") { page -> Syncing.cameBack(Uri.parse(browse(page))) }
        Device.waitFor("signed in", 30) { Syncing.status.lastSync != null && !Syncing.busy }
        openSync()
        scrollTo(By.text("Sync medicines and Cycle")).click()
        Device.text("Type the code", 20)
        type(SyncLock.newCode())
        Device.text("Done").click()
        Device.find(By.textStartsWith("That code doesn't open them"), 20)
        assertTrue(!AppModel.cycle.enabled)
        Device.picture("77-wrong-code")
        shell("input keyevent KEYCODE_MOVE_END " + "KEYCODE_DEL ".repeat(20))
        type(other.keeper.status.code!!.lowercase())
        Device.text("Done").click()
        Device.waitFor("Cycle to arrive", 30) { AppModel.cycle.enabled && AppModel.cycle.entry(today)?.flow != null }
        assertTrue(Syncing.status.includePrivate)
    }
}
