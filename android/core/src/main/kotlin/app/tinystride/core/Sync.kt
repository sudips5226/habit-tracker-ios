package app.tinystride.core

import java.time.Instant
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// Keeping one person's phones in step.
//
// Each phone keeps a record of everything it syncs (SyncRecord) and writes it to files of its
// own in the person's Google Drive. No phone ever writes another phone's file, so two phones
// can never overwrite each other. A phone reads the other files and joins them into its own
// record. Joining gives the same result in any order and any number of times.
//
// The app itself knows nothing of this: SyncView compares the saved data with the record to
// find what changed here, so every existing screen, widget and notification is covered.
//
// This is a twin of Packages/HabitCore/Sources/HabitCore/Sync.swift. The key names and joining
// rules must stay the same in both; the shared stories in SyncScenario prove it.

/** Any JSON value. */
@Serializable(with = SyncValueSerializer::class)
sealed interface SyncValue {
    data object Null : SyncValue
    data class Bool(val value: Boolean) : SyncValue
    data class Num(val value: Double) : SyncValue
    data class Str(val value: String) : SyncValue
    data class Arr(val value: List<SyncValue>) : SyncValue
    data class Obj(val value: Map<String, SyncValue>) : SyncValue

    val text: String? get() = (this as? Str)?.value
    val double: Double? get() = (this as? Num)?.value
    val int: Int? get() = double?.takeIf { it == Math.rint(it) && Math.abs(it) < 1e9 }?.toInt()
    val flag: Boolean? get() = (this as? Bool)?.value
    val items: List<SyncValue>? get() = (this as? Arr)?.value
    operator fun get(key: String): SyncValue? = (this as? Obj)?.value?.get(key)

    /** Text that is the same on both phones, used only to pick one of two values with the same stamp. */
    val plain: String
        get() = when (this) {
            Null -> "null"
            is Bool -> value.toString()
            is Num -> json().toString()
            is Str -> "\"$value\""
            is Arr -> value.joinToString(",", "[", "]") { it.plain }
            is Obj -> value.keys.sorted().joinToString(",", "{", "}") { "$it:${value.getValue(it).plain}" }
        }

    fun json(): JsonElement = when (this) {
        Null -> JsonNull
        is Bool -> JsonPrimitive(value)
        is Num -> if (value == Math.rint(value) && Math.abs(value) < 1e15) JsonPrimitive(value.toLong()) else JsonPrimitive(value)
        is Str -> JsonPrimitive(value)
        is Arr -> JsonArray(value.map { it.json() })
        is Obj -> JsonObject(value.toSortedMap().mapValues { it.value.json() })
    }

    companion object {
        fun of(e: JsonElement): SyncValue = when (e) {
            JsonNull -> Null
            is JsonPrimitive -> when {
                e.isString -> Str(e.content)
                e.content == "true" || e.content == "false" -> Bool(e.content == "true")
                else -> Num(e.content.toDouble())
            }
            is JsonArray -> Arr(e.map { of(it) })
            is JsonObject -> Obj(e.mapValues { of(it.value) })
        }
    }
}

object SyncValueSerializer : KSerializer<SyncValue> {
    override val descriptor: SerialDescriptor = JsonElement.serializer().descriptor
    override fun serialize(encoder: Encoder, value: SyncValue) = (encoder as JsonEncoder).encodeJsonElement(value.json())
    override fun deserialize(decoder: Decoder): SyncValue = SyncValue.of((decoder as JsonDecoder).decodeJsonElement())
}

/**
 * Stamps that sort in the order things happened, even when the phones' clocks differ: a stamp
 * is always later than every stamp this phone has seen.
 */
@Serializable
data class SyncClock(var ms: Long = 0, var count: Int = 0) {
    fun next(now: Instant, device: String): String {
        val t = now.toEpochMilli()
        if (t > ms) { ms = t; count = 0 } else count += 1
        return stamp(ms, count, device)
    }

