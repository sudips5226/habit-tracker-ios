package app.tinystride.core

import java.io.IOException
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import org.junit.Assume

/** A desktop Java's HttpURLConnection can't send PATCH, so the tests here use its newer client. The phone tests use [SyncWeb]. */
object DesktopWeb : SyncHttp {
    val client: HttpClient = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).build()   // follows no redirects
    override fun send(method: String, url: String, headers: Map<String, String>, body: ByteArray?): Pair<ByteArray, Int> {
        val r = HttpRequest.newBuilder(URI(url)).method(method, if (body == null) HttpRequest.BodyPublishers.noBody() else HttpRequest.BodyPublishers.ofByteArray(body))
        for ((k, v) in headers) r.header(k, v)
        return client.send(r.build(), HttpResponse.BodyHandlers.ofByteArray()).let { it.body() to it.statusCode() }
    }
}

/**
 * The same cases as SyncServerTests.swift, against a real Supabase running on this computer
 * (supabase/test/start.sh). Skipped where SYNC_TEST_SERVER isn't set.
 */
class SyncServerTest {
    private val day = "2026-12-31"

    /** Can lose the line or play a broken server. */
    private class Line : SyncHttp {
        var down = false
        var answer: Pair<String, Int>? = null
        override fun send(method: String, url: String, headers: Map<String, String>, body: ByteArray?): Pair<ByteArray, Int> {
            if (down) throw IOException("no line")
            answer?.let { return it.first.toByteArray() to it.second }
            return DesktopWeb.send(method, url, headers, body)
        }
    }

    private class Kept { @Volatile var session: SyncSession? = null; val changes = AtomicInteger() }

    private fun server(): SyncServer = System.getenv("SYNC_TEST_SERVER").let { Assume.assumeTrue("no local server", !it.isNullOrEmpty()); SyncServer(it, "test") }

    private fun client(kept: Kept = Kept(), session: SyncSession? = null, line: SyncHttp = DesktopWeb) =
        SyncClient(server(), session, line) { kept.session = it; kept.changes.incrementAndGet() }

    /** What the person's browser does with the sign-in page. The stand-in for Google signs in whoever is hinted. */
    internal fun browse(page: String, who: String): String {
        var url = "$page&login_hint=$who"
        while (url.startsWith("http:")) {
            val r = HttpRequest.newBuilder(URI(url.replace("ts-idp:8080", "127.0.0.1:54322"))).build()
            url = DesktopWeb.client.send(r, HttpResponse.BodyHandlers.discarding()).headers().firstValue("Location").get()
        }
        return url
    }
    private fun signedIn(who: String, kept: Kept = Kept(), line: SyncHttp = DesktopWeb): SyncClient = client(kept, line = line).also {
        val secret = SyncClient.newVerifier()
        it.finishSignIn(browse(it.signInPage("keycloak", secret), who), secret)
    }
    private fun someone() = UUID.randomUUID().toString().take(8) + "@example.com"
    private fun phone(device: Char, private: Boolean = false) = SyncTest.Phone(Defaults.newData(), device.toString().repeat(12), private = private)
    private fun fails(want: SyncProblem, what: () -> Unit) = assertEquals(want, assertFailsWith<SyncFailure> { what() }.problem)
    private fun thyrox() = Medicine(name = "Thyrox", times = emptyList(), startDay = "2026-12-30")

    @Test fun twoPhonesOneAccountAndAStranger() {
        val who = someone()
        val a = signedIn(who); val b = signedIn(who); val other = signedIn(someone())
        assertEquals(a.session!!.user, b.session!!.user)
        assertEquals(who, a.session!!.name)
        val lock = SyncLock.of(SyncLock.newCode(), a.session!!.user)
        val da = LockedDrive(a, lock); val db = LockedDrive(b, lock)
        val x = phone('a', true); val y = phone('b', true)
        x.sync(da); y.sync(db)
        x.data.medicines.medicines += thyrox()
        val water = x.data.habit(HabitKind.water)!!.id
        x.data.setNote(water, day, "मीठा \"quoted\" \\ 💧\u0000\u0007")
        x.glass(day); y.glass(day)
        repeat(2) { x.sync(da); y.sync(db) }
        assertEquals(500.0, x.water(day))
        assertEquals(500.0, y.water(day))
        assertEquals(listOf("Thyrox"), y.data.medicines.medicines.map { it.name })
        assertEquals(x.data.note(water, day), y.data.note(y.data.habit(HabitKind.water)!!.id, day))

        val rows = a.list()
        assertTrue(rows.any { "p-main" in it.name })
        for (f in rows) {
            val text = a.read(f.id).decodeToString()
            assertFalse("Thyrox" in text)
            assertEquals("_p-" in f.name, text.startsWith("locked1:"))
        }
        assertEquals(emptyList(), other.list())
        fails(SyncProblem.notFound) { other.read(rows[0].id) }
        fails(SyncProblem.notFound) { other.delete(rows[0].id) }
        fails(SyncProblem.notFound) { other.replace(rows[0].id, "{}".toByteArray()) }
    }

