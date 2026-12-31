package app.tinystride.core

import java.time.Instant
import java.time.ZoneId
import java.time.Duration
import kotlin.math.floor
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonTransformingSerializer
import kotlinx.serialization.json.contentOrNull

// The app records what the person enters and when they mark a dose. It gives no dose
// advice, never works out a dose, and never suggests taking a missed dose later or
// doubling up. Everything stays on this phone.

@Serializable
data class Medicine(
    val id: String = newId(),
    /** The name as the person wants it, strength included if they typed one ("Dolo 650"). */
    val name: String,
    /** Dose times, earliest first. */
    val times: List<TimeOfDay> = emptyList(),
    /** 1 = Sunday … 7 = Saturday. */
    val weekdays: Set<Int> = allWeekdays,
    /** First day it's planned, "yyyy-MM-dd". */
    val startDay: String,
    /** How many come out of the stock for one dose, such as 1 tablet. */
    val perDose: Double = 1.0,
    /** One of [MedicineUnit.choices], or what the person typed under Other. */
    val unit: String = "tablets",
    /** How many are left; null when the stock isn't tracked. */
    val stock: Double? = null,
    /** Warn when about this many days are left. */
    val warnDaysLeft: Int = 5,
    val remind: Boolean = true,
    /** Show "Medicine" instead of the name anywhere outside the app's own screens. */
    val hideName: Boolean = false,
    /** Minutes after a dose time before it's flagged and a follow-up reminder is sent. */
    val followUpMinutes: Int = defaultFollowUp,
    val archived: Boolean = false,
    val created: Date = Instant.EPOCH,
    /** "MM/YYYY", or empty. Shown only; nothing is worked out from it. */
    val expiry: String = "",
    /**
     * How many calendar days the prescribed course runs, counting the start day as day 1;
     * null when it's ongoing. A missed dose never adds a day.
     */
    val courseDays: Int? = null,
) {
    /** "1 tablet", "2 tablets", "5 ml" in this medicine's unit. */
    fun amount(count: Double): String = MedicineUnit.amount(count, unit)

    /** The name to show outside the app's own screens. */
    val publicName: String get() = if (hideName) "Medicine" else name

    /** The course's last day, or null when it's ongoing. */
    val lastDay: String? get() = courseDays?.let { DayKey.adding(it - 1, startDay) }

    /** The day's number inside the course; null when ongoing or outside it. */
    fun courseDay(day: String): Int? {
        val total = courseDays ?: return null
        if (day < startDay) return null
        val n = DayKey.days(startDay, day) + 1
        return if (n <= total) n else null
    }

    /** "Day 3 of 7". */
    fun courseText(day: String): String? = courseDay(day)?.let { "Day $it of $courseDays" }

    /** The course has ended: its last day is before [today]. */
    fun isFinished(today: String): Boolean = lastDay?.let { it < today } ?: false

    fun isPlanned(day: String): Boolean {
        if (archived || day < startDay || DayKey.date(day) == null) return false
        if (lastDay?.let { day > it } == true) return false
        return DayKey.weekday(day) in weekdays
    }

    /** Doses planned on an average day, for the stock estimate. */
    val dosesPerDay: Double get() = times.size.toDouble() * weekdays.size / 7

    companion object {
        const val defaultFollowUp = 30
        val followUpChoices = listOf(15, 30, 45, 60, 90, 120)

        /** An older medicine's name with its strength joined on, once. */
        fun joined(name: String, strength: String): String {
            val n = name.trim()
            val st = strength.trim()
            if (st.isEmpty()) return n
            if (n.isEmpty()) return st
            fun squash(t: String) = t.lowercase().filterNot { it.isWhitespace() }
            return if (squash(n).contains(squash(st))) n else "$n $st"
        }
    }
}

