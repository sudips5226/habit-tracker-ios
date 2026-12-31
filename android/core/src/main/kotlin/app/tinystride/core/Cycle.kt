package app.tinystride.core

import kotlin.math.pow
import kotlin.math.sqrt
import kotlinx.serialization.Serializable

/** How heavy the bleeding was on a day. Spotting doesn't start or extend a period. */
@Serializable
enum class Flow(val label: String) {
    spotting("Spotting"), light("Light"), medium("Medium"), heavy("Heavy");

    val countsAsPeriod: Boolean get() = this != spotting
}

@Serializable
enum class CycleSymptom(val label: String) {
    cramps("Cramps"), headache("Headache"), bloating("Bloating"), tenderBreasts("Tender breasts"), acne("Acne"),
    backache("Backache"), tired("Tired"), moody("Mood swings"), nausea("Nausea"), cravings("Cravings")
}

@Serializable
enum class CycleSource { app, health }

/** An ovulation (LH) test result. */
@Serializable
enum class LHTest(val label: String) { negative("Negative"), positive("Positive") }

/** One logged day. */
@Serializable
data class CycleDay(
    val day: String,
    val flow: Flow? = null,
    val symptoms: Set<CycleSymptom> = emptySet(),
    val note: String? = null,
    val source: CycleSource = CycleSource.app,
    val lhTest: LHTest? = null,
    /** Basal body temperature taken on waking, in °C. */
    val temperature: Double? = null,
) {
    val isEmpty: Boolean
        get() = flow == null && symptoms.isEmpty() && note.isNullOrEmpty() && lhTest == null && temperature == null
}

/** Period tracking: off until turned on in Settings, kept on this phone. */
@Serializable
data class CycleData(
    var enabled: Boolean = false,
    /** Used until there are two logged periods to learn from. */
    var typicalCycleLength: Int = 28,
    var typicalPeriodLength: Int = 5,
    /** Apple Health sync on the iPhone. This app doesn't sync cycle data anywhere; the choice is kept for backups. */
    var syncHealth: Boolean = false,
    /** Ask for the fingerprint, face or phone PIN before showing the Cycle tab. */
    var requireFaceID: Boolean = false,
    var showFertileWindow: Boolean = true,
    var remindBeforePeriod: Boolean = false,
    var remindDaysBefore: Int = 2,
    var days: List<CycleDay> = emptyList(),
    /** Read from Apple Health on the iPhone; still used for predictions after a restore here. */
    var healthTemperatures: Map<String, Double> = emptyMap(),
    var healthPositiveLH: List<String> = emptyList(),
    var hiddenHealthDays: Set<String> = emptySet(),
) {
    fun entry(day: String): CycleDay? = days.firstOrNull { it.day == day }

    /**
     * Replaces a day's entry; an empty entry removes the day. Clearing flow from a day that
     * came from Apple Health hides that day from later syncs on the iPhone.
     */
    fun set(entry: CycleDay, fromHealth: Boolean = false) {
        if (!fromHealth) {
            val old = entry(entry.day)
            if (entry.flow != null) hiddenHealthDays -= entry.day
            else if (old?.flow != null && old.source == CycleSource.health) hiddenHealthDays += entry.day
        }
        val others = days.filter { it.day != entry.day }
        days = (if (entry.isEmpty) others else others + entry).sortedBy { it.day }
    }

    /**
     * Logs a period starting on [day]: the typical number of days with flow, medium for the
     * first two and light after, without touching days already logged.
     */
    fun startPeriod(day: String, today: String): CycleChange {
        val touched = mutableListOf<String>()
        val before = mutableListOf<CycleDay>()
        val hidden = hiddenHealthDays
        for (i in 0 until maxOf(typicalPeriodLength, 1)) {
            val d = DayKey.adding(i, day)
            if (d > today) break
            val old = entry(d)
            if (old?.flow != null) continue
            touched += d
            old?.let { before += it }
            set((old ?: CycleDay(d)).copy(flow = if (i < 2) Flow.medium else Flow.light, source = CycleSource.app))
        }
        return CycleChange(touched, before, hidden)
    }

    /** The logged period that includes [day], if any. */
    fun period(day: String): Period? {
        val latest = maxOf(day, days.lastOrNull()?.day ?: day)
        return CycleStats.of(this, latest).periods.firstOrNull { it.contains(day) }
    }

    /**
     * Clears flow from every day of the period that includes [day]. Symptoms, notes, tests
     * and temperatures stay. Null when [day] isn't in a period.
     */
    fun removePeriod(day: String): CycleChange? {
        val p = period(day) ?: return null
        val hidden = hiddenHealthDays
        val hit = days.filter { p.contains(it.day) && it.flow != null }
        for (e in hit) {
            if (e.source == CycleSource.health) hiddenHealthDays += e.day
            set(e.copy(flow = null, source = CycleSource.app), fromHealth = true)
        }
        return if (hit.isEmpty()) null else CycleChange(hit.map { it.day }, hit, hidden)
    }

    /** Puts back exactly the days a change touched, as they were before it. */
    fun undo(change: CycleChange) {
        val touched = change.days.toSet()
        days = (days.filter { it.day !in touched } + change.before).sortedBy { it.day }
        hiddenHealthDays = change.hiddenBefore
    }

    /** Ends the period that's running on [day]: removes flow logged after it. */
    fun endPeriod(day: String) {
        val current = period(day) ?: return
        days = days.map { e ->
            if (e.day > day && e.day <= current.end && e.flow?.countsAsPeriod == true) {
                if (e.source == CycleSource.health) hiddenHealthDays += e.day
                e.copy(flow = null)
            } else e
        }.filter { !it.isEmpty }
    }

    /** Removes every logged day. Settings stay. */
    fun clear() {
        days = emptyList()
        healthTemperatures = emptyMap()
        healthPositiveLH = emptyList()
        hiddenHealthDays = emptySet()
    }
}

