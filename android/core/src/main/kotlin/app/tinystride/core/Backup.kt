package app.tinystride.core

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.intOrNull

/**
 * Everything the app stores, in one file the person keeps where they like. The format is the
 * iPhone app's, so a backup made on either phone restores on the other.
 */
object Backup {
    const val format = "app.habittracker.backup"

    @Serializable
    private data class Saved(val format: String, val version: Int, val exported: Date, val data: AppData)

    enum class Problem {
        /** Not a backup from this app (and not its CSV export either). */
        notABackup,
        /** Made by a newer version of the app. */
        newerVersion,
    }

    class Failure(val problem: Problem) : Exception(problem.name)

    fun make(data: AppData, now: Instant = Instant.now()): String {
        val copy = data.copy(timers = emptyList(), syncLink = null)
        return Codec.pretty.encodeToString(Saved.serializer(), Saved(format, AppData.currentVersion, now, copy))
    }

    /** "Tinystride backup 2026-12-17.json" */
    fun fileName(day: String) = "Tinystride backup $day.json"

    fun read(text: String): AppData {
        val root = try { Codec.json.parseToJsonElement(text) as? JsonObject } catch (e: IllegalArgumentException) { null }
        if ((root?.get("format") as? JsonPrimitive)?.content != format) throw Failure(Problem.notABackup)
        val version = (root["version"] as? JsonPrimitive)?.intOrNull ?: throw Failure(Problem.notABackup)
        if (version > AppData.currentVersion) throw Failure(Problem.newerVersion)
        val saved = try {
            Codec.json.decodeFromJsonElement(Saved.serializer(), root)
        } catch (e: IllegalArgumentException) {
            throw Failure(Problem.notABackup)
        } catch (e: java.time.DateTimeException) {
            throw Failure(Problem.notABackup)
        }
        return saved.data.also { Defaults.ensureBuiltIns(it) }
    }

    /**
     * The backup's habits, history, reminders and settings in place of the current ones.
     * This phone's Pro unlock and health answer stay, since those belong to the phone.
     */
    fun restore(backup: AppData, current: AppData): AppData {
        val out = backup.copyForChange()
        out.settings = out.settings.copy(proUnlocked = current.settings.proUnlocked,
            healthAsked = current.settings.healthAsked, onboarded = true)
        out.buddy = out.buddy.copy(isSharing = current.buddy.isSharing)
        // On a phone that syncs, what the backup brings back goes to the other phones too.
        out.syncLink = if (current.syncLink == null) null else SyncView.restored
        out.timers = current.timers.filter { t -> out.habits.any { it.id == t.habitID } }
        Defaults.ensureBuiltIns(out)
        return out
    }
}

/**
 * Reads the app's own CSV export back in. History is added only to days that have nothing
 * logged yet, so importing twice doesn't double anything.
 */
object CSVImport {
    data class Result(
        /** Habit-days filled in from the file. */
        val daysAdded: Int = 0,
        /** Rows for days that already had something logged. */
        val daysSkipped: Int = 0,
        val habitsAdded: List<String> = emptyList(),
        /** Custom habits that couldn't be added (the free limit of 3). */
        val habitsLeftOut: List<String> = emptyList(),
    )

    fun merge(text: String, data: AppData): Result {
        val rows = parse(text)
        val header = rows.firstOrNull()?.map { it.lowercase() } ?: throw Backup.Failure(Backup.Problem.notABackup)
        val col = listOf("date", "habit", "kind", "value", "done").associateWith { header.indexOf(it) }
        if (col.values.any { it < 0 }) throw Backup.Failure(Backup.Problem.notABackup)
        val cUnit = header.indexOf("unit")
        val cGoal = header.indexOf("goal")
        val cNote = header.indexOf("note")

        var added = 0
        var skipped = 0
        val habitsAdded = mutableListOf<String>()
        val leftOut = mutableListOf<String>()
        // What was there before this import: only those days are left alone.
        val before = DayIndex(data)
        val notesBefore = data.logs.filter { it.note != null }.map { it.habitID to it.day }.toSet()

        for (row in rows.drop(1)) {
            fun field(i: Int) = row.getOrNull(i) ?: ""
            val day = field(col.getValue("date"))
            if (day.length != 10 || DayKey.date(day) == null) continue
            val name = field(col.getValue("habit"))
            var kind = HabitKind.entries.firstOrNull { it.name == field(col.getValue("kind")) } ?: continue
            if (name.isEmpty()) continue
            // Ate well and Dev time are habits of your own now.
            if (kind == HabitKind.diet || kind == HabitKind.devTime) kind = HabitKind.custom
            val value = field(col.getValue("value")).toDoubleOrNull()?.takeIf { it.isFinite() } ?: 0.0
            val done = field(col.getValue("done")).lowercase() == "yes"
            val note = field(cNote)

            // Find the habit: built-ins by kind, your own by name.
            var habit = if (kind == HabitKind.custom) {
                data.habits.firstOrNull { it.kind == HabitKind.custom && it.name.equals(name, ignoreCase = true) }
            } else data.habit(kind)
            if (habit == null && kind == HabitKind.custom) {
                if (name in leftOut) continue
                val unit = field(cUnit)
                val goal = field(cGoal).toDoubleOrNull()?.takeIf { it.isFinite() } ?: 1.0
                val tick = unit.isEmpty() && goal <= 1
                habit = data.addCustomHabit(name, "star.fill", HabitColor.purple,
                    if (tick) InputType.tick else InputType.count, goal, unit)
                if (habit == null) leftOut += name else habitsAdded += name
            }
            if (habit == null) continue

            val alreadyThere = before.manualTotal(habit.id, day) > 0 || before.snapshot(habit.id, day) != null ||
                (habit.id to day) in notesBefore
            if (alreadyThere) {
                skipped += 1
                continue
            }
            val read = setOf(HabitKind.steps, HabitKind.exercise, HabitKind.sleep)
            if (habit.source == HabitSource.health && habit.kind in read) {
                // Kept as the saved health value for that day, which a later reading replaces.
                data.setSnapshot(habit.id, day, value, workout = habit.kind == HabitKind.exercise && done && value < habit.goal)
            } else if (habit.kind == HabitKind.exercise || habit.input == InputType.tick) {
                if (done) data.setTotal(habit.id, day, 1.0)
            } else if (value > 0) {
                data.setTotal(habit.id, day, value)
            }
            if (note.isNotEmpty()) data.setNote(habit.id, day, note)
            added += 1
        }
        return Result(added, skipped, habitsAdded, leftOut)
    }

    /** RFC 4180 CSV: quoted fields, doubled quotes, commas and line breaks inside quotes. */
    fun parse(source: String): List<List<String>> {
        val text = source.replace("\r\n", "\n")
        val rows = mutableListOf<List<String>>()
        var row = mutableListOf<String>()
        val field = StringBuilder()
        var quoted = false
        var i = 0
        fun endField() { row += field.toString(); field.clear() }
        while (i < text.length) {
            val c = text[i]
            when {
                quoted && c == '"' && text.getOrNull(i + 1) == '"' -> { field.append('"'); i += 1 }
                quoted && c == '"' -> quoted = false
                quoted -> field.append(c)
                c == '"' && field.isEmpty() -> quoted = true
                c == ',' -> endField()
                c == '\n' || c == '\r' -> {
                    endField()
                    if (!(row.size == 1 && row[0].isEmpty())) rows += row
                    row = mutableListOf()
                }
                else -> field.append(c)
            }
            i += 1
        }
        if (field.isNotEmpty() || row.isNotEmpty()) {
            endField()
            rows += row
        }
        return rows
    }
}
