package app.tinystride.phone

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.annotation.VisibleForTesting
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.tinystride.AppModel
import app.tinystride.core.AppData
import app.tinystride.core.SyncFailure
import app.tinystride.core.SyncKeeper
import app.tinystride.core.SyncServer
import app.tinystride.core.SyncShelf
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Keeps this phone in step with the person's other phone, if they signed in on the Sync page.
 * Nothing here runs, and nothing uses the internet, until then. One thread does it all, so
 * the screens never wait for it.
 */
object Syncing {
    private lateinit var shelf: Shelf
    private lateinit var keeper: SyncKeeper
    private val line = Executors.newSingleThreadExecutor()
    private var waiting: Job? = null

    var status by mutableStateOf(SyncKeeper.Status())
        private set
    /** While something the person asked for is on its way. */
    var busy by mutableStateOf(false)
        private set

    fun start(context: Context, server: SyncServer = SyncServer.main) {
        shelf = Shelf(File(context.noBackupFilesDir, "sync"))
        keeper = SyncKeeper(server, shelf, AppModel, changed = { status = it })
    }

    @VisibleForTesting fun use(context: Context, server: SyncServer) = line.submit { shelf = Shelf(File(context.noBackupFilesDir, "sync")); shelf.clear(); start(context, server) }.get()!!

    /** For pictures of the page. */
    @VisibleForTesting fun pretend(sample: SyncKeeper.Status) { status = sample }

    val isOn: Boolean get() = status.name != null

    /** A moment after the last of several quick changes. */
    fun soon(wait: Long = 3_000) {
        if (!isOn || AppModel.isDemo) return
        waiting?.cancel()
        waiting = AppModel.scope.launch { delay(wait); line.execute { keeper.sync() } }
    }

    /** Now, for the background refresh and for leaving the app. */
    fun now() { if (isOn && !AppModel.isDemo) line.execute { keeper.sync() } }

    /** Waits for what's under way, for a worker whose process may be stopped next. */
    fun finish(seconds: Long = 60) { try { line.submit {}.get(seconds, TimeUnit.SECONDS) } catch (e: java.util.concurrent.TimeoutException) { } }

    private fun <T> ask(work: () -> T, done: (T) -> Unit = {}) {
        if (AppModel.isDemo || busy) return
        busy = true
        line.execute {
            val answer = try { work() } catch (e: SyncFailure) { null } finally { busy = false }   // the page shows the keeper's note
            if (answer != null) done(answer)
        }
    }

    fun syncNow() = ask({ keeper.sync() })
    fun signOut() = ask({ keeper.signOut() })
    fun deleteAccount() = ask({ keeper.deleteAccount() })
    fun turnOnPrivate(typed: String? = null, done: (SyncKeeper.Private) -> Unit) = ask({ keeper.turnOnPrivate(typed) }, done)
    fun startPrivateOver() = ask({ keeper.startPrivateOver() })
    fun turnOffPrivate() = ask({ keeper.turnOffPrivate() })
    fun dismiss() = ask({ keeper.dismiss() })
    fun beforeRestore(data: AppData) = keeper.beforeRestore(data)

    /** Opens the sign-in page in the phone's own browser, where the person is often signed in already. */
    fun signIn(context: Context, provider: String = "google", open: (String) -> Unit = { page ->
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(page)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: ActivityNotFoundException) {
            app.tinystride.ui.Nav.message = app.tinystride.ui.Nav.Message("No browser found", "Signing in opens a web page, so this phone needs a browser such as Chrome.")
        }
    }) = ask({ keeper.signInPage(provider) }, open)

    /** The browser came back. True when [uri] was for this. */
    fun cameBack(uri: Uri): Boolean {
        if (uri.scheme != SyncServer.scheme) return false
        busy = false
        ask({ keeper.finishSignIn(uri.toString()) })
        return true
    }

    /** Small files in a folder that Android never backs up or moves to another phone. */
    private class Shelf(private val folder: File) : SyncShelf {
        override fun read(name: String): String? = File(folder, name).let { if (it.exists()) it.readText() else null }
        override fun write(name: String, text: String?) {
            val file = File(folder, name)
            if (text == null) { file.delete(); return }
            folder.mkdirs()
            val new = File(folder, "$name.new")
            new.writeText(text)
            new.renameTo(file)
        }
        fun clear() { folder.deleteRecursively() }
    }
}
