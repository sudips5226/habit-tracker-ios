package app.tinystride.core

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable

/**
 * Day totals from the phone's own step counter chip. The chip only gives one number, the
 * steps since the phone was switched on, so this keeps the last reading and adds the difference.
 */
@Serializable
data class StepTally(
    val lastCount: Long? = null,
    val lastRead: Date? = null,
    /** Steps by day, the last [keepDays] days. */
    val days: Map<String, Double> = emptyMap(),
) {
    /** [switchedOn] is when the phone started: a later start than the last reading means the chip began again at 0. */
    fun reading(count: Long, now: Instant, switchedOn: Instant, zone: ZoneId = ZoneId.systemDefault()): StepTally {
        val today = DayKey.key(now, zone)
        val before = lastCount
        val at = lastRead
        // The first reading ever only sets the starting point: what came before isn't ours to count.
        if (before == null || at == null || now < at) return copy(lastCount = count, lastRead = now)

        val restarted = count < before || switchedOn > at
        val added = if (restarted) count else count - before
        val from = if (restarted) maxOf(switchedOn, at) else at
        val out = days.toMutableMap()
        // Steps since the last reading are shared over the days in between by time.
        val total = Duration.between(from, now).toMillis()
        var cursor = from
        var left = added.toDouble()
        while (total > 0 && cursor < now) {
            val day = DayKey.key(cursor, zone)
            val end = minOf(DayKey.start(DayKey.adding(1, day), zone) ?: now, now)
            val share = if (end == now) left else (added * (Duration.between(cursor, end).toMillis().toDouble() / total)).rounded()
            if (share > 0) out[day] = (out[day] ?: 0.0) + share
            left -= share
            cursor = end
        }
        if (total <= 0 && added > 0) out[today] = (out[today] ?: 0.0) + added
        val oldest = DayKey.adding(-keepDays, today)
        return StepTally(count, now, out.filterKeys { it >= oldest })
    }

    companion object {
        const val keepDays = 35
    }
}

/**
 * The steps to save for each day when the phone and Health Connect both counted: the higher
 * one, because both count the same walk and adding them up would count it twice.
 */
fun higherOf(vararg sources: Map<String, Double>): Map<String, Double> {
    val out = HashMap<String, Double>()
    for (source in sources) for ((day, steps) in source) out[day] = maxOf(out[day] ?: 0.0, steps)
    return out
}
