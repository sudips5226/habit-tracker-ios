package app.tinystride.core

import app.tinystride.core.SyncValue.Arr
import app.tinystride.core.SyncValue.Bool
import app.tinystride.core.SyncValue.Null
import app.tinystride.core.SyncValue.Num
import app.tinystride.core.SyncValue.Obj
import app.tinystride.core.SyncValue.Str
import java.time.Instant

/** Quicker than a pattern, for thousands of entries. */
internal fun looksLikeId(s: String): Boolean = s.length == 36 && s.indices.all { i ->
    if (i == 8 || i == 13 || i == 18 || i == 23) s[i] == '-' else s[i] in '0'..'9' || s[i] in 'A'..'F' || s[i] in 'a'..'f'
}

private inline fun <reified T : Enum<T>> named(s: String?): T? = enumValues<T>().firstOrNull { it.name == s }

/**
 * What one phone's saved data (or the record) says, flattened to the record's keys. Comparing the
 * two shows what changed on this phone; writing the difference back brings in what changed on
 * the others. A twin of SyncView.swift.
 */
class SyncView private constructor() {
    /** Habits of the person's own ("h/ID"), log entries and medicines. */
    val items = HashMap<String, SyncValue>()
    /** The note's text by "n/DAY/HABIT" or "p/z/DAY". */
    val notes = HashMap<String, String>()
    val fields = HashMap<String, SyncValue>()
    /** Fields this phone has nothing to say about, such as a period day read from Apple Health. */
    val held = HashSet<String>()

    // MARK: From the saved data

    constructor(data: AppData, includePrivate: Boolean) : this() {
        val keys = HashMap<String, String>()
        for (h in data.habits) {
            val k = habitKey(h) ?: continue
            if (h.id in keys) continue
            keys[h.id] = k
            val base = "h/$k/"
            fields[base + "goal"] = Num(h.goal)
            fields[base + "order"] = num(h.order)
            fields[base + "enabled"] = Bool(h.enabled)
            fields[base + "schedule"] = value(h.schedule)
            if (h.kind == HabitKind.custom) {
                items["h/$k"] = Null
                fields[base + "name"] = Str(h.name)
                fields[base + "icon"] = Str(h.icon)
                fields[base + "color"] = Str(h.color)
                fields[base + "unit"] = Str(h.unit)
                fields[base + "input"] = Str(h.input.name)
                fields[base + "archived"] = Bool(h.archived)
                fields[base + "created"] = num(h.created)
            }
        }
        fields["s/waterUnit"] = Str(data.settings.waterUnit.name)
        fields["s/glassML"] = Num(data.settings.glassML)

        for (e in data.logs) {
            val k = keys[e.habitID] ?: continue
            if (e.note != null) notes["n/${e.day}/$k"] = e.note   // the last one is the day's note
            if (e.value <= 0 || e.source == LogSource.health || !syncsLogs(k)) continue
            val o = hashMapOf<String, SyncValue>("h" to Str(k), "v" to Num(e.value), "t" to num(e.time), "s" to Str(e.source.name))
            if (e.isTotal == true) o["x"] = Bool(true)
            items["l/${e.day}/${e.id}"] = Obj(o)
        }
        if (includePrivate) {
            add(data.medicines)
            add(data.cycle)
        }
    }

