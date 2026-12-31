package app.tinystride.core

import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId

/** India, fixed so the tests give the same answers anywhere. */
val india: ZoneId = ZoneId.of("Asia/Kolkata")

fun at(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0): Instant =
    LocalDateTime.of(year, month, day, hour, minute).atZone(india).toInstant()

fun dec(day: Int, hour: Int = 0, minute: Int = 0) = at(2026, 12, day, hour, minute)

fun decKey(day: Int) = "2026-12-%02d".format(day)

val Instant.hour: Int get() = atZone(india).hour
val Instant.weekday: Int get() = DayKey.weekday(atZone(india).toLocalDate())

/** The plain habit the Swift tests call "Ate well". */
fun AppData.ateWell(): Habit = addCustomHabit("Ate well", "fork.knife", HabitColor.mint, InputType.tick, 1.0, "")!!