    @Test fun codeIsAskedForAndCheckedBeforeAnythingIsJoined() {
        val who = someone()
        val a = signedIn(who); val b = signedIn(who)
        val right = SyncLock.of(SyncLock.newCode(), a.session!!.user); val wrong = SyncLock.of(SyncLock.newCode(), a.session!!.user)
        assertEquals(LockedDrive.Copy.none, LockedDrive(b, null).check(null))
        val x = phone('a', true); val y = phone('b', true)
        x.data.medicines.medicines += thyrox()
        x.sync(LockedDrive(a, right))
        assertEquals(LockedDrive.Copy.none, LockedDrive(a, right).check(x.state.device))
        assertEquals(LockedDrive.Copy.locked, LockedDrive(b, null).check(y.state.device))
        assertEquals(LockedDrive.Copy.locked, LockedDrive(b, wrong).check(y.state.device))
        assertEquals(LockedDrive.Copy.opens, LockedDrive(b, right).check(y.state.device))
        fails(SyncProblem.wrongCode) { y.sync(LockedDrive(b, wrong)) }
        assertNull(y.state.link)
        // "I don't have the code": the locked copy goes, this phone starts one with a new code, the first phone's switch turns off.
        SyncEngine.deleteCopy(b, onlyPrivate = true)
        y.sync(LockedDrive(b, wrong))
        fails(SyncProblem.privateCopyDeleted) { x.sync(LockedDrive(a, right)) }
        x.state.forgetPrivate()
        x.sync(a)
        assertEquals(1, x.data.medicines.medicines.size)
        x.state.includePrivate = true
        repeat(2) { x.sync(LockedDrive(a, wrong)); y.sync(LockedDrive(b, wrong)) }
        assertEquals(listOf("Thyrox"), y.data.medicines.medicines.map { it.name })
    }

    @Test fun offlineAndPausedServerLoseNothing() {
        val line = Line(); val kept = Kept()
        val a = signedIn(someone(), kept, line)
        val x = phone('a')
        x.sync(a)
        x.glass(day)
        line.down = true
        fails(SyncProblem.unreachable) { x.sync(a) }
        line.down = false
        for (broken in listOf("<html>Project paused</html>" to 540, "" to 503, "{\"message\":\"no\"}" to 401, "{\"message\":\"no\"}" to 404, "<html>" to 200)) {
            line.answer = broken
            fails(SyncProblem.unreachable) { x.sync(a) }
            assertNotNull(kept.session, "${broken.second} must not sign out")
        }
        line.answer = null
        x.sync(a)
        val y = phone('b')
        y.sync(a)
        assertEquals(250.0, y.water(day))
    }

    @Test fun passIsRenewedOnceAndSurvivesARestart() {
        val kept = Kept()
        signedIn(someone(), kept).list()
        var old = kept.session!!
        val b = client(kept, SyncSession.decode(old.copy(expires = 5).encoded()))
        List(3) { thread { b.list() } }.forEach { it.join() }
        assertEquals(2, kept.changes.get(), "asked for one new pass, not three")
        assertNotEquals(old.refresh, kept.session!!.refresh)
        // A pass the server turns down is renewed once and tried again.
        old = kept.session!!
        client(kept, old.copy(access = old.access.dropLast(6) + "AAAAAA")).list()
        assertNotEquals(old.refresh, kept.session!!.refresh)
    }