    private fun add(meds: MedicineData) {
        val used = HashMap<String, Double>()
        val known = meds.medicines.map { it.id }.toSet()
        for (d in meds.doses) {
            if (d.medicineID !in known) continue
            used[d.medicineID] = (used[d.medicineID] ?: 0.0) + d.stockUsed
            fields["p/x/${d.day}/${d.medicineID}/${d.slot.minutes}"] =
                Obj(mapOf("m" to Str(d.mark.name), "t" to num(d.at), "s" to Str(d.source.name), "u" to Num(d.stockUsed)))
        }
        for (m in meds.medicines) {
            val base = "p/m/${m.id}/"
            items["p/m/${m.id}"] = Null
            fields[base + "name"] = Str(m.name)
            fields[base + "times"] = Arr(m.times.map { num(it.minutes) })
            fields[base + "weekdays"] = value(m.weekdays)
            fields[base + "startDay"] = Str(m.startDay)
            fields[base + "perDose"] = Num(m.perDose)
            fields[base + "unit"] = Str(m.unit)
            // The stock before any marked dose. Marking a dose doesn't change it, so doses marked
            // on two phones both come off, and a refill or a corrected count is one change.
            fields[base + "stock"] = m.stock?.let { Num(tidy(it + (used[m.id] ?: 0.0))) } ?: Null
            fields[base + "warnDaysLeft"] = num(m.warnDaysLeft)
            fields[base + "hideName"] = Bool(m.hideName)
            fields[base + "followUp"] = num(m.followUpMinutes)
            fields[base + "archived"] = Bool(m.archived)
            fields[base + "created"] = num(m.created)
            fields[base + "expiry"] = Str(m.expiry)
            fields[base + "courseDays"] = m.courseDays?.let { num(it) } ?: Null
        }
    }

    private fun add(cycle: CycleData) {
        fields["p/c/enabled"] = Bool(cycle.enabled)
        fields["p/c/cycleLength"] = num(cycle.typicalCycleLength)
        fields["p/c/periodLength"] = num(cycle.typicalPeriodLength)
        fields["p/c/fertileWindow"] = Bool(cycle.showFertileWindow)
        fields["p/c/locked"] = Bool(cycle.requireFaceID)
        for (d in cycle.days) {
            val base = "p/y/${d.day}/"
            if (d.flow != null) {
                if (d.source == CycleSource.health) held += base + "flow" else fields[base + "flow"] = Str(d.flow.name)
            }
            if (d.symptoms.isNotEmpty()) fields[base + "symptoms"] = Arr(d.symptoms.map { it.name }.sorted().map { Str(it) })
            if (d.lhTest != null) fields[base + "lhTest"] = Str(d.lhTest.name)
            if (d.temperature != null) fields[base + "temperature"] = Num(d.temperature)
            if (!d.note.isNullOrEmpty()) notes["p/z/${d.day}"] = d.note
        }
    }

    // MARK: From the record

    /**
     * What the saved data should say. Leaves out anything this version of the app can't show
     * (from a newer version on the other phone); that stays in the record untouched.
     */
    constructor(record: SyncRecord, includePrivate: Boolean) : this() {
        fun field(k: String): SyncValue? = record.fields[k]?.v

        val isTick = HashMap<String, Boolean>()
        for (kind in builtIns) isTick[kind.name] = kind == HabitKind.exercise
        val meds = HashSet<String>()
        for ((k, item) in record.items) {
            if (!item.isThere) continue
            if (k.startsWith("h/")) {
                val id = k.drop(2)
                val input = named<InputType>(field("$k/input")?.text) ?: continue
                if (!looksLikeId(id) || field("$k/name")?.text == null || field("$k/goal")?.double == null) continue
                items[k] = Null
                isTick[id] = input == InputType.tick
            } else if (includePrivate && k.startsWith("p/m/")) {
                val id = k.drop(4)
                if (!looksLikeId(id) || field("$k/name")?.text == null || field("$k/startDay")?.text == null || field("$k/times")?.items == null) continue
                items[k] = Null
                meds += id
            }
        }

        for ((k, f) in record.fields) {
            val p = k.split("/")
            val known = when (p[0]) {
                "h" -> p.size == 3 && p[1] in isTick && isKnownHabitField(p[2], f.v, builtIn = !looksLikeId(p[1]))
                "s" -> (k == "s/waterUnit" && named<WaterUnit>(f.v.text) != null) || (k == "s/glassML" && (f.v.double ?: 0.0) > 0)
                "p" -> includePrivate && p.size >= 3 && isKnownPrivateField(p, f.v, meds)
                else -> false
            }
            if (known) fields[k] = f.v
        }

        // Notes: two written at the same time on two phones are both shown, in the order of their ids.
        val texts = HashMap<String, MutableList<Pair<String, String>>>()
        val groups = HashMap<String, MutableList<Pair<String, SyncValue>>>()
        for ((k, item) in record.items) {
            if (!item.isThere) continue
            val isNote = k.startsWith("n/")
            if (isNote || (includePrivate && k.startsWith("p/z/"))) {
                val text = item.v?.text ?: continue
                val group = k.substringBeforeLast("/")
                if (isNote && group.drop(13) !in isTick) continue
                texts.getOrPut(group) { mutableListOf() } += k.substringAfterLast("/") to text
            } else if (k.startsWith("l/")) {
                val v = item.v ?: continue
                val h = v["h"]?.text ?: continue
                val day = dayOfLog(k) ?: continue
                if (h !in isTick || !syncsLogs(h) || (v["v"]?.double ?: 0.0) <= 0 || v["t"]?.double == null) continue
                groups.getOrPut("$day/$h") { mutableListOf() } += k to v
            }
        }
        for ((group, list) in texts) notes[group] = list.sortedBy { it.first }.joinToString("\n") { it.second }
        for ((group, list) in groups) for ((k, v) in shown(list, isTick[group.drop(11)] ?: false)) items[k] = v
    }

