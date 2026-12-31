package app.tinystride.core

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.time.Instant
import java.util.Base64
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject

/**
 * The app's Supabase project. The key is the publishable one, made to be seen by anyone: what a
 * person can reach is decided by the database (supabase/setup.sql), not by this key. A secret or
 * service key must never be put here.
 */
data class SyncServer(val url: String, val key: String) {
    companion object {
        val main = SyncServer("https://pkysvchjkppluyhifpyv.supabase.co", "sb_publishable_dYFVguGMcG71pvUTDug8qQ_frXJxgpj")
        /** Where the sign-in page comes back to. */
        const val scheme = "app.tinystride"
        const val comeBack = "app.tinystride://signed-in"
    }
}

/** A signed-in account. Kept in a file of its own on the phone, never in the saved data or a backup. */
@Serializable
data class SyncSession(
    /** The account's id at the server. The same on every phone. */
    val user: String,
    /** What to show: the address, or "Apple account" when the person chose to hide theirs. */
    val name: String,
    val access: String,
    val refresh: String,
    /** Seconds since 1970. */
    val expires: Long,
) {
    fun encoded(): String = Codec.json.encodeToString(serializer(), this)

    companion object {
        fun decode(text: String): SyncSession = Codec.json.decodeFromString(serializer(), text)
    }
}

/** Sends one request and gives back the answer and its status. Throws IOException when there's no line. */
fun interface SyncHttp {
    fun send(method: String, url: String, headers: Map<String, String>, body: ByteArray?): Pair<ByteArray, Int>
}

/** The one the app uses. (PATCH works in Android's version of this class, not in a desktop Java's.) */
object SyncWeb : SyncHttp {
    override fun send(method: String, url: String, headers: Map<String, String>, body: ByteArray?): Pair<ByteArray, Int> {
        val c = URI(url).toURL().openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 20_000
            c.readTimeout = 20_000
            c.useCaches = false
            c.instanceFollowRedirects = false
            for ((k, v) in headers) c.setRequestProperty(k, v)
            if (body != null) {
                c.doOutput = true
                c.setFixedLengthStreamingMode(body.size)
                c.outputStream.use { it.write(body) }
            }
            val status = c.responseCode
            return ((if (status >= 400) c.errorStream else c.inputStream)?.use { it.readBytes() } ?: ByteArray(0)) to status
        } finally {
            c.disconnect()
        }
    }
}

/**
 * Signs in and out, and keeps this phone's rows on the server. Nothing here runs unless the person
 * signs in, and the app never waits for it. Calls block. A twin of SyncServer.swift.
 *
 * [keep] is called with every new session, and null when the account is gone, before anything else
 * is done with it.
 */
