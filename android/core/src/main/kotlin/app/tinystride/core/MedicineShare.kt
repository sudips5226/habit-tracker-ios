package app.tinystride.core

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.intOrNull

/**
 * A file of medicines to send to someone, for example on WhatsApp, in the iPhone app's
 * format (.tinystride). It holds doses, times and course, and no history, stock or notes.
 * Opening one is treated as untrusted input: it's checked and limited, and nothing is saved
 * until the person checks each medicine.
 */
object MedicineShare {
    const val format = "tinystride.medicines"
    const val version = 1
    const val fileExtension = "tinystride"
    const val maxBytes = 256 * 1024
    const val maxMedicines = 50

    @Serializable
    private data class Entry(
        val name: String, val times: List<TimeOfDay>, val weekdays: List<Int>, val perDose: Double, val unit: String,
        /** Kept so a course ends on the same day on both phones. */
        val startDay: String,
        val courseDays: Int? = null, val followUpMinutes: Int, val expiry: String,
    )

    @Serializable
    private data class Saved(val format: String, val version: Int, val created: Date, val medicines: List<Entry>)

    enum class Problem(val message: String) {
        damaged("This file couldn't be read. It may be damaged, or it isn't a Tinystride medicine file. Ask for it to be sent again."),
        newerVersion("This file was made by a newer version of Tinystride. Update the app, then open it again."),
        empty("This file has no medicines in it."),
        tooBig("This file is too big to be a Tinystride medicine file."),
    }

    class Failure(val problem: Problem) : Exception(problem.message)

    fun make(medicines: List<Medicine>, now: Instant = Instant.now()): String {
        val entries = medicines.take(maxMedicines).map {
            Entry(it.name, it.times, it.weekdays.sorted(), it.perDose, it.unit, it.startDay, it.courseDays,
                it.followUpMinutes, it.expiry)
        }
        return Codec.pretty.encodeToString(Saved.serializer(), Saved(format, version, now, entries))
    }

    /** "Medicines from Priya.tinystride", or without the name. */
    fun fileName(sender: String): String {
        val clean = sender.filter { it.isLetterOrDigit() || it == ' ' }.take(30).trim()
        return if (clean.isEmpty()) "Medicines.$fileExtension" else "Medicines from $clean.$fileExtension"
    }

    /** Reads a file into medicines that aren't saved yet. Every value is checked and kept within limits. */
    fun read(bytes: ByteArray, today: String): List<Medicine> {
        if (bytes.size > maxBytes) throw Failure(Problem.tooBig)
        val root = try {
            Codec.json.parseToJsonElement(bytes.decodeToString()) as? JsonObject
        } catch (e: IllegalArgumentException) { null }
        if ((root?.get("format") as? JsonPrimitive)?.content != format) throw Failure(Problem.damaged)
        val fileVersion = (root["version"] as? JsonPrimitive)?.intOrNull ?: throw Failure(Problem.damaged)
        if (fileVersion > version) throw Failure(Problem.newerVersion)
        val saved = try {
            Codec.json.decodeFromJsonElement(Saved.serializer(), root)
        } catch (e: IllegalArgumentException) {
            throw Failure(Problem.damaged)
        } catch (e: java.time.DateTimeException) {
            throw Failure(Problem.damaged)
        }
        val out = saved.medicines.take(maxMedicines).mapNotNull { clean(it, today) }
        if (out.isEmpty()) throw Failure(Problem.empty)
        return out
    }

    private fun clean(e: Entry, today: String): Medicine? {
        val name = cut(visible(e.name).trim(), 80)
        if (name.isEmpty()) return null
        val times = e.times.filter { it.hour in 0..23 && it.minute in 0..59 }.distinct().sorted().take(12)
        val weekdays = e.weekdays.filter { it in 1..7 }.toSet()
        val unit = cut(visible(e.unit).trim(), 20)
        var m = Medicine(name = name, times = times, weekdays = weekdays.ifEmpty { allWeekdays }, startDay = today,
            perDose = if (e.perDose.isFinite() && e.perDose > 0 && e.perDose <= 100) e.perDose else 1.0,
            unit = unit.ifEmpty { "tablets" },
            followUpMinutes = if (e.followUpMinutes in Medicine.followUpChoices) e.followUpMinutes else Medicine.defaultFollowUp,
            created = Instant.now())
        if (e.courseDays != null && e.courseDays in 1..365 && e.startDay.length == 10 && DayKey.date(e.startDay) != null) {
            // A course keeps its own dates, so it ends on the same day on both phones.
            // One that has already ended starts from today instead.
            m = m.copy(courseDays = e.courseDays, startDay = e.startDay)
            if (m.isFinished(today)) m = m.copy(startDay = today)
        }
        val expiry = e.expiry.filter { it.isDigit() || it == '/' }
        return m.copy(expiry = if (expiry.length <= 7) expiry else "")
    }

    private fun cut(text: String, length: Int): String =
        if (text.codePointCount(0, text.length) <= length) text else text.substring(0, text.offsetByCodePoints(0, length))

    /** Drops line breaks, control characters and characters that show nothing but can hide or reorder text. */
    private fun visible(text: String): String = buildString {
        text.codePoints().forEach { c ->
            val hidden = Character.isISOControl(c) || c == 0x2028 || c == 0x2029 || Character.getType(c) == Character.FORMAT.toInt() ||
                c == 0x34F || c in 0x115F..0x1160 || c in 0x17B4..0x17B5 || c in 0x180B..0x180F || c == 0x3164 ||
                c in 0xFE00..0xFE0F || c == 0xFFA0 || c in 0xE0000..0xE0FFF
            if (!hidden) appendCodePoint(c)
        }
    }

    /** The person's own medicine with the same name, if any, so the review can say so. */
    fun existing(m: Medicine, data: MedicineData): Medicine? {
        fun key(s: String) = s.lowercase().filterNot { it.isWhitespace() }
        return data.active.firstOrNull { key(it.name) == key(m.name) }
    }
}