    companion object {
        /** [AppData.syncLink] after a backup is restored on a phone that syncs. */
        const val restored = "restored"

        /** Built-in habits are the same habit on every phone, whatever their ids. */
        val builtIns = listOf(HabitKind.steps, HabitKind.exercise, HabitKind.water, HabitKind.sleep)

        fun habitKey(h: Habit): String? = if (h.kind == HabitKind.custom) h.id else if (h.kind in builtIns) h.kind.name else null

        /** Steps and sleep are counted by each phone, so their numbers never leave it. */
        fun syncsLogs(habitKey: String) = habitKey != HabitKind.steps.name && habitKey != HabitKind.sleep.name

        fun num(n: Int) = Num(n.toDouble())
        fun num(t: Instant) = Num(t.epochSecond.toDouble())
        fun date(v: SyncValue?): Instant? = v?.double?.let { Instant.ofEpochSecond(it.toLong()) }
        fun tidy(x: Double): Double = Math.round(x * 10_000) / 10_000.0

        fun value(days: Set<Int>) = Arr(days.sorted().map { num(it) })
        fun value(s: HabitSchedule) = Obj(mapOf("kind" to Str(s.kind.name), "weekdays" to value(s.weekdays), "times" to num(s.timesPerWeek)))
        fun weekdays(v: SyncValue?): Set<Int>? = v?.items?.mapNotNull { it.int }?.toSet()
        fun schedule(v: SyncValue?): HabitSchedule? {
            val kind = named<HabitSchedule.Kind>(v?.get("kind")?.text) ?: return null
            return HabitSchedule(kind, weekdays(v?.get("weekdays")) ?: return null, v?.get("times")?.int ?: return null)
        }

        /** What a field holds on a phone where nobody has chosen anything yet. */
        val unchosen: Map<String, SyncValue> by lazy { SyncView(Defaults.newData(), includePrivate = true).fields }

        fun dayOfLog(key: String): String? =
            if (key.length == 49 && key.startsWith("l/") && key[12] == '/' && looksLikeId(key.substring(13))) key.substring(2, 12) else null

        /**
         * The entries of one habit on one day that count. Glasses and pages add up. A tick is one
         * tick, also when both phones made it, and of two typed totals the newer one counts.
         */
        internal fun shown(list: List<Pair<String, SyncValue>>, isTick: Boolean): List<Pair<String, SyncValue>> {
            val newest = compareBy<Pair<String, SyncValue>>({ it.second["t"]?.double ?: 0.0 }, { it.first })
            if (isTick) return listOf(list.maxWith(newest))
            val totals = list.filter { it.second["x"]?.flag == true }
            if (totals.size < 2) return list
            val keep = totals.maxWith(newest)
            return list.filter { it.second["x"]?.flag != true || it === keep }
        }

        private fun isKnownHabitField(f: String, v: SyncValue, builtIn: Boolean): Boolean = when (f) {
            "goal" -> (v.double ?: -1.0) >= 0
            "order" -> v.int != null
            "enabled" -> v.flag != null
            "schedule" -> schedule(v) != null
            "name", "icon", "color", "unit" -> !builtIn && v.text != null
            "input" -> !builtIn && named<InputType>(v.text) != null
            "archived" -> !builtIn && v.flag != null
            "created" -> !builtIn && v.double != null
            else -> false
        }

        private fun isMinutes(n: Int?) = n != null && n in 0 until 1440

        private fun isKnownPrivateField(p: List<String>, v: SyncValue, meds: Set<String>): Boolean = when (p[1]) {
            "m" -> p.size == 4 && p[2] in meds && when (p[3]) {
                "name", "startDay", "unit", "expiry" -> v.text != null
                "times" -> v.items?.all { isMinutes(it.int) } ?: false
                "weekdays" -> weekdays(v) != null
                "perDose", "created" -> v.double != null
                "warnDaysLeft", "followUp" -> v.int != null
                "hideName", "archived" -> v.flag != null
                "stock" -> v == Null || v.double != null
                "courseDays" -> v == Null || (v.int ?: 0) > 0
                else -> false
            }
            // Not marked (any more): left out.
            "x" -> p.size == 5 && p[3] in meds && isMinutes(p[4].toIntOrNull()) && named<DoseMark>(v["m"]?.text) != null && v["t"]?.double != null
            "c" -> p.size == 3 && when (p[2]) {
                "enabled", "fertileWindow", "locked" -> v.flag != null
                "cycleLength", "periodLength" -> (v.int ?: 0) > 0
                else -> false
            }
            "y" -> p.size == 4 && when (p[3]) {
                "flow" -> named<Flow>(v.text) != null
                "symptoms" -> !v.items.isNullOrEmpty() && v.items!!.all { named<CycleSymptom>(it.text) != null }
                "lhTest" -> named<LHTest>(v.text) != null
                "temperature" -> v.double != null
                else -> false
            }
            else -> false
        }
    }
}