/** Reads medicines saved before Dec 30, 2026 (separate strength) and tidies odd values. */
object MedicineSerializer : JsonTransformingSerializer<Medicine>(Medicine.serializer()) {
    override fun transformDeserialize(element: JsonElement): JsonElement {
        if (element !is JsonObject) return element
        fun text(key: String) = (element[key] as? JsonPrimitive)?.contentOrNull
        val out = element.toMutableMap()
        text("name")?.let { out["name"] = JsonPrimitive(Medicine.joined(it, text("strength") ?: "")) }
        if ((text("courseDays")?.toIntOrNull() ?: 0) <= 0) out.remove("courseDays")
        return JsonObject(out)
    }
}

object MedicineListSerializer : KSerializer<List<Medicine>> {
    private val inner = kotlinx.serialization.builtins.ListSerializer(MedicineSerializer)
    override val descriptor = inner.descriptor
    override fun serialize(encoder: kotlinx.serialization.encoding.Encoder, value: List<Medicine>) = inner.serialize(encoder, value)
    override fun deserialize(decoder: kotlinx.serialization.encoding.Decoder): List<Medicine> =
        inner.deserialize(decoder).map { it.copy(times = it.times.sorted()) }
}

@Serializable
enum class DoseMark { taken, skipped }

/** One dose marked by the person. There is at most one per medicine, day and time. */
@Serializable
data class DoseLog(
    val id: String = newId(),
    val medicineID: String,
    val day: String,
    /** The planned time this dose belongs to. */
    val slot: TimeOfDay,
    val mark: DoseMark,
    val at: Date = Instant.now(),
    val source: LogSource = LogSource.app,
    /** How much this mark took out of the stock, so Undo puts back exactly that. */
    val stockUsed: Double = 0.0,
)

/** Where a dose stands. */
sealed interface DoseState {
    data object Upcoming : DoseState
    /** Past its time today and not marked: shown in orange. */
    data object Overdue : DoseState
    data class Taken(val at: Instant) : DoseState
    data object Skipped : DoseState
    /** An earlier day with no mark. Not called missed: the app doesn't know. */
    data object NotMarked : DoseState
}

data class Dose(val medicine: Medicine, val day: String, val slot: TimeOfDay, val due: Instant, val state: DoseState) {
    val id: String get() = "${medicine.id}-$day-${slot.minutes}"
    val isMarked: Boolean get() = state is DoseState.Taken || state is DoseState.Skipped
}