    fun see(stamp: String) {
        val parts = stamp.split("-")
        if (parts.size != 3) return
        val t = parts[0].toLongOrNull() ?: return
        val n = parts[1].toIntOrNull() ?: return
        if (t > ms) { ms = t; count = n } else if (t == ms) count = maxOf(count, n)
    }

    companion object {
        fun stamp(ms: Long, count: Int, device: String) = "${ms.toString().padStart(15, '0')}-${count.toString().padStart(6, '0')}-$device"

        /** The stamp for a value nobody chose (a fresh install's goal): any chosen value beats it. */
        fun unchosen(device: String) = stamp(0, 0, device)
        fun isUnchosen(stamp: String) = stamp.startsWith("000000000000000-")
    }
}

/**
 * Something that is there or isn't: a log entry, a habit, a note. [n] counts up by one each time
 * it's added or removed, so odd is there and even is removed, and the higher count wins. That
 * needs no clock: what a phone removes stays removed, also if the other phone's clock is wrong.
 */
@Serializable
data class SyncItem(val n: Int = 1, val v: SyncValue? = null) {
    val isThere: Boolean get() = n % 2 == 1
}

/** One setting or answer, where the newest choice wins: a goal, a habit's name, a dose's mark. */
@Serializable
data class SyncField(val t: String, val v: SyncValue)

/**
 * The keys, "p/" being what syncs only with the medicines and Cycle switch on:
 *
 *     h/HABIT, h/HABIT/field      a habit of the person's own, and any habit's settings
 *     s/field                     the glass size and water unit
 *     l/DAY/ID                    one log entry
 *     n/DAY/HABIT/ID              one note
 *     p/m/ID, p/m/ID/field        a medicine and its settings
 *     p/x/DAY/MEDICINE/MINUTES    a dose's mark
 *     p/c/field                   cycle settings
 *     p/y/DAY/field               one cycle day's flow, symptoms, test and temperature
 *     p/z/DAY/ID                  a cycle day's note
 *
 * HABIT is steps, exercise, water or sleep, or the id of the person's own habit.
 */
@Serializable
class SyncRecord(val items: MutableMap<String, SyncItem> = HashMap(), val fields: MutableMap<String, SyncField> = HashMap()) {
    /** Joins another phone's record into this one. True when it brought something new. */
    fun join(other: SyncRecord): Boolean {
        var changed = false
        for ((k, theirs) in other.items) {
            val mine = items[k]
            if (mine == null || theirs.n > mine.n || (theirs.n == mine.n && theirs != mine && (theirs.v?.plain ?: "") > (mine.v?.plain ?: ""))) {
                items[k] = theirs
                changed = true
            }
        }
        for ((k, theirs) in other.fields) {
            val mine = fields[k]
            if (mine == null || theirs.t > mine.t || (theirs.t == mine.t && theirs != mine && theirs.v.plain > mine.v.plain)) {
                fields[k] = theirs
                changed = true
            }
        }
        return changed
    }

    internal fun add(key: String, value: SyncValue? = null) {
        val old = items[key]
        if (old == null) items[key] = SyncItem(1, value)
        else if (!old.isThere) items[key] = SyncItem(old.n + 1, value)
    }

    internal fun remove(key: String) {
        val old = items[key] ?: return
        if (old.isThere) items[key] = SyncItem(old.n + 1)
    }

    fun copy() = SyncRecord(HashMap(items), HashMap(fields))
    override fun equals(other: Any?) = other is SyncRecord && other.items == items && other.fields == fields
    override fun hashCode() = items.hashCode() * 31 + fields.hashCode()
}

/** The record is split into small files, one per month of history, so a tick sends a small file. */
class SyncFile(val device: String, val part: String, val record: SyncRecord) {
    enum class Problem { notASyncFile, newerVersion }
    class Failure(val problem: Problem) : Exception(problem.name)