object SyncJoin {
    /** How the saved data relates to the record. */
    enum class Mode {
        /** The data grew out of the record: whatever is missing was removed here. */
        following,
        /** The first time, or data that lost its link: nothing here says something was removed. */
        first,
        /** A backup was restored on purpose: like first, but what it holds wins and comes back. */
        restored,
    }

    // MARK: What changed on this phone

    /**
     * Writes what changed in [data] into the record. [isNew]: this phone never synced before.
     * [data] itself only changes when two phones turn out to have the same habit or medicine
     * under different ids.
     */
    fun take(data: AppData, record: SyncRecord, mode: Mode, includePrivate: Boolean, clock: SyncClock, device: String, now: Instant,
             onlyPrivate: Boolean = false, isNew: Boolean = false) {
        if (mode != Mode.following) adopt(data, record, habits = !onlyPrivate, medicines = includePrivate)
        fun covers(key: String) = !onlyPrivate || key.startsWith("p/")
        val here = SyncView(data, includePrivate)
        val there = SyncView(record, includePrivate)

        // Entries, by habit and day.
        val recordDays = HashMap<String, MutableList<String>>()
        fun group(key: String, v: SyncValue?): String? {
            val day = SyncView.dayOfLog(key) ?: return null
            return "$day/${v?.get("h")?.text ?: return null}"
        }
        for ((k, i) in record.items) if (i.isThere) group(k, i.v)?.let { recordDays.getOrPut(it) { mutableListOf() } += k }

        if (mode == Mode.following) {
            for ((k, v) in here.items) if (covers(k) && k !in there.items) record.add(k, if (v == Null) null else v)
            val emptied = HashSet<String>()
            for ((k, v) in there.items) if (covers(k) && k !in here.items) {
                record.remove(k)
                group(k, v)?.let { emptied += it }
            }
            // An entry the other phone made for the same tick, or an older typed total, isn't shown
            // here. Unticking or changing the day takes those away too, or they would come back.
            for (g in emptied) for (k in recordDays[g].orEmpty()) if (k !in here.items && k !in there.items) record.remove(k)
        } else {
            val hereDays = HashMap<String, MutableList<Pair<String, SyncValue>>>()
            for ((k, v) in here.items) {
                if (!covers(k)) continue
                val g = group(k, v)
                if (g != null) hereDays.getOrPut(g) { mutableListOf() } += k to v
                else if (k !in record.items || mode == Mode.restored) record.add(k)
            }
            for ((g, list) in hereDays) {
                val theirs = recordDays[g].orEmpty()
                val mine = list.map { it.first }.toSet()
                val others = theirs.filter { it !in mine }
                // A new phone whose day reads the same as on the others, say because both were ticked
                // by hand or filled from an exported file: it counts once.
                if (isNew && others.isNotEmpty() && others.size == theirs.size) {
                    val a = list.sumOf { it.second["v"]?.double ?: 0.0 }
                    val b = theirs.sumOf { record.items[it]?.v?.get("v")?.double ?: 0.0 }
                    if (Math.abs(a - b) < 0.000_1) continue
                }
                // Removed since the backup and written again: the newer entries stay.
                for ((k, v) in list) if (k !in record.items || (mode == Mode.restored && others.isEmpty())) record.add(k, v)
            }
        }

        // Notes.
        val alive = HashMap<String, MutableList<String>>()
        for ((k, i) in record.items) if (i.isThere && (k.startsWith("n/") || k.startsWith("p/z/"))) alive.getOrPut(k.substringBeforeLast("/")) { mutableListOf() } += k
        for (g in here.notes.keys + there.notes.keys) {
            val text = here.notes[g]
            if (!covers(g) || text == there.notes[g]) continue
            val key = text?.let { "$g/${syncHash(it.toByteArray())}" }
            when (mode) {
                Mode.following -> {
                    for (k in alive[g].orEmpty()) if (k != key) record.remove(k)
                    if (key != null) record.add(key, Str(text))
                }
                // Two different notes on one day are both kept.
                Mode.first -> if (key != null && key !in record.items) record.add(key, Str(text))
                Mode.restored -> if (key != null) record.add(key, Str(text))
            }
        }

        // Settings and marks.
        fun choose(k: String, v: SyncValue) { record.fields[k] = SyncField(clock.next(now, device), v) }
        fun fillIn(k: String, v: SyncValue) { record.fields[k] = SyncField(SyncClock.unchosen(device), v) }
        for ((k, v) in here.fields.toSortedMap()) {
            if (!covers(k) || there.fields[k] == v) continue
            val theirs = record.fields[k]
            if (mode == Mode.first) {
                if (SyncView.unchosen[k] == v) { if (theirs == null) fillIn(k, v) }
                else if (theirs == null || SyncClock.isUnchosen(theirs.t)) choose(k, v)
            } else if (k !in there.fields && theirs == null && SyncView.unchosen[k] == v) {
                // A number a fresh install fills in isn't the person's choice.
                fillIn(k, v)
            } else if (mode == Mode.restored && (k.startsWith("p/x/") || k.endsWith("/stock")) && theirs != null && theirs.v != Null) {
                continue   // a dose marked again since the backup, and the stock that goes with the doses
            } else choose(k, v)
        }
        if (mode == Mode.following) for (k in there.fields.keys.sorted()) {
            if (!covers(k) || k in here.fields || k in here.held) continue
            val p = k.split("/")
            // Only a dose's mark and a cycle day's answers can be taken back; the settings of a
            // deleted habit or medicine go with it.
            if (p[0] == "p" && ((p[1] == "x" && "p/m/${p[3]}" in here.items) || p[1] == "y")) choose(k, Null)
        }
    }

