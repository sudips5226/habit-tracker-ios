package app.tinystride.core

import java.time.Instant
import java.util.UUID
import kotlinx.serialization.Serializable

/**
 * One of the files the phones keep on the sync server: a row of its own there. [md5] is a
 * fingerprint that changes whenever the contents do, [day] the day it was last sent, by the server's clock.
 */
data class SyncRemoteFile(val id: String, val name: String, val md5: String, val day: String? = null)

/** The few things sync needs from the server. [SyncClient] is the real one; tests also use a folder. Calls block. */
interface SyncDrive {
    fun list(): List<SyncRemoteFile>
    fun read(id: String): ByteArray
    fun create(name: String, data: ByteArray): SyncRemoteFile
    fun replace(id: String, data: ByteArray): SyncRemoteFile
    fun delete(id: String)
}

enum class SyncProblem {
    /** The synced copy was deleted on another phone. */
    copyDeleted,
    /** Only medicines and Cycle were, by turning their switch off on another phone. */
    privateCopyDeleted,
    /** Another phone runs a newer version of the app that this one can't read. */
    newerVersion,
    /** The file isn't there (any more). */
    notFound,
    /** No internet, or the server is down or paused. Nothing is lost; the next sync carries on. */
    unreachable,
    /** The sign-in ran out or the account was deleted: the person has to sign in again. */
    signedOut,
    /** The sign-in didn't go through. */
    notSignedIn,
    /** The account has no room left on the server. */
    full,
    /** Medicines and Cycle there were locked with another code. */
    wrongCode,
}

class SyncFailure(val problem: SyncProblem) : Exception(problem.name)

/**
 * What this phone remembers about syncing, in a file of its own next to the saved data.
 * It never goes into a backup and never leaves the phone as such.
 */
@Serializable
data class SyncState(
    /** The account's id at the server, and the name to show. */
    val account: String,
    val accountName: String,
    /** This phone's name in file names and stamps. Random; says nothing about the phone. */
    var device: String = newDevice(),
    /** The same text as in [AppData.syncLink] once the saved data and the record belong together. */
    var link: String? = null,
    /** The "medicines and Cycle" switch, and whether those have been joined yet. */
    var includePrivate: Boolean = false,
    var privateLinked: Boolean = false,
    val clock: SyncClock = SyncClock(),
    var record: SyncRecord = SyncRecord(),
    /** Files already joined, by id, with their fingerprint. */
    var seen: Map<String, String> = emptyMap(),
    /** This phone's own files, by part. */
    var sent: Map<String, Sent> = emptyMap(),
    var lastSync: Date? = null,
) {
    /** [hash] is the fingerprint of what was sent, so an unchanged file isn't sent again. */
    @Serializable
    data class Sent(val id: String, val hash: String, val md5: String)

    /** Nothing in the copy is shared with this one. */
    fun copyForChange() = copy(clock = clock.copy(), record = record.copy())

    /**
     * Medicines and Cycle stop syncing. What's on the phone stays; the record forgets them, so
     * turning the switch on again joins both phones afresh.
     */
    fun forgetPrivate() {
        includePrivate = false
        privateLinked = false
        record = SyncRecord(record.items.filterKeysTo { !it.startsWith("p/") }, record.fields.filterKeysTo { !it.startsWith("p/") })
        sent = sent.filterKeys { !SyncFile.isPrivate(it) }
    }

    private fun <V> Map<String, V>.filterKeysTo(keep: (String) -> Boolean): MutableMap<String, V> = filterTo(HashMap()) { keep(it.key) }

    fun encoded(): String = Codec.json.encodeToString(serializer(), this)

    companion object {
        fun newDevice(): String = UUID.randomUUID().toString().replace("-", "").take(12)
        fun decode(text: String): SyncState = Codec.json.decodeFromString(serializer(), text)
    }
}