@Serializable
data class MedicineData(
    @Serializable(with = MedicineListSerializer::class)
    var medicines: List<Medicine> = emptyList(),
    var doses: List<DoseLog> = emptyList(),
) {
    val active: List<Medicine> get() = medicines.filter { !it.archived }

    /** Medicines still being taken on [today]: not archived and their course hasn't ended. */
    fun current(today: String): List<Medicine> = active.filter { !it.isFinished(today) }

    /** Medicines whose course has ended, most recent first. Their history stays. */
    fun finished(today: String): List<Medicine> =
        active.filter { it.isFinished(today) }.sortedByDescending { it.lastDay ?: "" }

    /** Doses still planned from [today] to the course's last day. Null when it's ongoing. */
    fun dosesLeftInCourse(medicine: Medicine, today: String): Int? {
        val last = medicine.lastDay ?: return null
        var day = maxOf(today, medicine.startDay)
        var count = 0
        while (day <= last) {
            if (medicine.isPlanned(day)) count += medicine.times.count { log(medicine.id, day, it) == null }
            day = DayKey.adding(1, day)
        }
        return count
    }

    fun medicine(id: String): Medicine? = medicines.firstOrNull { it.id == id }

    fun log(medicineID: String, day: String, slot: TimeOfDay): DoseLog? =
        doses.firstOrNull { it.day == day && it.medicineID == medicineID && it.slot == slot }

    /**
     * Marks a dose. Marking the same dose again changes nothing, so it counts once and the
     * stock goes down once. Returns false when it was already marked that way.
     */
    fun mark(medicineID: String, day: String, slot: TimeOfDay, mark: DoseMark,
             at: Instant = Instant.now(), source: LogSource = LogSource.app): Boolean {
        if (medicine(medicineID) == null) return false
        val existing = log(medicineID, day, slot)
        if (existing != null) {
            if (existing.mark == mark) return false
            undo(medicineID, day, slot)     // taken ↔ skipped: undo the old one first
        }
        var used = 0.0
        val m = medicine(medicineID)!!
        if (mark == DoseMark.taken && m.stock != null) {
            used = minOf(m.perDose, maxOf(m.stock, 0.0))
            replace(m.copy(stock = m.stock - used))
        }
        doses += DoseLog(medicineID = medicineID, day = day, slot = slot, mark = mark, at = at, source = source, stockUsed = used)
        return true
    }

    /** Takes a mark back and puts back what it took from the stock. */
    fun undo(medicineID: String, day: String, slot: TimeOfDay): Boolean {
        val old = log(medicineID, day, slot) ?: return false
        doses = doses.filter { it !== old }
        val m = medicine(medicineID)
        if (old.stockUsed > 0 && m?.stock != null) replace(m.copy(stock = m.stock + old.stockUsed))
        return true
    }

    /** Adds to the stock, such as after picking up a new box. */
    fun refill(medicineID: String, amount: Double) {
        val m = medicine(medicineID) ?: return
        if (amount > 0) replace(m.copy(stock = (m.stock ?: 0.0) + amount))
    }

    /** Puts in a changed medicine, or adds a new one. */
    fun save(medicine: Medicine) {
        if (medicine(medicine.id) == null) medicines += medicine else replace(medicine)
    }

    /** Removes the medicine and every dose marked for it. */
    fun delete(id: String) {
        medicines = medicines.filter { it.id != id }
        doses = doses.filter { it.medicineID != id }
    }

    private fun replace(m: Medicine) {
        medicines = medicines.map { if (it.id == m.id) m else it }
    }

    /** Every planned dose on [day], in time order. */
    fun doses(day: String, now: Instant, zone: ZoneId = ZoneId.systemDefault()): List<Dose> {
        val today = DayKey.key(now, zone)
        val out = mutableListOf<Dose>()
        for (medicine in active) {
            if (!medicine.isPlanned(day)) continue
            for (slot in medicine.times) {
                val due = DayKey.at(day, slot, zone) ?: continue
                val log = log(medicine.id, day, slot)
                val state = when {
                    log != null -> if (log.mark == DoseMark.taken) DoseState.Taken(log.at) else DoseState.Skipped
                    day < today -> DoseState.NotMarked
                    day > today || now < due -> DoseState.Upcoming
                    else -> DoseState.Overdue
                }
                out += Dose(medicine, day, slot, due, state)
            }
        }
        return out.sortedWith(compareBy({ it.due }, { it.medicine.name }))
    }

    /** About how many days the stock lasts, or null when it isn't tracked. */
    fun daysLeft(medicine: Medicine): Double? {
        val stock = medicine.stock ?: return null
        if (medicine.perDose <= 0 || medicine.dosesPerDay <= 0) return null
        return maxOf(stock, 0.0) / (medicine.perDose * medicine.dosesPerDay)
    }

    /** True when the stock is down to the warning level. */
    fun isRunningLow(medicine: Medicine, today: String? = null): Boolean {
        val days = daysLeft(medicine) ?: return false
        // A course with enough left in the pack to finish it needs no warning.
        if (today != null) {
            val left = dosesLeftInCourse(medicine, today)
            if (left != null && medicine.stock!! >= left * medicine.perDose) return false
        }
        return days <= medicine.warnDaysLeft
    }

    /** "4 tablets left, about 4 days", "Out of stock". */
    fun stockText(medicine: Medicine): String? {
        val stock = medicine.stock ?: return null
        val left = medicine.amount(floor(maxOf(stock, 0.0)))
        val days = daysLeft(medicine) ?: return "$left left"
        if (stock <= 0) return "Out of stock"
        if (days < 1) return "$left left, less than a day"
        val whole = floor(days).toInt()
        return "$left left, about $whole day${if (whole == 1) "" else "s"}"
    }

    /**
     * A notification at each dose time, and a follow-up later for a dose still not marked.
     * Hidden names say "Medicine". Marked doses get none.
     */
    fun plannedNotifications(now: Instant, daysAhead: Int = 2, zone: ZoneId = ZoneId.systemDefault()): List<PlannedNotification> {
        val out = mutableListOf<PlannedNotification>()
        val today = DayKey.key(now, zone)
        for (offset in 0 until daysAhead) {
            for (dose in doses(DayKey.adding(offset, today), now, zone)) {
                if (!dose.medicine.remind) continue
                if (dose.state !is DoseState.Upcoming && dose.state !is DoseState.Overdue) continue
                val name = dose.medicine.publicName
                val time = clock(dose.slot)
                if (dose.due > now) {
                    out += PlannedNotification("dose-${dose.id}", dose.due, name, "Your $time dose.", ReminderKind.medicine)
                }
                val follow = dose.due.plus(Duration.ofMinutes(dose.medicine.followUpMinutes.toLong()))
                if (follow > now) {
                    out += PlannedNotification("dose-${dose.id}-follow", follow, name,
                        "Your $time dose isn't marked yet.", ReminderKind.medicine)
                }
            }
        }
        return out
    }
}

