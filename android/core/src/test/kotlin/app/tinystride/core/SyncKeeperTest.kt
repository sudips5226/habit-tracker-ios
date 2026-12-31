package app.tinystride.core

import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.junit.Assume

/** The Sync page's buttons, on phones that share the local Supabase. The same cases as SyncKeeperTests.swift. */
class SyncKeeperTest {
    private val day = DayKey.key(java.time.Instant.now())

    /** One phone: the app's data, what it keeps about syncing, and a line that can be cut. */
    private class App(var data: AppData = Defaults.newData()) : SyncShelf, SyncHost {
        val kept = HashMap<String, String>()
        var down = false
        var file = data
        override fun read(name: String) = kept[name]
        override fun write(name: String, text: String?) { if (text == null) kept.remove(name) else kept[name] = text }
        override fun edit(work: (AppData) -> Boolean, saved: () -> Unit) {
            val fresh = data.copyForChange()
            if (work(fresh)) { data = fresh; file = fresh }
            saved()
        }
        private val http = SyncHttp { m, u, h, b -> if (down) throw java.io.IOException() else DesktopWeb.send(m, u, h, b) }
        var keeper = open()
        private fun open() = SyncKeeper(SyncServer(server(), "test"), this, this, http)
        /** The app is closed and opened again. */
        fun restart() { data = Codec.decode(Codec.encode(file)); keeper = open() }
        fun signIn(who: String) = apply { keeper.finishSignIn(browse(keeper.signInPage("keycloak"), who)) }
        fun tap(day: String) { data = data.copyForChange().apply { logGlassOfWater(day, LogSource.app) }; file = data }
        fun water(day: String) = DayIndex(data).manualTotal(data.habit(HabitKind.water)!!.id, day)
        fun addMedicine(name: String) { data = data.copyForChange().apply { medicines.medicines += Medicine(name = name, times = emptyList(), startDay = "2026-12-30") } }
        val medicines get() = data.medicines.medicines.map { it.name }.toSet()
    }

    private companion object {
        fun server(): String = System.getenv("SYNC_TEST_SERVER").let { Assume.assumeTrue("no local server", !it.isNullOrEmpty()); it }
        fun browse(page: String, who: String) = SyncServerTest().browse(page, who)
    }
    private fun someone() = UUID.randomUUID().toString().take(8) + "@example.com"

    @Test fun everydaySync() {
        val who = someone()
        val x = App().signIn(who); val y = App().signIn(who)
        assertEquals(who, x.keeper.status.name)
        assertNotNull(x.keeper.status.lastSync)
        x.tap(day); y.tap(day)
        x.keeper.sync(); y.keeper.sync(); x.keeper.sync()
        assertEquals(500.0, x.water(day)); assertEquals(500.0, y.water(day))
        // Offline, closed and opened: taps wait, then join.
        x.down = true
        x.tap(day)
        x.keeper.sync()
        assertEquals(SyncKeeper.offline, x.keeper.status.note)
        assertEquals(who, x.keeper.status.name)
        x.restart()
        x.tap(day)
        x.down = false
        x.keeper.sync(); y.keeper.sync()
        assertNull(x.keeper.status.note)
        assertEquals(1000.0, y.water(day))
        // Nothing about medicines goes anywhere until the switch is on.
        x.addMedicine("Thyrox"); x.keeper.sync(); y.keeper.sync()
        assertEquals(emptySet(), y.medicines)
    }

    @Test fun nobodySignedInNeverUsesTheInternet() {
        val x = App().also { it.down = true }
        x.tap(day); x.keeper.sync(); x.keeper.beforeRestore(x.data)
        assertEquals(SyncKeeper.Status(), x.keeper.status)
        assertTrue(x.kept.isEmpty())
        x.keeper.finishSignIn("app.tinystride://signed-in?code=from-somewhere-else")
        assertEquals(SyncKeeper.Status(), x.keeper.status)
    }

