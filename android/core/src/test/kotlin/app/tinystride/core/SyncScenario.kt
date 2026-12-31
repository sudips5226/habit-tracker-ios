package app.tinystride.core

import java.io.File
import java.time.Instant
import java.util.UUID
import kotlinx.serialization.Serializable

/** A drive that is a folder, so two programs can share it. */
class FolderDrive(private val folder: File) : SyncDrive {
    init { folder.mkdirs() }
    private fun remote(id: String, d: ByteArray) = SyncRemoteFile(id, id.substringBefore("~"), syncHash(d))
    override fun list() = folder.list()!!.sorted().map { remote(it, File(folder, it).readBytes()) }
    override fun read(id: String): ByteArray = File(folder, id).let { if (it.exists()) it.readBytes() else throw SyncFailure(SyncProblem.notFound) }
    override fun create(name: String, data: ByteArray): SyncRemoteFile {
        val id = "$name~${UUID.randomUUID().toString().take(8)}"
        File(folder, id).writeBytes(data)
        return remote(id, data)
    }
    override fun replace(id: String, data: ByteArray): SyncRemoteFile {
        if (!File(folder, id).exists()) throw SyncFailure(SyncProblem.notFound)
        File(folder, id).writeBytes(data)
        return remote(id, data)
    }
    override fun delete(id: String) { if (!File(folder, id).delete()) throw SyncFailure(SyncProblem.notFound) }
}

/** Google Drive as a list in memory, with a switch for losing the connection. */
class FakeDrive : SyncDrive {
    class Offline : Exception()
    val files = LinkedHashMap<String, Pair<String, ByteArray>>()
    /** The day a file was last sent, where a test cares. */
    val days = HashMap<String, String>()
    private var count = 0
    var failAfterWrites: Int? = null

    private fun write() { failAfterWrites?.let { if (it <= 0) throw Offline(); failAfterWrites = it - 1 } }
    private fun remote(id: String) = files.getValue(id).let { SyncRemoteFile(id, it.first, syncHash(it.second), days[id]) }
    override fun list() = files.keys.map { remote(it) }
    override fun read(id: String) = files[id]?.second ?: throw SyncFailure(SyncProblem.notFound)
    override fun create(name: String, data: ByteArray): SyncRemoteFile {
        write()
        val id = "f${++count}"
        files[id] = name to data
        return remote(id)
    }
    override fun replace(id: String, data: ByteArray): SyncRemoteFile {
        write()
        files[id] = (files[id] ?: throw SyncFailure(SyncProblem.notFound)).first to data
        return remote(id)
    }
    override fun delete(id: String) { files.remove(id) ?: throw SyncFailure(SyncProblem.notFound) }
}

/** One phone in a story. A twin of ScenarioPhone in SyncScenario.swift. */
class ScenarioPhone(private val folder: File, private val number: Int) {
    @Serializable
    data class Extra(val step: Int = 0, val backup: String? = null)

    private val store = HabitFileStore(folder)
    var data = store.load()
    var state = File(folder, "sync.json").let { if (it.exists()) SyncState.decode(it.readText()) else SyncState("a", "", "phone000000$number", includePrivate = true) }
    private var extra = File(folder, "extra.json").let { if (it.exists()) Codec.json.decodeFromString(Extra.serializer(), it.readText()) else Extra() }
    private var step = extra.step

    fun save() {
        store.save(data)
        File(folder, "sync.json").writeText(state.encoded())
        File(folder, "extra.json").writeText(Codec.json.encodeToString(Extra.serializer(), extra.copy(step = step)))
    }

    private val now: Instant get() = Instant.ofEpochSecond(1_798_700_000L + step * 10 + listOf(0, 7201, -3598)[number])

    private fun habit(name: String): Habit? = data.habits.firstOrNull { it.kind.name == name && name != "custom" }
        ?: data.habits.firstOrNull { it.kind == HabitKind.custom && it.name == name }
    private fun medicine(name: String) = data.medicines.medicines.firstOrNull { it.name == name }
    private fun edit(name: String, change: (Habit) -> Habit) { habit(name)?.let { data.updateHabit(it.id, change) } }