    /**
     * Before two phones are joined, the same habit or medicine added on both by hand becomes one,
     * under the id that is already synced, so its history is joined and nothing shows twice.
     */
    private fun adopt(data: AppData, record: SyncRecord, habits: Boolean, medicines: Boolean) {
        val there = SyncView(record, includePrivate = medicines)
        fun same(a: String, b: String?) = b != null && a.trim().lowercase() == b.trim().lowercase()
        if (habits) {
            val local = data.habits.map { it.id }.toSet()
            val free = there.items.keys.filter { it.startsWith("h/") && it.drop(2) !in local }.sorted().toMutableList()
            for (h in data.habits) {
                if (h.kind != HabitKind.custom || "h/${h.id}" in record.items) continue
                val k = free.firstOrNull {
                    same(h.name, there.fields["$it/name"]?.text) && same(h.unit, there.fields["$it/unit"]?.text) && there.fields["$it/input"]?.text == h.input.name
                } ?: continue
                free -= k
                data.renameHabit(h.id, k.drop(2))
            }
        }
        if (!medicines) return
        val local = data.medicines.medicines.map { it.id }.toSet()
        val free = there.items.keys.filter { it.startsWith("p/m/") && it.drop(4) !in local }.sorted().toMutableList()
        val here = SyncView(data, includePrivate = true)
        for (m in data.medicines.medicines) {
            if ("p/m/${m.id}" in record.items) continue
            val k = free.firstOrNull {
                same(m.name, there.fields["$it/name"]?.text) &&
                    listOf("unit", "perDose", "times", "weekdays").all { f -> here.fields["p/m/${m.id}/$f"] == there.fields["$it/$f"] }
            } ?: continue
            free -= k
            data.renameMedicine(m.id, k.drop(4))
        }
    }

