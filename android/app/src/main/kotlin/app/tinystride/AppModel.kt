package app.tinystride

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.tinystride.core.*
import app.tinystride.phone.PhonePrefs
import app.tinystride.phone.Reminders
import app.tinystride.phone.Syncing
import app.tinystride.phone.WaterTile
import app.tinystride.widget.Widgets
import java.io.File
import java.time.Instant
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The stored data and every change to it, for the screens, widgets, notifications and the
 * Quick Settings tile alike. They all run in one process, so the copy in memory is always
 * the newest; each change is written to the file right after, on one background thread.
 */
object AppModel : SyncHost {
    private lateinit var app: Context
    private lateinit var store: HabitFileStore
    private val writer = Executors.newSingleThreadExecutor()
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var reschedule: Job? = null

    private data class State(val data: AppData, val index: DayIndex)

    private var state by mutableStateOf(State(AppData.empty(), DayIndex(AppData.empty())))
    val data: AppData get() = state.data
    val index: DayIndex get() = state.index

    /** Changes at midnight while the app is open. */
    var today by mutableStateOf(DayKey.key(Instant.now()))
        private set
    var saveError by mutableStateOf<String?>(null)
        private set

    /** Sample data for pictures (debug builds only): nothing is saved and nothing is scheduled. */
    var isDemo = false
        private set

    fun start(context: Context) {
        app = context.applicationContext
        store = HabitFileStore(File(app.filesDir, "Data"))
        set(store.load())
    }

    /** Shows [sample] instead of the saved data. */
    fun demo(sample: AppData, day: String = DayKey.key(Instant.now())) {
        isDemo = true
        today = day
        set(sample)
    }

    @Synchronized
    private fun set(new: AppData) {
        state = State(new, DayIndex(new))
    }

    // MARK: Changing

    @Synchronized
    fun change(edit: AppData.() -> Unit) {
        noticeDay()
        val fresh = data.copyForChange()
        fresh.edit()
        put(fresh)
        Syncing.soon()
    }

    /** What came from the person's other phone, joined with the newest data here. */
    @Synchronized
    override fun edit(work: (AppData) -> Boolean, saved: () -> Unit) {
        if (isDemo) return
        val fresh = data.copyForChange()
        if (work(fresh)) put(fresh, saved) else writer.execute { if (saveError == null) saved() }
    }

    private fun put(fresh: AppData, saved: () -> Unit = {}) {
        set(fresh)
        if (isDemo) return
        writer.execute {
            saveError = try {
                store.save(fresh)
                saved()
                null
            } catch (e: java.io.IOException) {
                "Couldn't save. The phone may be out of space."
            }
        }
        rescheduleSoon()
        scope.launch {
            Widgets.update(app)
            WaterTile.refresh(app)
        }
    }

    /** Waits until everything changed so far is in the file. For receivers, whose process may end next. */
    fun flush() {
        writer.submit {}.get(5, TimeUnit.SECONDS)
    }

    /** Moves on to the new day after midnight. True when it did. */
    fun noticeDay(): Boolean {
        if (isDemo) return false
        val now = DayKey.key(Instant.now())
        if (now == today) return false
        today = now
        return true
    }

    /** Plans every waiting reminder again, a moment after the last of several quick changes. */
    fun rescheduleSoon() {
        if (isDemo) return
        reschedule?.cancel()
        reschedule = scope.launch {
            delay(400)
            Reminders.schedule(app)
        }
    }

    // MARK: Reading

    val habits: List<Habit> get() = data.activeHabits
    val isPro: Boolean get() = data.settings.proUnlocked
    val medicines: MedicineData get() = data.medicines
    val cycle: CycleData get() = data.cycle
    val cycleStats: CycleStats get() = CycleStats.of(data.cycle, today)

    fun habit(id: String): Habit? = data.habits.firstOrNull { it.id == id }
    fun status(habit: Habit, day: String = today): HabitDayStatus = index.status(habit, day)
    fun streak(habit: Habit): Int = index.streak(habit, today, data.settings.weekStartsOn)
    fun detail(habit: Habit): String = data.detail(habit, status(habit), index, today, today)
    fun scheduleDay(habit: Habit): ScheduleDay = index.scheduleDay(habit, today, today, data.settings.weekStartsOn)
    fun isPlanned(habit: Habit, day: String = today): Boolean = data.isPlanned(habit, day, index, today)

    /** Shown once any medicine has been added, the way Cycle shows once it's on. */
    val showsMedicines: Boolean get() = data.medicines.active.isNotEmpty()

    /** Habits that can be filled in by the phone. */
    val healthKinds = setOf(HabitKind.steps, HabitKind.exercise, HabitKind.sleep)
    val usesHealth: Boolean get() = data.habits.any { it.kind in healthKinds && it.source == HabitSource.health }

    val progressNote: String?
        get() = if (data.settings.showProgressNote) ProgressNote.note(data, today) else null

    val dailyLine: String?
        get() = if (data.settings.showDailyLine) DailyLines.line(today, data.settings.dailyLineStart ?: today) else null

    /** Line 1 falls on the first day a line is shown. */
    fun startDailyLines() {
        if (data.settings.dailyLineStart == null) settings { it.copy(dailyLineStart = today) }
    }

    // MARK: Habits

    /** What a card's round button does. */
    enum class Tap { toggle, addWater, addOne, setAmount, timer, none }