    @Test fun medicinesWithACode() {
        val who = someone()
        val x = App().signIn(who); val y = App().signIn(who)
        x.addMedicine("Thyrox"); y.addMedicine("Shelcal")
        assertEquals(SyncKeeper.Private.on, x.keeper.turnOnPrivate())
        val code = x.keeper.status.code!!
        assertTrue(x.keeper.status.includePrivate)
        assertEquals(SyncKeeper.Private.needsCode, y.keeper.turnOnPrivate())
        assertEquals(SyncKeeper.Private.wrongCode, y.keeper.turnOnPrivate("abc"))
        assertEquals(SyncKeeper.Private.wrongCode, y.keeper.turnOnPrivate(SyncLock.newCode()))
        assertFalse(y.keeper.status.includePrivate)
        assertNull(y.keeper.status.code)
        assertEquals(SyncKeeper.Private.on, y.keeper.turnOnPrivate(SyncLock.pretty(code).lowercase()))
        x.keeper.sync()
        assertEquals(setOf("Thyrox", "Shelcal"), x.medicines); assertEquals(x.medicines, y.medicines)
        // Still on after the app is opened again.
        y.restart()
        y.addMedicine("Dolo"); y.keeper.sync(); x.keeper.sync()
        assertEquals(3, x.medicines.size)

        // Off on one phone: gone from the server, the other phone is told, both keep theirs.
        y.keeper.turnOffPrivate()
        assertFalse(y.keeper.status.includePrivate)
        x.keeper.sync()
        assertFalse(x.keeper.status.includePrivate)
        assertTrue("turned off on another phone" in x.keeper.status.note!!)
        assertEquals(3, x.medicines.size); assertEquals(3, y.medicines.size)
        x.restart(); x.keeper.sync()
        assertTrue(x.keeper.status.stopped, "stays until it's been read")
        x.keeper.dismiss(); x.keeper.sync()
        assertNull(x.keeper.status.note)
        // On again: a new code, and no doubles.
        assertEquals(SyncKeeper.Private.on, x.keeper.turnOnPrivate())
        assertNotEquals(code, x.keeper.status.code)
        assertEquals(SyncKeeper.Private.on, y.keeper.turnOnPrivate(x.keeper.status.code))
        x.keeper.sync()
        assertEquals(3, x.data.medicines.medicines.size); assertEquals(3, y.data.medicines.medicines.size)
    }

    @Test fun codeLost() {
        val who = someone()
        val x = App().signIn(who); val y = App().signIn(who)
        x.addMedicine("Thyrox")
        x.keeper.turnOnPrivate()
        assertEquals(SyncKeeper.Private.needsCode, y.keeper.turnOnPrivate())
        y.keeper.startPrivateOver()
        assertTrue(y.keeper.status.includePrivate)
        x.keeper.sync()
        assertFalse(x.keeper.status.includePrivate)
        assertEquals(SyncKeeper.Private.on, x.keeper.turnOnPrivate(y.keeper.status.code))
        y.keeper.sync()
        assertEquals(setOf("Thyrox"), y.medicines)
    }

    @Test fun switchOffWithNoLineStaysOn() {
        val x = App().signIn(someone())
        x.keeper.turnOnPrivate()
        x.down = true
        x.keeper.turnOffPrivate()
        assertTrue(x.keeper.status.includePrivate, "nothing says it's off while the copy is still there")
        assertEquals(SyncKeeper.offline, x.keeper.status.note)
        assertFalse(x.keeper.deleteAccount())
        assertNotNull(x.keeper.status.name)
    }

    @Test fun signOutAndBackIn() {
        val who = someone()
        val x = App().signIn(who); val y = App().signIn(who)
        x.tap(day); x.keeper.sync(); y.keeper.sync()
        x.keeper.signOut()
        assertNull(x.keeper.status.name)
        x.tap(day)
        y.data = y.data.copyForChange().apply { undoLast(habit(HabitKind.water)!!.id, day) }
        y.keeper.sync(); x.keeper.sync()
        assertEquals(500.0, x.water(day))
        x.restart()
        x.signIn(who); y.keeper.sync()
        assertEquals(250.0, x.water(day)); assertEquals(250.0, y.water(day))
        // Another account: this phone's own things go there too, nothing is mixed up.
        x.keeper.signOut()
        x.signIn(someone()); x.keeper.sync()
        assertEquals(250.0, x.water(day))
    }

    @Test fun deleteAccountOnOnePhone() {
        val who = someone()
        val x = App().signIn(who); val y = App().signIn(who)
        x.tap(day); x.keeper.sync(); y.keeper.sync()
        assertTrue(x.keeper.deleteAccount())
        assertNull(x.keeper.status.name)
        assertEquals(emptySet(), x.kept.keys.toSet())
        y.keeper.sync()
        assertNull(y.keeper.status.name)
        assertTrue(y.keeper.status.stopped)
        assertEquals(setOf("stopped"), y.kept.keys.toSet())
        assertEquals(250.0, x.water(day)); assertEquals(250.0, y.water(day))
        x.signIn(who); y.signIn(who); x.keeper.sync()
        assertEquals(250.0, x.water(day)); assertEquals(250.0, y.water(day))
    }

    @Test fun restoreKeepsWhatWasntSentYet() {
        val who = someone()
        val x = App().signIn(who); val y = App().signIn(who)
        val backup = Backup.make(x.data)
        x.tap(day)
        // As AppModel.restore does it.
        x.keeper.beforeRestore(x.data)
        x.data = Backup.restore(Backup.read(backup), x.data); x.file = x.data
        x.keeper.sync(); y.keeper.sync()
        assertEquals(x.water(day), y.water(day))
        assertEquals(250.0, y.water(day))
    }
}
