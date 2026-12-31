package app.tinystride.core

import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder

/** Dates in the saved file: ISO 8601 to the second, the only form the iPhone app reads. */
object InstantSerializer : KSerializer<Instant> {
    override val descriptor = PrimitiveSerialDescriptor("Instant", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: Instant) =
        encoder.encodeString(value.truncatedTo(ChronoUnit.SECONDS).toString())
    override fun deserialize(decoder: Decoder): Instant = java.time.OffsetDateTime.parse(decoder.decodeString()).toInstant()
}

typealias Date = @Serializable(with = InstantSerializer::class) Instant

/** Ids are upper-case UUID text, the way the iPhone app writes them. */
fun newId(): String = UUID.randomUUID().toString().uppercase()

fun isId(text: String): Boolean = Regex("[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}").matches(text)

// MARK: Habits

@Serializable
enum class HabitKind {
    steps, exercise, diet, water, sleep, devTime, custom;

    /** Sleep and dev time come with Pro. (Unlimited custom habits too.) */
    val isPro: Boolean get() = this == sleep || this == devTime
}

/** tick: done or not. count: a number that adds up during the day. duration: minutes. */
@Serializable
enum class InputType { tick, count, duration }

/** health: read from Apple Health on the iPhone, or Health Connect and the step counter here. */
@Serializable
enum class HabitSource { health, manual }

@Serializable
data class Habit(
    val id: String = newId(),
    val kind: HabitKind,
    val name: String,
    /** An SF Symbol name, as saved by the iPhone app. The Android app maps it to its own icon. */
    val icon: String,
    /** One of [HabitColor]'s names. */
    val color: String,
    /** The daily goal in [unit]. For a tick habit this is 1. */
    val goal: Double,
    val unit: String,
    val input: InputType,
    val source: HabitSource = HabitSource.manual,
    val order: Int = 0,
    val enabled: Boolean = true,
    val archived: Boolean = false,
    val created: Date = Instant.EPOCH,
    val schedule: HabitSchedule = HabitSchedule.daily,
) {
    /** Water is a daily amount, so it keeps an everyday goal. */
    val canHaveRestDays: Boolean get() = kind != HabitKind.water
}

@Serializable
enum class HabitColor {
    green, blue, orange, teal, purple, pink, yellow, red, indigo, mint;

    companion object {
        fun of(name: String): HabitColor? = entries.firstOrNull { it.name == name }
    }
}

// MARK: Logs

@Serializable
enum class LogSource { app, widget, watch, siri, health, control }

/** One tap or one typed value. A day's total is the sum of its entries. */
@Serializable
data class LogEntry(
    val id: String = newId(),
    val habitID: String,
    val day: String,
    val value: Double,
    val time: Date = Instant.now(),
    val source: LogSource = LogSource.app,
    val note: String? = null,
    /**
     * True for an amount typed as the day's total ("20 pages") rather than added to it.
     * When two phones both set a day's total, sync keeps the newer one instead of adding them.
     */
    val isTotal: Boolean? = null,
)

/** A day's value read from the phone's health data, kept so history doesn't have to be read again. */
@Serializable
data class DaySnapshot(
    val day: String,
    val habitID: String,
    val total: Double,
    val workout: Boolean = false,
    val updated: Date = Instant.now(),
)

// MARK: Reminders

@Serializable
enum class ReminderKind { stepsBehind, water, moveBreak, bedtime, weeklyReview, habit, period, dailyNote, medicine }

/** A time of day. */
@Serializable
data class TimeOfDay(val hour: Int, val minute: Int = 0) : Comparable<TimeOfDay> {
    val minutes: Int get() = hour * 60 + minute
    override fun compareTo(other: TimeOfDay) = minutes.compareTo(other.minutes)

    companion object {
        fun ofMinutes(minutes: Int) = TimeOfDay(minutes / 60, minutes % 60)
    }
}

val allWeekdays: Set<Int> = (1..7).toSet()

@Serializable
data class Reminder(
    val id: String = newId(),
    val kind: ReminderKind,
    /** For habit reminders: the custom habit it belongs to. */
    val habitID: String? = null,
    val isOn: Boolean = false,
    val time: TimeOfDay,
    /** 1 = Sunday … 7 = Saturday. */
    val weekdays: Set<Int> = allWeekdays,
    val windowStart: TimeOfDay = TimeOfDay(9),
    val windowEnd: TimeOfDay = TimeOfDay(20),
    val intervalMinutes: Int = 120,
    val ringsAsAlarm: Boolean = false,
) {
    /** Water and move-break reminders repeat inside a window; the rest fire once a day. */
    val repeatsInWindow: Boolean get() = kind == ReminderKind.water || kind == ReminderKind.moveBreak

    val canRingAsAlarm: Boolean
        get() = !repeatsInWindow && kind != ReminderKind.period && kind != ReminderKind.dailyNote
}

// MARK: Settings

@Serializable
enum class WaterUnit { glasses, millilitres }

@Serializable
data class AppSettings(
    val waterUnit: WaterUnit = WaterUnit.glasses,
    val glassML: Double = 250.0,
    /** 1 = Sunday, 2 = Monday. */
    val weekStartsOn: Int = 2,
    val healthAsked: Boolean = false,
    val proUnlocked: Boolean = false,
    val onboarded: Boolean = false,
    val showDailyLine: Boolean = true,
    /** The first day a daily line was shown; line 1 falls on this day. */
    val dailyLineStart: String? = null,
    val showProgressNote: Boolean = true,
    /** Show medicine names in widgets and on the lock screen. Off: they say "Medicine". */
    val widgetMedicineNames: Boolean = false,
)

/** A start/stop timer that is running for a habit. */
@Serializable
data class RunningTimer(val habitID: String, val start: Date)

/**
 * What the iPhone app keeps about buddy sharing. Buddy needs Apple's iCloud, so this app
 * does nothing with it except carry it through a backup unchanged.
 */
@Serializable
data class BuddySettings(
    val displayName: String = "",
    val sharedHabits: Set<String> = emptySet(),
    val isSharing: Boolean = false,
)

// MARK: Everything the app stores

/**
 * The lists inside are never changed in place: every change puts in a new list or a new
 * item, so [copyForChange] gives an independent copy cheaply.
 */
@Serializable
data class AppData(
    /** 2: Ate well and Dev time are no longer built in (see Defaults.retireOldBuiltIns). */
    var version: Int = 1,
    var habits: List<Habit> = emptyList(),
    var logs: List<LogEntry> = emptyList(),
    var snapshots: List<DaySnapshot> = emptyList(),
    var reminders: List<Reminder> = emptyList(),
    var settings: AppSettings = AppSettings(),
    var timers: List<RunningTimer> = emptyList(),
    var cycle: CycleData = CycleData(),
    var buddy: BuddySettings = BuddySettings(),
    var medicines: MedicineData = MedicineData(),
    /**
     * Set while this phone syncs. It ties the data to this phone's sync record: data that came
     * from anywhere else (a backup, a fresh start, an older version of the app) doesn't carry it,
     * so it is joined with what's synced and never read as "everything else was deleted".
     */
    var syncLink: String? = null,
) {
    fun copyForChange(): AppData = copy(cycle = cycle.copy(), medicines = medicines.copy())

    companion object {
        const val currentVersion = 2
        /** The longest a forgotten timer can add in one go. */
        const val maxTimerHours = 16L

        fun empty() = AppData(version = currentVersion)
    }
}