    fun act(what: String, a: List<String>, step: Int, drive: SyncDrive) {
        this.step = step
        data = data.copyForChange()
        val known = data.logs.map { it.id }.toSet()
        when (what) {
            "sync" -> {
                val incoming = SyncEngine.fetch(state, drive)
                SyncEngine.join(incoming, state, data, now)
                SyncEngine.send(state, drive)
            }
            "glass" -> data.logGlassOfWater(a[0], LogSource.app)
            "undo" -> habit(a[0])?.let { data.undoLast(it.id, a[1]) }
            "tick" -> habit(a[0])?.let { data.toggleTick(it.id, a[1]) }
            "add" -> habit(a[0])?.let { data.log(it.id, a[2].toDouble(), a[1]) }
            "total" -> habit(a[0])?.let { data.setTotal(it.id, a[1], a[2].toDouble()) }
            "note" -> habit(a[0])?.let { data.setNote(it.id, a[1], a[2]) }
            "goal" -> edit(a[0]) { it.copy(goal = a[1].toDouble()) }
            "rename" -> edit(a[0]) { it.copy(name = a[1]) }
            "enable" -> edit(a[0]) { it.copy(enabled = a[1] == "on") }
            "days" -> edit(a[0]) { it.copy(schedule = HabitSchedule.on(a[1].split(",").map { d -> d.toInt() }.toSet())) }
            "week" -> edit(a[0]) { it.copy(schedule = HabitSchedule.perWeek(a[1].toInt())) }
            "glassML" -> data.settings = data.settings.copy(glassML = a[0].toDouble())
            "habit" -> {
                data.settings = data.settings.copy(proUnlocked = true)
                data.addCustomHabit(a[0], "star.fill", HabitColor.teal, InputType.valueOf(a[1]), 10.0, "x", now)
            }
            "delete" -> habit(a[0])?.let { data.deleteHabit(it.id) }
            "archive" -> habit(a[0])?.let { data.archiveHabit(it.id) }
            "unarchive" -> habit(a[0])?.let { data.unarchiveHabit(it.id) }
            "steps" -> habit("steps")?.let { data.setSnapshot(it.id, a[0], a[1].toDouble(), at = now) }
            "medicine" -> data.medicines.medicines += Medicine(name = a[0], times = listOf(TimeOfDay(8), TimeOfDay(20, 30)), startDay = "2026-12-01",
                perDose = 0.5, stock = a[1].toDoubleOrNull(), created = now)
            "taken", "skipped" -> medicine(a[0])?.let { data.medicines.mark(it.id, a[1], TimeOfDay.ofMinutes(a[2].toInt()), DoseMark.valueOf(what), now) }
            "unmark" -> medicine(a[0])?.let { data.medicines.undo(it.id, a[1], TimeOfDay.ofMinutes(a[2].toInt())) }
            "refill" -> medicine(a[0])?.let { data.medicines.refill(it.id, a[1].toDouble()) }
            "course" -> medicine(a[0])?.let { m -> data.medicines.medicines = data.medicines.medicines.map { if (it.id == m.id) it.copy(courseDays = a[1].toIntOrNull()) else it } }
            "deleteMedicine" -> medicine(a[0])?.let { m ->
                data.medicines.medicines = data.medicines.medicines.filter { it.id != m.id }
                data.medicines.doses = data.medicines.doses.filter { it.medicineID != m.id }
            }
            "cycle" -> data.cycle.enabled = a[0] == "on"
            "period" -> data.cycle.startPeriod(a[0], "2027-12-31")
            "noPeriod" -> data.cycle.removePeriod(a[0])
            "cycleDay" -> data.cycle.set((data.cycle.entry(a[0]) ?: CycleDay(a[0])).copy(
                symptoms = a[1].split(",").filter { it.isNotEmpty() }.map { CycleSymptom.valueOf(it) }.toSet(),
                temperature = a[2].toDoubleOrNull(), note = a[3].ifEmpty { null }))
            "backup" -> extra = extra.copy(backup = Backup.make(data, now))
            "restore" -> extra.backup?.let {
                SyncEngine.join(SyncEngine.Incoming(), state, data, now)
                data = Backup.restore(Backup.read(it), data)
            }
            "lose" -> {
                SyncEngine.join(SyncEngine.Incoming(), state, data, now)
                data = Defaults.newData()
            }
            "older" -> data.syncLink = null
            else -> error("Unknown line: $what")
        }
        if (what == "sync" || what == "restore" || what == "lose") return
        data.logs = data.logs.map { if (it.id in known) it else it.copy(time = now) }
    }