    /** Always the same text for the same record, so an unchanged file is noticed. */
    fun encoded(): ByteArray = JsonObject(linkedMapOf(
        "device" to JsonPrimitive(device),
        "format" to JsonPrimitive(format),
        "part" to JsonPrimitive(part),
        "record" to JsonObject(linkedMapOf(
            "fields" to JsonObject(record.fields.toSortedMap().mapValues { (_, f) -> JsonObject(linkedMapOf("t" to JsonPrimitive(f.t), "v" to f.v.json())) }),
            "items" to JsonObject(record.items.toSortedMap().mapValues { (_, i) ->
                JsonObject(if (i.v == null) mapOf("n" to JsonPrimitive(i.n)) else linkedMapOf("n" to JsonPrimitive(i.n), "v" to i.v.json()))
            }),
        )),
        "version" to JsonPrimitive(currentVersion),
    )).toString().toByteArray()

    companion object {
        const val format = "app.tinystride.sync"
        /** Raised only for a change that older versions of the app would get wrong. */
        const val currentVersion = 1

        fun read(raw: ByteArray): SyncFile {
            try {
                val root = Json.parseToJsonElement(raw.decodeToString()) as? JsonObject ?: throw Failure(Problem.notASyncFile)
                if ((root["format"] as? JsonPrimitive)?.content != format) throw Failure(Problem.notASyncFile)
                val version = (root["version"] as? JsonPrimitive)?.content?.toIntOrNull() ?: throw Failure(Problem.notASyncFile)
                if (version > currentVersion) throw Failure(Problem.newerVersion)
                return SyncFile((root.getValue("device") as JsonPrimitive).content, (root.getValue("part") as JsonPrimitive).content,
                    Codec.json.decodeFromJsonElement(SyncRecord.serializer(), root.getValue("record")))
            } catch (e: IllegalArgumentException) {   // SerializationException is one
                throw Failure(Problem.notASyncFile)
            } catch (e: NoSuchElementException) {
                throw Failure(Problem.notASyncFile)
            } catch (e: ClassCastException) {
                throw Failure(Problem.notASyncFile)
            }
        }

        /** "main", "2026-12", and for medicines and Cycle "p-main", "p-2026-12". */
        fun part(key: String): String {
            val pieces = key.split("/")
            val month = pieces.firstOrNull(::isDay)?.take(7) ?: "main"
            return if (pieces[0] == "p") "p-$month" else month
        }

        private fun isDay(s: String) = s.length == 10 && s.indices.all { if (it == 4 || it == 7) s[it] == '-' else s[it] in '0'..'9' }

        fun isPrivate(part: String) = part.startsWith("p-")

        /** "tinystride_p-2026-12_3f9a….json" */
        fun name(part: String, device: String) = "tinystride_${part}_$device.json"

        data class Name(val part: String, val device: String)

        /** The part and device in a file name, or null for a file that isn't one of these. */
        fun parse(name: String): Name? {
            if (!name.endsWith(".json")) return null
            val p = name.dropLast(5).split("_")
            return if (p.size == 3 && p[0] == "tinystride" && p[1].isNotEmpty() && p[2].isNotEmpty()) Name(p[1], p[2]) else null
        }

        /** The record cut into its files, by part. */
        internal fun split(record: SyncRecord, includePrivate: Boolean): Map<String, SyncRecord> {
            val out = sortedMapOf("main" to SyncRecord())
            for ((k, i) in record.items) out.getOrPut(part(k)) { SyncRecord() }.items[k] = i
            for ((k, f) in record.fields) out.getOrPut(part(k)) { SyncRecord() }.fields[k] = f
            return if (includePrivate) out else out.filterKeys { !isPrivate(it) }
        }
    }
}

/** A short fingerprint of a text, the same on both phones (FNV-1a, 64 bit). */
internal fun syncHash(bytes: ByteArray): String {
    var h = 0xcbf29ce484222325uL
    for (b in bytes) h = (h xor b.toUByte().toULong()) * 0x100000001b3uL
    return h.toString(16).padStart(16, '0')
}