    fun tap(habit: Habit): Tap = when (habit.kind) {
        HabitKind.water -> Tap.addWater
        HabitKind.steps, HabitKind.sleep -> if (habit.source == HabitSource.health) Tap.none else Tap.setAmount
        HabitKind.exercise, HabitKind.diet -> Tap.toggle
        HabitKind.devTime -> Tap.timer
        HabitKind.custom -> when (habit.input) {
            InputType.tick -> Tap.toggle
            InputType.count -> Tap.addOne
            InputType.duration -> Tap.setAmount
        }
    }

    /** An untick by hand can't cancel a workout or a minutes goal the phone's health data shows. */
    fun exerciseDoneByPhone(habit: Habit): Boolean {
        if (habit.kind != HabitKind.exercise || habit.source != HabitSource.health) return false
        val reading = index.snapshot(habit.id, today) ?: return false
        return reading.workout || (habit.goal > 0 && reading.total >= habit.goal)
    }

    fun toggle(habit: Habit) = change { toggleTick(habit.id, today) }
    fun addWater(source: LogSource = LogSource.app) = change { logGlassOfWater(today, source) }
    fun addOne(habit: Habit) = change { log(habit.id, 1.0, today) }
    fun undoLast(habit: Habit) = change { undoLast(habit.id, today) }
    fun setTotal(habit: Habit, value: Double) = change { setTotal(habit.id, today, value) }
    fun note(habit: Habit): String? = data.note(habit.id, today)
    fun setNote(habit: Habit, text: String) = change { setNote(habit.id, today, text) }
    fun update(habit: Habit) = change { updateHabit(habit.id) { habit } }
    fun setEnabled(kind: HabitKind, on: Boolean) = change { habit(kind)?.let { h -> updateHabit(h.id) { it.copy(enabled = on) } } }
    fun setGoal(id: String, goal: Double) = change { updateHabit(id) { it.copy(goal = maxOf(goal, 1.0)) } }
    fun setSchedule(habit: Habit, schedule: HabitSchedule) = change { updateHabit(habit.id) { it.copy(schedule = schedule) } }
    fun startOrStopTimer(habit: Habit) = change { if (timer(habit.id) == null) startTimer(habit.id) else stopTimer(habit.id) }
    fun cancelTimer(habit: Habit) = change { timers = timers.filter { it.habitID != habit.id } }

    fun addHabit(name: String, icon: String, color: HabitColor, input: InputType, goal: Double, unit: String,
                 schedule: HabitSchedule) = change {
        addCustomHabit(name, icon, color, input, goal, unit)?.let { h ->
            updateHabit(h.id) { it.copy(schedule = schedule.effective) }
        }
    }

    fun archive(habit: Habit) = change { archiveHabit(habit.id) }
    fun delete(habit: Habit) = change { deleteHabit(habit.id) }

    /** Brings an archived habit back. False at the free limit. */
    fun unarchive(habit: Habit): Boolean {
        var ok = false
        change { ok = unarchiveHabit(habit.id) }
        return ok
    }

    fun settings(edit: (AppSettings) -> AppSettings) = change { settings = edit(settings) }

    fun setPro(on: Boolean) {
        if (isPro != on) settings { it.copy(proUnlocked = on) }
    }

    // MARK: Reminders

    fun reminder(kind: ReminderKind): Reminder? = data.reminders.firstOrNull { it.kind == kind }
    fun update(reminder: Reminder) = change { updateReminder(reminder.id) { reminder } }

    // MARK: Medicines

    fun mark(dose: Dose, mark: DoseMark) = change { medicines.mark(dose.medicine.id, dose.day, dose.slot, mark) }
    fun undo(dose: Dose) = change { medicines.undo(dose.medicine.id, dose.day, dose.slot) }

    // MARK: Cycle

    /** Offered for a few seconds after a change to the period log. */
    class CycleUndo(val message: String, val change: CycleChange)

    var cycleUndo by mutableStateOf<CycleUndo?>(null)
        private set

    fun cycle(edit: CycleData.() -> Unit) = change { cycle.edit() }

    fun startPeriod(day: String) {
        var done: CycleChange? = null
        cycle { done = startPeriod(day, today) }
        done?.takeIf { it.days.isNotEmpty() }?.let { offerUndo("Period start logged", it) }
    }

    fun removePeriod(day: String) {
        var done: CycleChange? = null
        cycle { done = removePeriod(day) }
        done?.let { offerUndo("Period removed", it) }
    }

    fun undoCycleChange() {
        val offer = cycleUndo ?: return
        cycleUndo = null
        cycle { undo(offer.change) }
    }

    private fun offerUndo(message: String, change: CycleChange) {
        val offer = CycleUndo(message, change)
        cycleUndo = offer
        scope.launch {
            delay(8_000)
            if (cycleUndo === offer) cycleUndo = null
        }
    }

    // MARK: Backup

    fun restore(backup: AppData) = change {
        Syncing.beforeRestore(this)
        val new = Backup.restore(backup, this)
        version = new.version
        habits = new.habits
        logs = new.logs
        snapshots = new.snapshots
        reminders = new.reminders
        settings = new.settings
        timers = new.timers
        cycle = new.cycle
        buddy = new.buddy
        medicines = new.medicines
        syncLink = new.syncLink
    }

    /** Adds the CSV's history to days that have nothing logged yet. */
    fun importCSV(text: String): CSVImport.Result {
        // Read into a copy first, so a file that turns out to be something else changes nothing.
        CSVImport.merge(text, data.copyForChange())
        var result = CSVImport.Result()
        change { result = CSVImport.merge(text, this) }
        return result
    }

    /** True after restoring an iPhone backup: habits expect health data this phone isn't reading yet. */
    val needsStepSource: Boolean
        get() = usesHealth && !isDemo && PhonePrefs.of(app).let { !it.countSteps && !it.healthConnect }
}