    // MARK: Bringing in what changed on the others

    /**
     * Makes the saved data say what the record says. Touches only what differs, so everything
     * that belongs to this phone (steps, reminders, Pro) stays as it is.
     */
    fun bring(record: SyncRecord, data: AppData, includePrivate: Boolean) {
        val there = SyncView(record, includePrivate)
        val here = SyncView(data, includePrivate)
        bringHabits(there, here, data)
        if (!includePrivate) return
        bringMedicines(there, here, data)
        bringCycle(there, here, data)
    }

    private fun bringHabits(there: SyncView, here: SyncView, data: AppData) {
        var changed = false
        for (k in here.items.keys) if (k.startsWith("h/") && k !in there.items) {
            data.deleteHabit(k.drop(2))
            data.buddy = data.buddy.copy(sharedHabits = data.buddy.sharedHabits - k.drop(2))
        }
        for (k in there.items.keys) if (k.startsWith("h/") && k !in here.items) {
            val input = named<InputType>(there.fields["$k/input"]?.text) ?: continue
            data.habits += Habit(id = k.drop(2), kind = HabitKind.custom, name = "", icon = "star.fill", color = HabitColor.purple.name,
                goal = 1.0, unit = "", input = input)
            changed = true
        }
        data.habits = data.habits.map { old ->
            val key = SyncView.habitKey(old) ?: return@map old
            val isNew = old.kind == HabitKind.custom && "h/$key" !in here.items
            fun field(f: String): SyncValue? = there.fields["h/$key/$f"]?.takeIf { isNew || here.fields["h/$key/$f"] != it }
            var h = old
            field("goal")?.double?.let { h = h.copy(goal = it) }
            field("order")?.int?.let { h = h.copy(order = it); changed = true }
            field("enabled")?.flag?.let { h = h.copy(enabled = it) }
            SyncView.schedule(field("schedule"))?.let { h = h.copy(schedule = it) }
            if (h.kind == HabitKind.custom) {
                field("name")?.text?.let { h = h.copy(name = it) }
                field("icon")?.text?.let { h = h.copy(icon = it) }
                field("color")?.text?.let { h = h.copy(color = it) }
                field("unit")?.text?.let { h = h.copy(unit = it) }
                named<InputType>(field("input")?.text)?.let { h = h.copy(input = it) }
                SyncView.date(field("created"))?.let { h = h.copy(created = it) }
                field("archived")?.flag?.let { on ->
                    h = h.copy(archived = on)
                    if (on) data.reminders = data.reminders.map { if (it.habitID == h.id) it.copy(isOn = false) else it }
                }
            }
            h
        }
        // Both phones list habits with the same place in the same order.
        if (changed) data.habits = data.habits.sortedWith(compareBy({ it.order }, { SyncView.habitKey(it) ?: "" }))
        named<WaterUnit>(there.fields["s/waterUnit"]?.text)?.let { data.settings = data.settings.copy(waterUnit = it) }
        there.fields["s/glassML"]?.double?.let { data.settings = data.settings.copy(glassML = it) }

        // Entries.
        val ids = HashMap<String, String>()
        for (h in data.habits) SyncView.habitKey(h)?.let { ids[it] = h.id }
        val gone = here.items.keys.filter { it.startsWith("l/") && it !in there.items }.toSet()
        if (gone.isNotEmpty()) data.logs = data.logs.filter { "l/${it.day}/${it.id}" !in gone }
        val new = there.items.mapNotNull { (k, v) ->
            if (k in here.items) return@mapNotNull null
            val day = SyncView.dayOfLog(k) ?: return@mapNotNull null
            LogEntry(id = k.substring(13), habitID = ids[v["h"]?.text] ?: return@mapNotNull null, day = day, value = v["v"]?.double ?: return@mapNotNull null,
                time = SyncView.date(v["t"]) ?: return@mapNotNull null, source = named<LogSource>(v["s"]?.text) ?: LogSource.app,
                isTotal = if (v["x"]?.flag == true) true else null)
        }
        // In the order they were logged, so Undo takes back the newest.
        if (new.isNotEmpty()) data.logs = (data.logs + new).sortedBy { it.time }

        // Notes, after the entries they hang on have come and gone.
        val now = SyncView(data, includePrivate = false).notes
        val wrong = (now.keys + there.notes.keys).filter { it.startsWith("n/") && now[it] != there.notes[it] }.associateWith { there.notes[it] }
        if (wrong.isNotEmpty()) {
            val keys = ids.entries.associate { it.value to it.key }
            fun group(e: LogEntry) = keys[e.habitID]?.let { "n/${e.day}/$it" }
            val last = HashMap<String, Int>()
            data.logs.forEachIndexed { i, e -> group(e)?.let { if (it in wrong) last[it] = i } }
            val logs = data.logs.mapIndexed { i, e ->
                val g = group(e)
                if (g == null || g !in wrong) e else e.copy(note = if (last[g] == i) wrong[g] else null)
            }.filterNot { it.value == 0.0 && it.note == null && group(it) in wrong }.toMutableList()
            for ((g, text) in wrong) {
                if (text == null || g in last) continue
                logs += LogEntry(habitID = ids[g.drop(13)] ?: continue, day = g.substring(2, 12), value = 0.0, note = text)
            }
            data.logs = logs
        }
        Defaults.ensureBuiltIns(data)
    }