/** What one action did to the cycle log, so it can be undone. */
data class CycleChange(
    val days: List<String>,
    /** Those days as they were before; a day missing here had no entry. */
    val before: List<CycleDay>,
    val hiddenBefore: Set<String>,
)

/** One period: the first and last day with flow. */
data class Period(val start: String, val end: String) {
    fun contains(day: String) = day in start..end
    val length: Int get() = DayKey.days(start, end) + 1
}

/** How the ovulation day was worked out. */
enum class OvulationBasis { estimate, temperature, lhTest }

/** Periods, cycle lengths, ovulation and the next period, worked out from the whole history. */
data class CycleStats(
    /** Oldest first. */
    val periods: List<Period>,
    /** Days from one period's start to the next, oldest first, outliers left out. */
    val cycleLengths: List<Int>,
    /** Weighted toward recent cycles (up to the last 12), or the usual length until there are any. */
    val averageCycle: Int,
    val averagePeriod: Int,
    /** True when the averages come from logged periods, not the usual lengths. */
    val learned: Boolean,
    /** How much cycle length moves around (standard deviation in days), from 3 cycles on. */
    val variation: Int?,
    val isIrregular: Boolean,
    val nextStart: String?,
    val nextEarliest: String?,
    val nextLatest: String?,
    /** The day of the current cycle, 1 = the first day of the last period. */
    val cycleDay: Int?,
    /** Days until the next period (negative when it's late). */
    val daysUntilNext: Int?,
    val ovulationDay: String?,
    val ovulationBasis: OvulationBasis,
    /** Days from ovulation to the next period: learned from past cycles, else 14. */
    val lutealLength: Int,
    val lutealLearned: Boolean,
    /** Ovulation days found in past and current cycles, from tests or temperature. */
    val foundOvulations: Map<String, OvulationBasis>,
    val today: String,
) {
    /** The period running today: logged today, or logged yesterday and still shorter than usual. */
    val currentPeriod: Period?
        get() {
            val last = periods.lastOrNull() ?: return null
            if (last.contains(today)) return last
            if (last.end == DayKey.adding(-1, today) && DayKey.days(last.start, today) < averagePeriod) {
                return Period(last.start, today)
            }
            return null
        }

    /** Days the next period is expected on. */
    val predictedPeriod: List<String>
        get() = nextStart?.let { next -> (0 until averagePeriod).map { DayKey.adding(it, next) } } ?: emptyList()

    /** An estimate only: the five days before ovulation and the day after. */
    val fertileWindow: List<String>
        get() = ovulationDay?.let { ov -> (-5..1).map { DayKey.adding(it, ov) } } ?: emptyList()

    val headline: String
        get() {
            currentPeriod?.let { return "Period day ${DayKey.days(it.start, today) + 1}" }
            val until = daysUntilNext ?: return "Log your period to see predictions"
            return when {
                until == 0 -> "Period expected today"
                until == 1 -> "Period expected tomorrow"
                until > 1 -> "Period in $until days"
                until == -1 -> "Period 1 day late"
                else -> "Period ${-until} days late"
            }
        }

    /** "Cycle day 12 of about 29". */
    val subline: String?
        get() = cycleDay?.let {
            "Cycle day $it of about $averageCycle" + if (learned) "" else ", until it learns your cycle"
        }

    /** What the prediction rests on, in a sentence. */
    val basisText: String?
        get() {
            if (nextStart == null) return null
            var text = when {
                !learned -> "Based on your usual cycle length until you log two periods"
                cycleLengths.size == 1 -> "Based on 1 cycle"
                else -> "Based on ${minOf(cycleLengths.size, 12)} cycles"
            }
            when (ovulationBasis) {
                OvulationBasis.lhTest -> text += " and this cycle's positive ovulation test"
                OvulationBasis.temperature -> text += " and this cycle's temperature rise"
                OvulationBasis.estimate -> Unit
            }
            text += "."
            if (isIrregular && variation != null) {
                text += " Your cycles vary by about $variation days, so the date could move."
            }
            return text
        }

    companion object {
        /** Cycles outside this are left out of the average (a missed log or two periods logged as one). */
        val plausibleCycle = 15..60
        val plausibleLuteal = 9..18

        fun of(data: CycleData, today: String): CycleStats {
            // Days with period flow, up to today. A one-day gap doesn't split a period.
            val periods = mutableListOf<Period>()
            for (d in data.days.filter { it.flow?.countsAsPeriod == true && it.day <= today }.map { it.day }.sorted()) {
                val last = periods.lastOrNull()
                if (last != null && DayKey.days(last.end, d) <= 2) periods[periods.size - 1] = last.copy(end = d)
                else periods += Period(d, d)
            }

            // Cycle lengths from the whole history.
            var lengths = periods.zipWithNext { a, b -> DayKey.days(a.start, b.start) }.filter { it in plausibleCycle }
            // A cycle far longer than usual is most often a period that wasn't logged.
            if (lengths.size >= 4) {
                val limit = median(lengths) * 1.6
                val kept = lengths.filter { it <= limit }
                if (kept.size >= 2) lengths = kept
            }

            val recent = lengths.takeLast(12)
            val learned = recent.isNotEmpty()
            val averageCycle = if (recent.isEmpty()) {
                data.typicalCycleLength.coerceIn(20, 45)
            } else {
                // Newer cycles count more: each older one weighs 0.85 of the one after it.
                var total = 0.0
                var weights = 0.0
                recent.asReversed().forEachIndexed { age, n ->
                    val w = 0.85.pow(age.toDouble())
                    total += n * w
                    weights += w
                }
                (total / weights).rounded().toInt()
            }
            var variation: Int? = null
            var irregular = false
            if (recent.size >= 3) {
                val mean = recent.sum().toDouble() / recent.size
                val sd = sqrt(recent.sumOf { (it - mean).pow(2) } / (recent.size - 1))
                variation = sd.rounded().toInt()
                irregular = sd > 4
            }

            // Only finished periods: one still running would pull the average down.
            val yesterday = DayKey.adding(-1, today)
            val periodLengths = periods.filter { it.end < yesterday }.takeLast(12).map { it.length }.filter { it <= 10 }
            val averagePeriod = if (periodLengths.isEmpty()) data.typicalPeriodLength.coerceIn(2, 10)
                                else (periodLengths.sum().toDouble() / periodLengths.size).rounded().toInt()

            // Ovulation signs: tests and temperatures.
            val temps = data.healthTemperatures.toMutableMap()
            val positives = data.healthPositiveLH.toMutableSet()
            for (d in data.days) {
                d.temperature?.let { temps[d.day] = it }
                if (d.lhTest == LHTest.positive) positives += d.day
            }
            val found = sortedMapOf<String, OvulationBasis>()
            val luteals = mutableListOf<Int>()
            periods.forEachIndexed { i, p ->
                val next = periods.getOrNull(i + 1)
                val end = next?.let { DayKey.adding(-1, it.start) } ?: today
                val ov = findOvulation(p.start, end, temps, positives) ?: return@forEachIndexed
                found[ov.first] = ov.second
                if (next != null) DayKey.days(ov.first, next.start).let { if (it in plausibleLuteal) luteals += it }
            }
            val lutealLearned = luteals.isNotEmpty()
            val luteal = if (luteals.isEmpty()) 14 else luteals.takeLast(6).let { (it.sum().toDouble() / it.size).rounded().toInt() }

            val last = periods.lastOrNull()
                ?: return CycleStats(periods, lengths, averageCycle, averagePeriod, learned, variation, irregular,
                    null, null, null, null, null, null, OvulationBasis.estimate, luteal, lutealLearned, found, today)

            // Ovulation already found in this cycle sets the next period more exactly than the calendar.
            val thisCycle = found.entries.lastOrNull { it.key > last.end }
            var next: String
            val ovulation: String
            val spread: Int
            if (thisCycle != null) {
                next = DayKey.adding(luteal, thisCycle.key)
                ovulation = thisCycle.key
                spread = if (lutealLearned) 1 else 2
            } else {
                next = DayKey.adding(averageCycle, last.start)
                // Past the expected start by a whole cycle: show the cycle after.
                if (!last.contains(today)) {
                    while (DayKey.days(next, today) > averageCycle) next = DayKey.adding(averageCycle, next)
                }
                ovulation = DayKey.adding(-luteal, next)
                spread = if (learned) (variation ?: 2).coerceIn(1, 7) else 3
            }
            return CycleStats(periods, lengths, averageCycle, averagePeriod, learned, variation, irregular,
                next, DayKey.adding(-spread, next), DayKey.adding(spread, next),
                DayKey.days(last.start, today) + 1, DayKey.days(today, next),
                ovulation, thisCycle?.value ?: OvulationBasis.estimate, luteal, lutealLearned, found, today)
        }

        /**
         * The ovulation day in one cycle, from the first positive test (ovulation follows a day
         * later), or else from a temperature rise: three days in a row above the highest of the
         * six before, one of them by at least 0.2 °C. Ovulation is the day before the rise.
         */
        private fun findOvulation(start: String, end: String, temps: Map<String, Double>,
                                  positives: Set<String>): Pair<String, OvulationBasis>? {
            val length = DayKey.days(start, end) + 1
            if (length < 8) return null
            val keys = (0 until length).map { DayKey.adding(it, start) }
            // Before cycle day 7 a positive test or a high reading is almost never ovulation.
            keys.drop(6).firstOrNull { it in positives }?.let { return DayKey.adding(1, it) to OvulationBasis.lhTest }
            if (keys.size < 10) return null
            for (i in 6 until keys.size - 2) {
                val before = keys.subList(i - 6, i).mapNotNull { temps[it] }
                if (before.size < 4) continue
                val high = before.max()
                val after = keys.subList(i, i + 3).mapNotNull { temps[it] }
                if (after.size == 3 && after.all { it > high } && after.any { it >= high + 0.2 }) {
                    return keys[i - 1] to OvulationBasis.temperature
                }
            }
            return null
        }

        private fun median(xs: List<Int>): Double {
            val s = xs.sorted()
            return if (s.size % 2 == 1) s[s.size / 2].toDouble() else (s[s.size / 2 - 1] + s[s.size / 2]) / 2.0
        }
    }
}
