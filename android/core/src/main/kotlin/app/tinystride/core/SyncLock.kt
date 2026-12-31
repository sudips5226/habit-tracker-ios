package app.tinystride.core

import java.security.GeneralSecurityException
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Locks medicines and Cycle on the phone before they're sent, so the server holds text nobody can
 * read without the code: not Supabase, and not whoever runs the app. The first phone makes the
 * code, the person types it on the second. A twin of SyncLock.swift; the shared test file
 * `sync-lock.json` keeps both the same.
 */
class SyncLock private constructor(
    /** As stored: 20 letters and digits, no spaces. */
    val code: String,
    user: String,
) {
    /** HKDF with SHA-256, one block of 32 bytes. */
    private val key = SecretKeySpec(hmac(hmac("app.tinystride.sync".toByteArray(), code.toByteArray()), user.toByteArray() + 1), "AES")

    /** The file's name is sealed in too, so one file can't be passed off as another. */
    fun seal(data: ByteArray, name: String): ByteArray {
        val nonce = ByteArray(12).also(SecureRandom()::nextBytes)
        return (mark + Base64.getEncoder().encodeToString(nonce + cipher(Cipher.ENCRYPT_MODE, nonce, name).doFinal(data))).toByteArray()
    }

    fun open(data: ByteArray, name: String): ByteArray {
        try {
            val text = data.decodeToString()
            if (!text.startsWith(mark)) throw SyncFailure(SyncProblem.wrongCode)
            val raw = Base64.getDecoder().decode(text.removePrefix(mark))
            if (raw.size < 28) throw SyncFailure(SyncProblem.wrongCode)
            return cipher(Cipher.DECRYPT_MODE, raw.copyOf(12), name).doFinal(raw, 12, raw.size - 12)
        } catch (e: GeneralSecurityException) {
            throw SyncFailure(SyncProblem.wrongCode)
        } catch (e: IllegalArgumentException) {
            throw SyncFailure(SyncProblem.wrongCode)
        }
    }

    private fun cipher(mode: Int, nonce: ByteArray, name: String) =
        Cipher.getInstance("AES/GCM/NoPadding").apply { init(mode, key, GCMParameterSpec(128, nonce)); updateAAD(name.toByteArray()) }

    companion object {
        /** Easy to read out and type: no I, L, O or U. 20 of them is 100 random bits. */
        const val letters = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
        const val length = 20
        private const val mark = "locked1:"

        /** Null when the text can't be a code. Small letters, spaces and dashes are fine. */
        fun of(text: String, user: String): SyncLock? {
            val code = text.uppercase(java.util.Locale.ROOT).filterNot { it == '-' || it.isWhitespace() }
                .map { when (it) { 'O' -> '0'; 'I', 'L' -> '1'; else -> it } }.joinToString("")
            return if (code.length == length && code.all { it in letters }) SyncLock(code, user) else null
        }

        fun newCode(): String = SecureRandom().let { r -> String(CharArray(length) { letters[r.nextInt(letters.length)] }) }

        /** "7KQ2M 4XW9P …", for showing. */
        fun pretty(code: String): String = code.chunked(5).joinToString(" ")

        private fun hmac(key: ByteArray, data: ByteArray): ByteArray =
            Mac.getInstance("HmacSHA256").run { init(SecretKeySpec(key, "HmacSHA256")); doFinal(data) }
    }
}

/** The server, with medicines and Cycle locked on the way out and opened on the way in. */
class LockedDrive(private val drive: SyncDrive, private val lock: SyncLock?) : SyncDrive {
    enum class Copy { none, opens, locked }

    /** Whether other phones already keep medicines and Cycle there, and if this code opens them. */
    fun check(device: String?): Copy {
        var found = Copy.none
        for (f in drive.list()) {
            if (!isLocked(f.name) || SyncFile.parse(f.name)?.device == device) continue
            found = Copy.locked
            if (lock == null) return found
            try {
                read(f.id)
                return Copy.opens
            } catch (e: SyncFailure) {
                if (e.problem != SyncProblem.wrongCode && e.problem != SyncProblem.notFound) throw e
            }
        }
        return found
    }

    private fun isLocked(name: String) = SyncFile.parse(name)?.let { SyncFile.isPrivate(it.part) } ?: false

    override fun list() = drive.list()
    override fun delete(id: String) = drive.delete(id)

    /** On the server a file's id is its name. */
    override fun read(id: String): ByteArray {
        val data = drive.read(id)
        return if (isLocked(id)) (lock ?: throw SyncFailure(SyncProblem.wrongCode)).open(data, id) else data
    }

    override fun create(name: String, data: ByteArray) = drive.create(name, closed(name, data))
    override fun replace(id: String, data: ByteArray) = drive.replace(id, closed(id, data))

    /** Never sends medicines or Cycle unlocked. */
    private fun closed(name: String, data: ByteArray): ByteArray =
        if (isLocked(name)) (lock ?: throw SyncFailure(SyncProblem.wrongCode)).seal(data, name) else data
}