    private fun bringMedicines(there: SyncView, here: SyncView, data: AppData) {
        val meds = data.medicines
        for (k in here.items.keys) if (k.startsWith("p/m/") && k !in there.items) {
            meds.medicines = meds.medicines.filter { it.id != k.drop(4) }
            meds.doses = meds.doses.filter { it.medicineID != k.drop(4) }
        }
        var added = false
        for (k in there.items.keys) if (k.startsWith("p/m/") && k !in here.items) {
            // Reminders belong to each phone, so a dose isn't rung for on both.
            meds.medicines += Medicine(id = k.drop(4), name = "", startDay = "", remind = false)
            added = true
        }
        // Dose marks.
        val gone = here.fields.filter { (k, v) -> k.startsWith("p/x/") && there.fields[k] != v }.keys
        if (gone.isNotEmpty()) meds.doses = meds.doses.filter { "p/x/${it.day}/${it.medicineID}/${it.slot.minutes}" !in gone }
        meds.doses += there.fields.toSortedMap().mapNotNull { (k, v) ->
            if (!k.startsWith("p/x/") || here.fields[k] == v) return@mapNotNull null
            val p = k.split("/")
            DoseLog(medicineID = p[3], day = p[2], slot = TimeOfDay.ofMinutes(p[4].toInt()), mark = named<DoseMark>(v["m"]?.text) ?: return@mapNotNull null,
                at = SyncView.date(v["t"]) ?: return@mapNotNull null, source = named<LogSource>(v["s"]?.text) ?: LogSource.app, stockUsed = v["u"]?.double ?: 0.0)
        }
        // Settings, then the stock from the doses that are marked now.
        val used = HashMap<String, Double>()
        for (d in meds.doses) used[d.medicineID] = (used[d.medicineID] ?: 0.0) + d.stockUsed
        meds.medicines = meds.medicines.map { old ->
            val base = "p/m/${old.id}/"
            fun field(f: String): SyncValue? = there.fields[base + f]?.takeIf { here.fields[base + f] != it }
            var m = old
            field("name")?.text?.let { m = m.copy(name = it) }
            field("times")?.items?.let { t -> m = m.copy(times = t.mapNotNull { it.int }.map { TimeOfDay.ofMinutes(it) }.sorted()) }
            SyncView.weekdays(field("weekdays"))?.let { m = m.copy(weekdays = it) }
            field("startDay")?.text?.let { m = m.copy(startDay = it) }
            field("perDose")?.double?.let { m = m.copy(perDose = it) }
            field("unit")?.text?.let { m = m.copy(unit = it) }
            field("warnDaysLeft")?.int?.let { m = m.copy(warnDaysLeft = it) }
            field("hideName")?.flag?.let { m = m.copy(hideName = it) }
            field("followUp")?.int?.let { m = m.copy(followUpMinutes = it) }
            field("archived")?.flag?.let { m = m.copy(archived = it) }
            SyncView.date(field("created"))?.let { m = m.copy(created = it) }
            field("expiry")?.text?.let { m = m.copy(expiry = it) }
            field("courseDays")?.let { m = m.copy(courseDays = it.int) }
            there.fields[base + "stock"]?.let { v -> m = m.copy(stock = v.double?.let { SyncView.tidy(it - (used[m.id] ?: 0.0)) }) }
            m
        }
        if (added) meds.medicines = meds.medicines.sortedWith(compareBy({ it.created }, { it.id }))
    }