    @Test fun signOutIsThisPhoneOnlyAndDeletingIsForEverybody() {
        val who = someone(); val kept = Kept(); val keptB = Kept()
        val a = signedIn(who, kept); val b = signedIn(who, keptB)
        val first = a.session!!.user
        val x = phone('a'); val y = phone('b')
        x.sync(a); y.sync(b)
        a.signOut()
        assertNull(kept.session)
        fails(SyncProblem.signedOut) { a.list() }
        assertEquals(setOf("aaaaaaaaaaaa", "bbbbbbbbbbbb"), b.list().map { SyncFile.parse(it.name)!!.device }.toSet())

        val a2 = signedIn(who); val x2 = signedIn(who, kept)
        a2.deleteAccount()
        fails(SyncProblem.copyDeleted) { y.sync(b) }
        fails(SyncProblem.signedOut) { x2.create("tinystride_main_cccccccccccc.json", "{}".toByteArray()) }
        assertNull(kept.session)
        fails(SyncProblem.signedOut) { client(keptB, keptB.session!!.copy(expires = 0)).list() }
        assertNull(keptB.session)
        val again = signedIn(who)
        assertNotEquals(first, again.session!!.user)
        assertEquals(emptyList(), again.list())
    }

    @Test fun cancelledOrForgedSignIn() {
        val c = client()
        fails(SyncProblem.notSignedIn) { c.finishSignIn("app.tinystride://signed-in?error=access_denied", "x") }
        val back = browse(c.signInPage("keycloak", SyncClient.newVerifier()), someone())
        fails(SyncProblem.notSignedIn) { c.finishSignIn(back, SyncClient.newVerifier()) }
    }

    @Test fun longHistoryComesInPages() {
        val a = signedIn(someone())
        (0 until 520).toList().parallelStream().forEach { a.create("tinystride_%d-%02d_aaaaaaaaaaaa.json".format(2000 + it / 12, it % 12 + 1), "{}".toByteArray()) }
        val all = a.list()
        assertEquals(520, all.map { it.id }.toSet().size)
        assertEquals(10, all[0].day?.length)
    }
}

class SyncLockTest {
    @Serializable private class Case(val code: String, val user: String, val name: String, val clear: String, val locked: String)

    @Test fun opensWhatTheIPhoneLocked() {
        val text = javaClass.getResourceAsStream("/sync-lock.json")!!.readBytes().decodeToString()
        for (c in Codec.json.decodeFromString(ListSerializer(Case.serializer()), text)) {
            assertEquals(c.clear, SyncLock.of(c.code, c.user)!!.open(c.locked.toByteArray(), c.name).decodeToString())
        }
    }

    @Test fun onlyTheRightCodeAccountAndFileOpenIt() {
        val code = SyncLock.newCode(); val lock = SyncLock.of(code, "u")!!
        val closed = lock.seal("Thyrox".toByteArray(), "a")
        assertFalse(closed.contentEquals(lock.seal("Thyrox".toByteArray(), "a")))
        assertEquals("Thyrox", lock.open(closed, "a").decodeToString())
        for (wrong in listOf<() -> Unit>({ lock.open(closed, "b") }, { SyncLock.of(code, "v")!!.open(closed, "a") }, { SyncLock.of(SyncLock.newCode(), "u")!!.open(closed, "a") },
            { lock.open("{}".toByteArray(), "a") }, { lock.open(closed.copyOf(closed.size - 4), "a") }, { lock.open("locked1:!".toByteArray(), "a") }))
            assertEquals(SyncProblem.wrongCode, assertFailsWith<SyncFailure> { wrong() }.problem)
    }

    @Test fun codeIsForgivingToType() {
        assertEquals("7KQ2M4XW9PC0DE5TART1", SyncLock.of("7kq2m-4xw9p cOde5 tarti", "u")?.code)
        assertNull(SyncLock.of("7KQ2M 4XW9P", "u"))
        assertNull(SyncLock.of("7KQ2M 4XW9P C0DE5 TARTU", "u"))
        assertEquals("7KQ2M 4XW9P C0DE5 TART1", SyncLock.pretty("7KQ2M4XW9PC0DE5TART1"))
        assertEquals(20, SyncLock.newCode().length)
    }
}
