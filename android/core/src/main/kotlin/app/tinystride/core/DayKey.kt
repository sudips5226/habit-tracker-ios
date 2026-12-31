package app.tinystride.core

import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.floor

// This module is the Kotlin twin of Packages/HabitCore. Names and rules follow the
// Swift files one to one, so a change there has an obvious place here, and the shared
// golden files in src/test/resources check that both give the same answers.

/** Days are local calendar days, cut at midnight in the phone's time zone, stored as "yyyy-MM-dd". */
object DayKey {
    fun key(date: Instant, zone: ZoneId = ZoneId.systemDefault()): String = key(date.atZone(zone).toLocalDate())

    fun key(date: LocalDate): String = date.toString()

    fun date(key: String): LocalDate? = try { LocalDate.parse(key) } catch (e: DateTimeException) { null }

    /** The start of the day a key names, in [zone]. */
    fun start(key: String, zone: ZoneId = ZoneId.systemDefault()): Instant? = date(key)?.atStartOfDay(zone)?.toInstant()

    fun at(key: String, slot: TimeOfDay, zone: ZoneId = ZoneId.systemDefault()): Instant? =
        date(key)?.atTime(LocalTime.of(slot.hour.coerceIn(0, 23), slot.minute.coerceIn(0, 59)))?.atZone(zone)?.toInstant()

    /** The key [days] days before (negative) or after (positive) [key]. */
    fun adding(days: Int, key: String): String = date(key)?.plusDays(days.toLong())?.toString() ?: key

    /** Keys for the [count] days ending with [endKey], oldest first. */
    fun range(endKey: String, count: Int): List<String> {
        if (count <= 0) return emptyList()
        val end = date(endKey) ?: return List(count) { endKey }
        return (count - 1 downTo 0).map { end.minusDays(it.toLong()).toString() }
    }

    /** Whole days from one key to another (negative when [to] is earlier). */
    fun days(from: String, to: String): Int {
        val a = date(from) ?: return 0
        val b = date(to) ?: return 0
        return ChronoUnit.DAYS.between(a, b).toInt()
    }

    /** 1 = Sunday … 7 = Saturday, as in the saved data. */
    fun weekday(key: String): Int = date(key)?.let { weekday(it) } ?: 1

    fun weekday(date: LocalDate): Int = date.dayOfWeek.value % 7 + 1
}

/** Rounds halves away from zero, like Swift's rounded(). */
fun Double.rounded(): Double = if (this < 0) -floor(-this + 0.5) else floor(this + 0.5)