class SyncClient(
    private val server: SyncServer,
    session: SyncSession? = null,
    private val http: SyncHttp = SyncWeb,
    private val keep: (SyncSession?) -> Unit = {},
) : SyncDrive {
    @Volatile var session: SyncSession? = session
        private set
    private val renewing = Any()

    // Signing in

    /** The page to open in the person's browser. */
    fun signInPage(provider: String = "google", verifier: String): String = server.url + "/auth/v1/authorize?" + listOf(
        "provider" to provider,
        "redirect_to" to SyncServer.comeBack,
        "code_challenge" to base64Url(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray())),
        "code_challenge_method" to "s256",
        "prompt" to "select_account",
    ).joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }

    /** Finishes with the address the page came back to. */
    fun finishSignIn(answer: String, verifier: String): SyncSession {
        val code = answer.substringAfter('?', "").substringBefore('#').split('&').firstOrNull { it.startsWith("code=") }
            ?.let { URLDecoder.decode(it.removePrefix("code="), "UTF-8") } ?: throw SyncFailure(SyncProblem.notSignedIn)
        val (data, status) = ask("POST", "auth/v1/token?grant_type=pkce", json("auth_code" to code, "code_verifier" to verifier), null)
        val new = if (status == 200) readSession(data) else null
        if (new == null) throw SyncFailure(if (status >= 500 || status == 429) SyncProblem.unreachable else SyncProblem.notSignedIn)
        set(new)
        return new
    }

    /** Only this phone is signed out. The server is told if it can be reached; the phone forgets either way. */
    fun signOut() {
        val old = session
        set(null)
        if (old != null) try { ask("POST", "auth/v1/logout?scope=local", null, old.access) } catch (e: SyncFailure) { }
    }

    /** Removes the account and everything it kept on the server, for good. */
    fun deleteAccount() {
        rest("POST", "rpc/delete_my_account", "{}".toByteArray())
        set(null)
    }

    private fun set(new: SyncSession?) = synchronized(this) {
        session = new
        keep(new)
    }

    @Serializable
    private class Answer(val access_token: String, val refresh_token: String, val expires_in: Double, val user: User)
    @Serializable
    private class User(val id: String, val email: String? = null)

    private fun readSession(data: ByteArray): SyncSession? {
        val a = read(Answer.serializer(), data) ?: return null
        val email = a.user.email.orEmpty()
        return SyncSession(a.user.id, if (email.isEmpty() || email.endsWith("@privaterelay.appleid.com")) "Apple account" else email,
            a.access_token, a.refresh_token, Instant.now().epochSecond + a.expires_in.toLong())
    }

    /** The pass for the next request, renewed when it's about to run out or was turned down. */
    private fun pass(refused: String? = null): String {
        fun good(): String? {
            val s = session ?: throw SyncFailure(SyncProblem.signedOut)
            return s.access.takeIf { it != refused && s.expires > Instant.now().epochSecond + 60 }
        }
        good()?.let { return it }
        synchronized(renewing) {
            good()?.let { return it }   // someone else just did
            val old = session ?: throw SyncFailure(SyncProblem.signedOut)
            val (data, status) = ask("POST", "auth/v1/token?grant_type=refresh_token", json("refresh_token" to old.refresh), null)
            val new = if (status == 200) readSession(data) else null
            if (new != null) synchronized(this) {
                // Signed out while this was on its way: stay signed out.
                if (session?.user != old.user) throw SyncFailure(SyncProblem.signedOut)
                set(new.copy(name = old.name))
                return new.access
            }
            // Only the sign-in service's own "no" ends the sign-in. A paused or broken server never does.
            val code = problem(data, "error_code")
            if (status in 400..499 && status != 429 && code != null && code != "over_request_rate_limit") {
                set(null)
                throw SyncFailure(SyncProblem.signedOut)
            }
            throw SyncFailure(SyncProblem.unreachable)
        }
    }

    // The rows

    @Serializable
    private class Row(val device: String, val part: String, val hash: String? = null, val body: String? = null, val updated_at: String? = null) {
        // Only the day matters, and the server's clock writes it first.
        val file get() = SyncFile.name(part, device).let { SyncRemoteFile(it, it, hash ?: "", updated_at?.take(10)) }
    }

    override fun list(): List<SyncRemoteFile> {
        val all = mutableListOf<SyncRemoteFile>()
        while (true) {   // the server answers with at most 1000 rows at a time
            val page = rows("GET", "sync_files?select=device,part,hash,updated_at&order=device,part&limit=500&offset=${all.size}")
            all += page.map { it.file }
            if (page.size < 500) return all
        }
    }

    override fun read(id: String): ByteArray =
        rows("GET", "sync_files?select=device,part,body&${at(id)}").firstOrNull()?.body?.toByteArray() ?: throw SyncFailure(SyncProblem.notFound)

    override fun create(name: String, data: ByteArray): SyncRemoteFile {
        val n = SyncFile.parse(name) ?: throw SyncFailure(SyncProblem.notFound)
        val row = json("device" to n.device, "part" to n.part, "hash" to syncHash(data), "body" to data.decodeToString())
        return rows("POST", "sync_files?select=device,part,hash", row, "resolution=merge-duplicates,return=representation").firstOrNull()?.file
            ?: throw SyncFailure(SyncProblem.unreachable)
    }

    override fun replace(id: String, data: ByteArray): SyncRemoteFile =
        rows("PATCH", "sync_files?select=device,part,hash&${at(id)}", json("hash" to syncHash(data), "body" to data.decodeToString()), "return=representation")
            .firstOrNull()?.file ?: throw SyncFailure(SyncProblem.notFound)

    override fun delete(id: String) {
        if (rows("DELETE", "sync_files?select=device,part&${at(id)}", prefer = "return=representation").isEmpty()) throw SyncFailure(SyncProblem.notFound)
    }

    private fun at(id: String): String {
        val n = SyncFile.parse(id) ?: throw SyncFailure(SyncProblem.notFound)
        return "device=eq.${n.device}&part=eq.${n.part}"
    }

    private fun rows(method: String, path: String, body: ByteArray? = null, prefer: String? = null): List<Row> =
        read(ListSerializer(Row.serializer()), rest(method, path, body, prefer)) ?: throw SyncFailure(SyncProblem.unreachable)

    /** Signed in, and with one more try when the pass was turned down. */
    private fun rest(method: String, path: String, body: ByteArray? = null, prefer: String? = null): ByteArray {
        val pass = pass()
        var (data, status) = ask(method, "rest/v1/$path", body, pass, prefer)
        if (status == 401) ask(method, "rest/v1/$path", body, pass(refused = pass), prefer).let { data = it.first; status = it.second }
        if (status in 200..299) return data
        when (problem(data, "code")) {
            "53100" -> throw SyncFailure(SyncProblem.full)
            "23503" -> {   // the account was deleted from another phone
                set(null)
                throw SyncFailure(SyncProblem.signedOut)
            }
            else -> throw SyncFailure(SyncProblem.unreachable)
        }
    }

    private fun ask(method: String, path: String, body: ByteArray?, token: String?, prefer: String? = null): Pair<ByteArray, Int> {
        val headers = buildMap {
            put("apikey", server.key)
            if (token != null) put("Authorization", "Bearer $token")
            if (prefer != null) put("Prefer", prefer)
            if (body != null) put("Content-Type", "application/json")
        }
        return try { http.send(method, "${server.url}/$path", headers, body) } catch (e: IOException) { throw SyncFailure(SyncProblem.unreachable) }
    }

    companion object {
        /** A secret made for one sign-in, so a page or app that catches the answer can't use it. */
        fun newVerifier(): String = base64Url(ByteArray(32).also(SecureRandom()::nextBytes))

        private fun base64Url(b: ByteArray) = Base64.getUrlEncoder().withoutPadding().encodeToString(b)
        private fun json(vararg f: Pair<String, String>) = JsonObject(f.associate { (k, v) -> k to JsonPrimitive(v) }).toString().toByteArray()
        private fun <T> read(s: kotlinx.serialization.KSerializer<T>, data: ByteArray): T? =
            try { Codec.json.decodeFromString(s, data.decodeToString()) } catch (e: IllegalArgumentException) { null }
        private fun problem(data: ByteArray, key: String): String? = try {
            (Codec.json.parseToJsonElement(data.decodeToString()).jsonObject[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
        } catch (e: IllegalArgumentException) { null }
    }
}
