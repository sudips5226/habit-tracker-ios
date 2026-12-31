package app.tinystride.core

import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.Instant
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.Json

/** The saved file's format, the same as the iPhone app's. */
object Codec {
    @OptIn(ExperimentalSerializationApi::class)
    val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        explicitNulls = false
    }

    @OptIn(ExperimentalSerializationApi::class)
    val pretty = Json(json) {
        prettyPrint = true
        prettyPrintIndent = "  "
    }

    fun encode(data: AppData): String = json.encodeToString(AppData.serializer(), data)
    fun decode(text: String): AppData = json.decodeFromString(AppData.serializer(), text)
}

/**
 * Reads and writes everything as one JSON file in the app's private folder. A whole new
 * file replaces the old one, so a crash in the middle never leaves half a file.
 */
class HabitFileStore(private val directory: File, private val fileName: String = "habits.json") {
    val file: File get() = File(directory, fileName)

    /**
     * The stored data, or a fresh install's data when there's no file yet. A file that
     * can't be read is kept aside (habits.json.broken-…) rather than overwritten.
     */
    fun load(now: Instant = Instant.now()): AppData {
        val f = file
        if (!f.exists()) return Defaults.newData()
        return try {
            Codec.decode(f.readText()).also { Defaults.ensureBuiltIns(it) }
        } catch (e: IllegalArgumentException) {   // SerializationException is one
            aside(f, now)
        } catch (e: java.time.DateTimeException) {
            aside(f, now)
        }
    }

    private fun aside(f: File, now: Instant): AppData {
        f.renameTo(File(directory, "$fileName.broken-${now.epochSecond}"))
        return Defaults.newData()
    }

