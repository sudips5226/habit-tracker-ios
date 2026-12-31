package app.tinystride.core

import java.time.Instant

/** Where a phone keeps its sign-in, its code and what it remembers of the last sync. Never part of a backup. */
interface SyncShelf {
    fun read(name: String): String?
    /** Null removes it. */
    fun write(name: String, text: String?)
}

/** The app's saved data, as sync needs it. */
interface SyncHost {
    /**
     * Runs [work] on the newest data in one go, saves it when [work] says it changed, and calls
     * [saved] once that's in the file (also when nothing changed, after what was saved before).
     */
    fun edit(work: (AppData) -> Boolean, saved: () -> Unit)
}

/**
 * Everything the Sync page and the app do with syncing. Calls that use the internet block and
 * have to come one after another, from one thread; [beforeRestore] may come from any.
 * A twin of SyncKeeper.swift.
 */
class SyncKeeper(
    server: SyncServer,
    private val shelf: SyncShelf,
    private val host: SyncHost,
    http: SyncHttp = SyncWeb,
    private val now: () -> Instant = Instant::now,
    private val changed: (Status) -> Unit = {},
) {
    /** What the Sync page shows. */
    data class Status(
        /** Null when nobody is signed in. */
        val name: String? = null,
        val includePrivate: Boolean = false,
        val code: String? = null,
        val lastSync: Instant? = null,
        val note: String? = null,
        /** The note says why something stopped. It stays, also after a restart, until the person has dealt with it. */
        val stopped: Boolean = false,
    )

    enum class Private { on, needsCode, wrongCode }

    private val gate = Any()
    private var state: SyncState? = shelf.read("state")?.let { try { SyncState.decode(it) } catch (e: IllegalArgumentException) { null } }
    private var code: String? = shelf.read("code")
    private val client = SyncClient(server, shelf.read("session")?.let { try { SyncSession.decode(it) } catch (e: IllegalArgumentException) { null } }, http) {
        shelf.write("session", it?.encoded())
    }

    @Volatile var status = Status()
        private set

    init { show(null) }

    private fun show(passing: String?) {
        val s = synchronized(gate) { state }
        val why = shelf.read("stopped")
        val note = why ?: passing
        status = client.session.let { if (it == null) Status(note = note, stopped = why != null) else Status(it.name, s?.includePrivate ?: false, code, s?.lastSync, note, why != null) }
        changed(status)
    }

    /** Remembers why something stopped, or forgets it. */
    private fun why(text: String?) {
        shelf.write("stopped", text)
        show(null)
    }

    /** The person has read why something stopped. */
    fun dismiss() = why(null)

    // Signing in and out

    /** The page to open in the browser. Remembered, since Android may close the app while that's in front. */
    fun signInPage(provider: String = "google"): String {
        val secret = SyncClient.newVerifier()
        why(null)
        shelf.write("signin", secret)
        return client.signInPage(provider, secret)
    }

    /** Takes the address the page came back to, then syncs. */
    fun finishSignIn(answer: String) {
        val secret = shelf.read("signin") ?: return   // not asked for by this app
        shelf.write("signin", null)
        try {
            client.finishSignIn(answer, secret)
        } catch (e: SyncFailure) {
            return show(if (e.problem == SyncProblem.unreachable) offline else "You're not signed in. Nothing has changed on this phone.")
        }
        start()
    }

    private fun start() {
        val user = client.session!!
        synchronized(gate) {
            // The same account as last time carries on where it was. Another one starts afresh.
            if (state?.account != user.user) {
                state = SyncState(user.user, user.name)
                keepCode(null)
                shelf.write("state", state!!.encoded())
            }
        }
        sync()
    }

    /** This phone only. What's on it stays, and so does the synced copy. */
    fun signOut() {
        client.signOut()
        why(null)
    }

    /** Removes the account and the synced copy for good. What's on the phones stays. True when it's done. */
    fun deleteAccount(): Boolean {
        try {
            client.deleteAccount()
        } catch (e: SyncFailure) {
            if (e.problem == SyncProblem.signedOut) why("You've been signed out, so the account isn't deleted yet. Sign in once more to delete it.")
            else show("The account isn't deleted yet. $offline")
            return false
        }
        forgetAll()
        show("The account and its synced copy are deleted. Everything is still on this phone.")
        return true
    }

    private fun forgetAll() {
        synchronized(gate) { state = null }
        shelf.write("state", null)
        keepCode(null)
    }

    private fun keepCode(new: String?) {
        code = new
        shelf.write("code", new)
    }

    // Syncing

    /** Brings in what's new and sends what changed here. Does nothing when nobody is signed in. */
    fun sync() {
        val user = client.session?.user ?: return
        try {
            val drive = LockedDrive(client, code?.let { SyncLock.of(it, user) })
            val before = synchronized(gate) { (state ?: SyncState(user, client.session!!.name).also { state = it }).copyForChange() }
            val incoming = SyncEngine.fetch(before, drive)
            host.edit({ data -> synchronized(gate) { state?.let { SyncEngine.join(incoming, it, data, now()) } ?: false } }, {})
            val sending = synchronized(gate) { state!!.copyForChange() }
            var sent = false
            try {
                SyncEngine.send(sending, drive) { s -> sent = true; synchronized(gate) { state?.sent = s.sent } }
            } finally {
                // After the data, never before it: a record that knows of a tap the file doesn't have would read as an undo.
                if (sent || before.link == null || !incoming.isEmpty) saveState()
            }
            SyncEngine.tidy(sending, incoming, drive, now())
            show(null)
        } catch (e: SyncFailure) {
            stopped(e.problem)
        }
    }

    private fun saveState() {
        val text = synchronized(gate) { state?.encoded() }
        host.edit({ false }, { if (text != null) shelf.write("state", text) })
    }

    private fun stopped(problem: SyncProblem) = when (problem) {
        SyncProblem.copyDeleted -> {
            client.signOut()
            forgetAll()
            why("Syncing stopped because the synced copy was deleted. Everything is still on this phone. Sign in to start again.")
        }
        SyncProblem.privateCopyDeleted -> {
            stopPrivate()
            why("Medicines and Cycle stopped syncing because that was turned off on another phone. They're still on this phone.")
        }
        SyncProblem.wrongCode -> {
            stopPrivate()
            why("Medicines and Cycle stopped syncing because another phone locked them with a new code. Turn the switch on again and type that code.")
        }
        SyncProblem.signedOut, SyncProblem.notSignedIn -> why("Sign in again to keep syncing. Everything is still on this phone.")
        SyncProblem.newerVersion -> show("Your other phone has a newer Tinystride. Update it here to keep syncing.")
        SyncProblem.full -> show("There's no room left for the synced copy. Everything is still on this phone.")
        SyncProblem.unreachable, SyncProblem.notFound -> show(offline)
    }

    private fun stopPrivate() {
        synchronized(gate) { state?.forgetPrivate() }
        keepCode(null)
        saveState()
    }

    /**
     * A backup is about to replace [data]. What was logged since the last sync goes into the record
     * first, so the restore can't make it look as if it never happened.
     */
    fun beforeRestore(data: AppData) {
        synchronized(gate) { state?.let { if (it.link != null) SyncEngine.join(SyncEngine.Incoming(), it, data, now()) } }
    }

    // Medicines and Cycle

    /**
     * Turns them on. The first phone gets a new code to show; on the next one the person types it,
     * so without [typed] this may answer that it's needed.
     */
    fun turnOnPrivate(typed: String? = null): Private {
        val user = client.session?.user ?: return Private.needsCode
        val lock = (typed ?: code)?.let { SyncLock.of(it, user) }
        if (typed != null && lock == null) return Private.wrongCode
        try {
            when (LockedDrive(client, lock).check(synchronized(gate) { state?.device })) {
                LockedDrive.Copy.locked -> return if (typed == null) Private.needsCode else Private.wrongCode
                LockedDrive.Copy.opens, LockedDrive.Copy.none -> keepCode(lock?.code ?: SyncLock.newCode())
            }
        } catch (e: SyncFailure) {
            stopped(e.problem)
            throw e
        }
        synchronized(gate) { state?.includePrivate = true }
        why(null)
        sync()
        return Private.on
    }

    /** For someone who no longer has the code: the locked copy goes, and this phone starts one with a new code. */
    fun startPrivateOver() {
        if (!deletePrivate()) return
        turnOnPrivate()
    }

    /** Stops syncing them on every phone and removes the locked copy. Each phone keeps what it has. */
    fun turnOffPrivate() {
        if (deletePrivate()) sync()
    }

    private fun deletePrivate(): Boolean {
        try {
            SyncEngine.deleteCopy(client, onlyPrivate = true)
        } catch (e: SyncFailure) {
            stopped(e.problem)
            return false
        }
        stopPrivate()
        return true
    }

    companion object {
        const val offline = "Couldn't reach the sync server. Everything is safe on this phone, and it will try again by itself."
    }
}