/** The medicine, day and time in a dose notification's id ("dose-<id>-<day>-<minutes>[-follow]"). */
data class DoseRef(val medicineID: String, val day: String, val slot: TimeOfDay) {
    companion object {
        fun of(notificationID: String): DoseRef? {
            if (!notificationID.startsWith("dose-")) return null
            val rest = notificationID.drop(5)
            if (rest.length <= 37 || !isId(rest.take(36))) return null
            val parts = rest.drop(37).split("-")
            val minutes = parts.getOrNull(3)?.toIntOrNull() ?: return null
            return DoseRef(rest.take(36), parts.take(3).joinToString("-"), TimeOfDay.ofMinutes(minutes))
        }
    }
}

/** "9:00 AM", whatever the phone's language settings. */
fun clock(t: TimeOfDay): String {
    val h = if (t.hour % 12 == 0) 12 else t.hour % 12
    return "$h:${t.minute.toString().padStart(2, '0')} ${if (t.hour < 12) "AM" else "PM"}"
}

/** The units offered in the medicine form, plus Other. */
object MedicineUnit {
    val choices = listOf("tablets", "capsules", "ml", "each", "drops", "puffs", "sachets", "units")

    fun label(unit: String): String = when (unit) {
        "ml" -> "ml"
        "each" -> "Each (ea)"
        else -> unit.take(1).uppercase() + unit.drop(1)
    }

    /** The list entry for a unit read from a pack or typed before, or null for Other. */
    fun choice(text: String): String? = when (text.trim().lowercase()) {
        "tablets", "tablet", "tabs", "tab", "tablets." -> "tablets"
        "capsules", "capsule", "caps", "cap", "softgels", "softgel" -> "capsules"
        "ml", "mls", "millilitre", "millilitres", "milliliter", "milliliters" -> "ml"
        "each", "ea", "pieces", "piece", "pcs", "pc" -> "each"
        "drops", "drop" -> "drops"
        "puffs", "puff", "inhalations" -> "puffs"
        "sachets", "sachet" -> "sachets"
        "units", "unit", "iu" -> "units"
        else -> null
    }

    private val singular = mapOf("tablets" to "tablet", "capsules" to "capsule", "drops" to "drop",
        "puffs" to "puff", "sachets" to "sachet", "units" to "unit")

    /** "1 tablet", "2 tablets", "0.5 tablets", "5 ml", "2 each". A typed unit is used as typed. */
    fun amount(count: Double, unit: String): String {
        var number = if (count == count.rounded()) count.toLong().toString() else Format.decimals(count, 2)
        if (number.contains(".")) number = number.trimEnd('0')
        val u = unit.trim()
        if (u.isEmpty()) return number
        val one = singular[u]
        return if (count == 1.0 && one != null) "$number $one" else "$number $u"
    }
}