    fun save(data: AppData) {
        directory.mkdirs()
        val temp = File(directory, "$fileName.new")
        FileOutputStream(temp).use { out ->
            out.write(Codec.encode(data).toByteArray())
            out.fd.sync()
        }
        Files.move(temp.toPath(), file.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
    }
}

// MARK: Common changes, shared by the screens, widgets and notifications

fun AppData.habit(kind: HabitKind): Habit? = habits.firstOrNull { it.kind == kind }

/** Enabled, not archived, in display order. Sleep and dev time show only with Pro. */
val AppData.activeHabits: List<Habit>
    get() = habits.filter { it.enabled && !it.archived && (!it.kind.isPro || settings.proUnlocked) }.sortedBy { it.order }

val AppData.customHabitCount: Int get() = habits.count { it.kind == HabitKind.custom && !it.archived }

val AppData.canAddCustomHabit: Boolean get() = settings.proUnlocked || customHabitCount < Defaults.freeCustomHabits

fun AppData.updateHabit(id: String, edit: (Habit) -> Habit) {
    habits = habits.map { if (it.id == id) edit(it) else it }
}

fun AppData.updateReminder(id: String, edit: (Reminder) -> Reminder) {
    reminders = reminders.map { if (it.id == id) edit(it) else it }
}

fun AppData.log(habitID: String, value: Double, day: String, source: LogSource = LogSource.app,
                note: String? = null, at: Instant = Instant.now()) {
    logs += LogEntry(habitID = habitID, day = day, value = value, time = at, source = source, note = note)
}

/** Adds one glass of water. Returns the new total in ml. */
fun AppData.logGlassOfWater(day: String, source: LogSource, at: Instant = Instant.now()): Double? {
    val water = habit(HabitKind.water) ?: return null
    log(water.id, settings.glassML, day, source, at = at)
    return DayIndex(this).manualTotal(water.id, day)
}

/** Removes the most recent entry for that habit on that day. */
fun AppData.undoLast(habitID: String, day: String) {
    val i = logs.indexOfLast { it.habitID == habitID && it.day == day }
    if (i >= 0) logs = logs.filterIndexed { n, _ -> n != i }
}

/** Tick habits: ticks if not done, unticks if done. Unticking keeps the day's note. */
fun AppData.toggleTick(habitID: String, day: String, source: LogSource = LogSource.app) {
    if (logs.any { it.habitID == habitID && it.day == day && it.value > 0 }) {
        val kept = note(habitID, day)
        logs = logs.filterNot { it.habitID == habitID && it.day == day }
        if (kept != null) log(habitID, 0.0, day, source, kept)
    } else {
        log(habitID, 1.0, day, source)
    }
}

/** Replaces the day's entries with one entry of [value] (used by "Set amount"). */
fun AppData.setTotal(habitID: String, day: String, value: Double, source: LogSource = LogSource.app) {
    val note = note(habitID, day)
    logs = logs.filterNot { it.habitID == habitID && it.day == day }
    if (value > 0 || note != null) logs +=
        LogEntry(habitID = habitID, day = day, value = maxOf(value, 0.0), source = source, note = note, isTotal = if (value > 0) true else null)
}

fun AppData.note(habitID: String, day: String): String? =
    logs.lastOrNull { it.habitID == habitID && it.day == day && it.note != null }?.note

fun AppData.setNote(habitID: String, day: String, note: String?) {
    val clean = note?.trim()?.ifEmpty { null }
    val i = logs.indexOfLast { it.habitID == habitID && it.day == day }
    if (i >= 0) {
        logs = logs.mapIndexed { n, e -> if (n == i) e.copy(note = clean) else e }
    } else if (clean != null) {
        // A note on its own doesn't tick the habit.
        log(habitID, 0.0, day, note = clean)
    }
}

/** Saves (or replaces) a value read from the phone's health data for a day. */
fun AppData.setSnapshot(habitID: String, day: String, total: Double, workout: Boolean = false, at: Instant = Instant.now()) {
    val new = DaySnapshot(day, habitID, total, workout, at)
    val i = snapshots.indexOfFirst { it.habitID == habitID && it.day == day }
    snapshots = if (i >= 0) snapshots.mapIndexed { n, s -> if (n == i) new else s } else snapshots + new
}

/** Adds a custom habit with its own (off) reminder. Returns null at the free limit. */
fun AppData.addCustomHabit(name: String, icon: String, color: HabitColor, input: InputType,
                           goal: Double, unit: String, now: Instant = Instant.now()): Habit? {
    if (!canAddCustomHabit) return null
    val tick = input == InputType.tick
    val habit = Habit(kind = HabitKind.custom, name = name, icon = icon, color = color.name,
        goal = if (tick) 1.0 else maxOf(goal, 1.0), unit = if (tick) "" else unit, input = input,
        order = (habits.maxOfOrNull { it.order } ?: -1) + 1, created = now)
    habits += habit
    reminders += Defaults.reminder(ReminderKind.habit, habit.id)
    return habit
}

/** Archiving takes a custom habit off Today and keeps its history. */
fun AppData.archiveHabit(habitID: String) {
    if (habits.none { it.id == habitID }) return
    updateHabit(habitID) { it.copy(archived = true) }
    reminders = reminders.map { if (it.habitID == habitID) it.copy(isOn = false) else it }
}

/** Brings an archived habit back to Today. False at the free limit. */
fun AppData.unarchiveHabit(habitID: String): Boolean {
    if (habits.none { it.id == habitID && it.archived } || !canAddCustomHabit) return false
    updateHabit(habitID) { it.copy(archived = false, enabled = true) }
    return true
}

/** Deletes a custom habit with all of its history, notes, reminder and timer. Built-ins can't be deleted. */
fun AppData.deleteHabit(habitID: String) {
    if (habits.none { it.id == habitID && it.kind == HabitKind.custom }) return
    habits = habits.filter { it.id != habitID }
    logs = logs.filter { it.habitID != habitID }
    snapshots = snapshots.filter { it.habitID != habitID }
    reminders = reminders.filter { it.habitID != habitID }
    timers = timers.filter { it.habitID != habitID }
}

/**
 * Turns a habit the phone filled in back into one typed by hand. What was read so far is
 * written down as logged, so its history doesn't disappear with the readings.
 */
fun AppData.typeByHand(kind: HabitKind) {
    val h = habit(kind) ?: return
    if (h.source == HabitSource.manual) return
    val index = DayIndex(this)
    val logged = logs.filter { it.habitID == h.id && it.value > 0 }.map { it.day }.toSet()
    logs += snapshots.filter { it.habitID == h.id && it.day !in logged }.mapNotNull { s ->
        val value = if (kind == HabitKind.exercise) (if (index.status(h, s.day).done) 1.0 else 0.0) else s.total
        if (value > 0) LogEntry(habitID = h.id, day = s.day, value = value, time = s.updated, source = LogSource.health) else null
    }
    updateHabit(h.id) { it.copy(source = HabitSource.manual) }
}