/**
 * One sync is: [fetch] what's new, [join] it with the saved data in one go, [send] what changed.
 * Nothing is lost if it stops half way: the next sync carries on. A twin of SyncEngine.swift.
 */
object SyncEngine {
    class Incoming(
        internal val files: List<Pair<SyncRemoteFile, SyncFile>> = emptyList(),
        internal val listed: List<SyncRemoteFile> = emptyList(),
        /** Ids of files that can't be read. They're left alone and tried again when they change. */
        val damaged: List<String> = emptyList(),
    ) {
        val isEmpty get() = files.isEmpty()
    }

    fun fetch(state: SyncState, drive: SyncDrive): Incoming {
        val listed = drive.list().filter { SyncFile.parse(it.name) != null }

        // This phone's files are gone: someone chose to delete the synced copy. Putting it back would undo that.
        for (private in listOf(false, true)) {
            val mine = state.sent.filterKeys { SyncFile.isPrivate(it) == private }.values.map { it.id }.sorted()
            if (mine.isEmpty() || (private && !state.includePrivate) || listed.any { it.id in mine }) continue
            try {
                drive.read(mine.first())   // it's there after all; the list was behind
            } catch (e: SyncFailure) {
                if (e.problem != SyncProblem.notFound) throw e
                for (f in listed) {
                    val name = SyncFile.parse(f.name)!!
                    if (name.device == state.device && (!private || SyncFile.isPrivate(name.part))) try { drive.delete(f.id) } catch (e: SyncFailure) { }
                }
                throw SyncFailure(if (private) SyncProblem.privateCopyDeleted else SyncProblem.copyDeleted)
            }
        }

        val files = mutableListOf<Pair<SyncRemoteFile, SyncFile>>()
        val damaged = mutableListOf<String>()
        // Medicines and Cycle this phone's code doesn't open.
        val locked = mutableListOf<String>()
        for (f in listed.sortedWith(compareBy({ it.name }, { it.id }))) {
            val name = SyncFile.parse(f.name)!!
            if (!state.includePrivate && SyncFile.isPrivate(name.part)) continue
            if (state.seen[f.id] == f.md5 || state.sent[name.part]?.let { it.id == f.id && it.md5 == f.md5 } == true) continue
            try {
                files += f to SyncFile.read(drive.read(f.id))
            } catch (e: SyncFile.Failure) {
                if (e.problem == SyncFile.Problem.newerVersion) throw SyncFailure(SyncProblem.newerVersion)
                damaged += f.id
            } catch (e: SyncFailure) {
                when (e.problem) {
                    SyncProblem.notFound -> {}   // replaced or deleted a moment ago
                    SyncProblem.wrongCode -> if (name.device != state.device) locked += f.id   // its own old ones are about to be sent again
                    else -> throw e
                }
            }
        }
        // Another phone's opens, so the code is right and these are some old phone's.
        val opens = listed.any { f ->
            val name = SyncFile.parse(f.name)!!
            SyncFile.isPrivate(name.part) && name.device != state.device && (f.id in state.seen || files.any { it.first.id == f.id })
        }
        if (locked.isNotEmpty() && !opens) throw SyncFailure(SyncProblem.wrongCode)
        damaged += locked
        return Incoming(files, listed, damaged)
    }