    /** Everything that should be the same on every phone, without the random ids. */
    fun summary(): List<String> {
        fun n(d: Double) = "%.4f".format(java.util.Locale.ROOT, d)
        val index = DayIndex(data)
        val out = mutableListOf("glass ${n(data.settings.glassML)} ${data.settings.waterUnit}")
        for (h in data.habits.sortedWith(compareBy({ it.kind.name }, { it.name }, { it.created }))) {
            out += "habit ${h.kind} ${h.name} ${n(h.goal)} ${h.enabled} ${h.archived} ${h.order} ${h.schedule.kind} ${h.schedule.weekdays.sorted()} ${h.schedule.timesPerWeek}"
            if (h.kind == HabitKind.steps || h.kind == HabitKind.sleep) continue
            for (d in data.logs.filter { it.habitID == h.id && (it.value > 0 || it.note != null) }.map { it.day }.toSortedSet()) {
                out += "  $d ${n(index.manualTotal(h.id, d))} ${data.logs.count { it.habitID == h.id && it.day == d && it.value > 0 }} ${data.note(h.id, d)?.replace("\n", "/") ?: "-"}"
            }
        }
        for (m in data.medicines.medicines.sortedWith(compareBy({ it.name }, { it.created }))) {
            out += "medicine ${m.name} ${m.times.map { it.minutes }} ${m.stock?.let { n(it) } ?: "-"} ${m.courseDays ?: "-"} ${m.weekdays.sorted()}"
            for (d in data.medicines.doses.filter { it.medicineID == m.id }.sortedWith(compareBy({ it.day }, { it.slot }))) {
                out += "  ${d.day} ${d.slot.minutes} ${d.mark} ${d.at.epochSecond} ${n(d.stockUsed)}"
            }
        }
        out += "cycle ${data.cycle.enabled}"
        for (d in data.cycle.days) {
            out += "  ${d.day} ${d.flow ?: "-"} ${d.symptoms.map { it.name }.sorted().map { "\"$it\"" }} ${d.temperature?.let { n(it) } ?: "-"} ${d.note?.replace("\n", "/") ?: "-"}"
        }
        return out
    }
}

object SyncScenario {
    /** Carries out lines (their place in the story, and the line) on the phones and the drive in [root]. */
    fun act(lines: List<Pair<Int, String>>, root: File) {
        // The folder, or the local Supabase when both.py --server made an account there for this story.
        val server = System.getenv("STORY_SERVER")
        val drive = if (server == null) FolderDrive(File(root, "drive")) else SyncSession.decode(System.getenv("STORY_SESSION")).let {
            LockedDrive(SyncClient(SyncServer(server, "test"), it, DesktopWeb), SyncLock.of("7KQ2M4XW9PC0DE5TART1", it.user))
        }
        for ((step, line) in lines) {
            val p = line.split(" ", limit = 3)
            val phone = ScenarioPhone(File(root, "phone${p[0]}"), p[0].toInt())
            phone.act(p[1], if (p.size > 2) p[2].split("|") else emptyList(), step, drive)
            phone.save()
        }
    }

    fun show(root: File): List<String> = (0..2).flatMap { n ->
        File(root, "phone$n").let { if (it.exists()) listOf("phone $n") + ScenarioPhone(it, n).summary() else emptyList() }
    }
}

/** For android/interop/both.py: the same words as the Swift tool's "act" and "show". */
fun main(args: Array<String>) {
    val root = File(args[1])
    when (args[0]) {
        "act" -> SyncScenario.act(generateSequence(::readLine).map { it.split("\t", limit = 2).let { p -> p[0].toInt() to p[1] } }.toList(), root)
        "show" -> println(SyncScenario.show(root).joinToString("\n"))
    }
}