    private fun bringCycle(there: SyncView, here: SyncView, data: AppData) {
        val cycle = data.cycle
        there.fields["p/c/enabled"]?.flag?.let { cycle.enabled = it }
        there.fields["p/c/cycleLength"]?.int?.let { cycle.typicalCycleLength = it }
        there.fields["p/c/periodLength"]?.int?.let { cycle.typicalPeriodLength = it }
        there.fields["p/c/fertileWindow"]?.flag?.let { cycle.showFertileWindow = it }
        there.fields["p/c/locked"]?.flag?.let { cycle.requireFaceID = it }

        val days = sortedSetOf<String>()
        for (k in here.fields.keys + there.fields.keys) {
            if (!k.startsWith("p/y/") || here.fields[k] == there.fields[k]) continue
            // A day Apple Health filled in stays as it is unless the other phone logged that day itself.
            if (k !in there.fields && k in here.held) continue
            days += k.substring(4, 14)
        }
        for (g in here.notes.keys + there.notes.keys) if (g.startsWith("p/z/") && here.notes[g] != there.notes[g]) days += g.drop(4)
        for (day in days) {
            var e = cycle.entry(day) ?: CycleDay(day)
            fun field(f: String) = there.fields["p/y/$day/$f"]
            val flow = named<Flow>(field("flow")?.text)
            if (flow != null) e = e.copy(flow = flow, source = CycleSource.app)
            else if ("p/y/$day/flow" !in here.held) e = e.copy(flow = null)
            cycle.set(e.copy(symptoms = field("symptoms")?.items.orEmpty().mapNotNull { named<CycleSymptom>(it.text) }.toSet(),
                lhTest = named<LHTest>(field("lhTest")?.text), temperature = field("temperature")?.double, note = there.notes["p/z/$day"]), fromHealth = true)
        }
    }
}

/** Gives a habit another id, everywhere it's used. */
internal fun AppData.renameHabit(old: String, new: String) {
    habits = habits.map { if (it.id == old) it.copy(id = new) else it }
    logs = logs.map { if (it.habitID == old) it.copy(habitID = new) else it }
    snapshots = snapshots.map { if (it.habitID == old) it.copy(habitID = new) else it }
    reminders = reminders.map { if (it.habitID == old) it.copy(habitID = new) else it }
    timers = timers.map { if (it.habitID == old) it.copy(habitID = new) else it }
    if (old in buddy.sharedHabits) buddy = buddy.copy(sharedHabits = buddy.sharedHabits - old + new)
}

internal fun AppData.renameMedicine(old: String, new: String) {
    medicines.medicines = medicines.medicines.map { if (it.id == old) it.copy(id = new) else it }
    medicines.doses = medicines.doses.map { if (it.medicineID == old) it.copy(medicineID = new) else it }
}