    /**
     * Joins what came in with the newest saved data. Quick, and touches no network, so the app
     * can do it in one step and nothing tapped meanwhile is missed. True when [data] has to be
     * written. Write [data] first and [state] after it, never the other way round.
     */
    fun join(incoming: Incoming, state: SyncState, data: AppData, now: Instant = Instant.now()): Boolean {
        val linked = state.link != null && data.syncLink == state.link
        val wasPrivate = linked && state.privateLinked

        if (linked) SyncJoin.take(data, state.record, SyncJoin.Mode.following, state.includePrivate && wasPrivate, state.clock, state.device, now)

        var news = false
        for ((remote, file) in incoming.files) {
            for (f in file.record.fields.values) state.clock.see(f.t)
            val changed = state.record.join(file.record)
            news = news || changed
            state.seen += remote.id to remote.md5
            val name = SyncFile.parse(remote.name) ?: continue
            if (name.device != state.device) continue
            if (changed) {
                // Another phone is using this phone's name, which happens when one was copied from
                // the other. From now on this one has its own.
                state.device = SyncState.newDevice()
                state.sent = emptyMap()
            } else state.sent += name.part to SyncState.Sent(remote.id, "", remote.md5)
        }
        val ids = incoming.listed.map { it.id }.toSet()
        state.seen = state.seen.filterKeys { it in ids }

        val firstPrivate = state.includePrivate && !wasPrivate
        if (!linked) {
            val mode = if (data.syncLink == SyncView.restored) SyncJoin.Mode.restored else SyncJoin.Mode.first
            SyncJoin.take(data, state.record, mode, state.includePrivate, state.clock, state.device, now, isNew = state.link == null)
            state.link = newId()
            data.syncLink = state.link
        } else if (firstPrivate) {
            SyncJoin.take(data, state.record, SyncJoin.Mode.first, true, state.clock, state.device, now, onlyPrivate = true)
        }
        state.privateLinked = state.includePrivate
        state.lastSync = now
        if (!news && linked && !firstPrivate) return false
        SyncJoin.bring(state.record, data, state.includePrivate)
        return true
    }

    /**
     * Sends this phone's files that changed. [saved] is called after each, so a sync that stops
     * half way doesn't send the same file twice.
     */
    fun send(state: SyncState, drive: SyncDrive, saved: (SyncState) -> Unit = {}) {
        for ((part, record) in SyncFile.split(state.record, state.includePrivate)) {
            val bytes = SyncFile(state.device, part, record).encoded()
            val hash = syncHash(bytes)
            val old = state.sent[part]
            if (old?.hash == hash) continue
            val remote = if (old == null) drive.create(SyncFile.name(part, state.device), bytes) else try {
                drive.replace(old.id, bytes)
            } catch (e: SyncFailure) {
                // Deleted since the list was read.
                if (e.problem == SyncProblem.notFound) throw SyncFailure(if (SyncFile.isPrivate(part)) SyncProblem.privateCopyDeleted else SyncProblem.copyDeleted)
                throw e
            }
            state.sent += part to SyncState.Sent(remote.id, hash, remote.md5)
            saved(state)
        }
    }

    /**
     * Removes files of phones that haven't sent anything for half a year, such as one that was sold
     * or had the app deleted. This phone has joined them, so its own files hold all they held.
     * Only after [send], so that's true on the server too.
     */
    fun tidy(state: SyncState, incoming: Incoming, drive: SyncDrive, now: Instant = Instant.now()) {
        val limit = DayKey.adding(-180, DayKey.key(now))
        val last = incoming.listed.groupBy({ SyncFile.parse(it.name)!!.device }, { it.day ?: "9999" }).mapValues { it.value.max() }
        for (f in incoming.listed) {
            val name = SyncFile.parse(f.name)!!
            if (name.device == state.device || last.getValue(name.device) >= limit || state.seen[f.id] != f.md5) continue
            if (!state.includePrivate && SyncFile.isPrivate(name.part)) continue
            try { drive.delete(f.id) } catch (e: SyncFailure) { if (e.problem != SyncProblem.notFound) throw e }
        }
    }

    /**
     * Removes the synced copy: every phone's files, or only the medicines and Cycle ones.
     * What's on the phones stays.
     */
    fun deleteCopy(drive: SyncDrive, onlyPrivate: Boolean = false) {
        for (f in drive.list()) {
            val name = SyncFile.parse(f.name) ?: continue
            if (onlyPrivate && !SyncFile.isPrivate(name.part)) continue
            try { drive.delete(f.id) } catch (e: SyncFailure) { if (e.problem != SyncProblem.notFound) throw e }
        }
    }
}
