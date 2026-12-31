import Foundation
import Observation
import BackgroundTasks
import HabitCore
import WidgetKit

/// The app's state: the stored data, today's day, and the actions the screens call.
/// Every change loads the newest file first, so a glass logged from a widget or
/// Siri isn't lost, then saves and re-plans the reminders.
@MainActor
@Observable
final class AppModel: SyncHost {
    static let shared = AppModel()
    static let refreshTaskID = "app.tinystride.refresh"

    private(set) var data: AppData
    private(set) var index: DayIndex
    private(set) var today: String
    var healthMessage: String?
    var notificationsDenied = false
    var alarmsDenied = false
    var isRefreshingHealth = false
    var saveError: String?
    /// Set when the Sunday look-back reminder is tapped; RootView shows it as a sheet.
    var showLookBack = false
    /// The open tab: 0 Today, 4 Insights, 5 Medicines, 3 Cycle, 1 Reminders.
    var tab: Int = {
        switch AppModel.screenshotScreen {
        case "reminders": return 1
        case "cycle": return 3
        case "insights": return 4
        case "medicines": return 5
        default: return 0
        }
    }()
    /// Settings opens as a sheet from the gear at the top right of each tab.
    var showSettings = ["settings", "buddy", "sync", "synccode", "syncoff"].contains(AppModel.screenshotScreen ?? "")
    /// Medicines read from a shared file, waiting for the person to check each one.
    var importedMedicines: [Medicine]?
    var importProblem: String?

    /// Opens a .tinystride medicine file sent from another phone. Nothing is saved here:
    /// the review sheet shows what's inside, and each medicine is saved only after it's checked.
    func openMedicineFile(_ url: URL) {
        guard url.pathExtension.lowercased() == MedicineShare.fileExtension else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= MedicineShare.maxBytes else { throw MedicineShare.Problem.tooBig }
            let data = try Data(contentsOf: url)
            importedMedicines = try MedicineShare.read(data, today: today)
            importProblem = nil
        } catch let problem as MedicineShare.Problem {
            importedMedicines = nil
            importProblem = problem.message
        } catch {
            importedMedicines = nil
            importProblem = MedicineShare.Problem.damaged.message
        }
    }

    /// The + menu's "Medicine" choice: the photo or typed entry, as on the Medicines tab.
    var showAddMedicine = false

    /// The Medicines tab shows once any medicine has been added, the way Cycle shows once it's on.
    var showsMedicinesTab: Bool { !data.medicines.active.isEmpty }

    let store: HabitFileStore
    let health = HealthService()
    @ObservationIgnored private var rescheduleTask: Task<Void, Never>?

    /// App Store screenshots: launched with `-screenshots` (and `-screen <name>`),
    /// the app shows sample data from a temporary folder and asks for no permissions.
    static let isScreenshotMode = ProcessInfo.processInfo.arguments.contains("-screenshots")
    static let screenshotScreen: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard isScreenshotMode, let i = args.firstIndex(of: "-screen"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }()

    init() {
        let store: HabitFileStore
        let loaded: AppData
        if Self.isScreenshotMode {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Screenshots", isDirectory: true)
            store = HabitFileStore(directory: folder)
            loaded = Demo.data(today: DayKey.key(for: Date()))
            try? store.save(loaded)
        } else {
            Self.moveDataIntoAppGroupIfNeeded()
            store = HabitFileStore(directory: AppGroup.dataDirectory)
            loaded = store.load()
        }
        self.store = store
        self.data = loaded
        self.index = DayIndex(loaded)
        self.today = DayKey.key(for: Date())
        self.showLookBack = Self.screenshotScreen == "lookback"

        // Siri and Shortcuts can log water inside this process; show it at once.
        NotificationCenter.default.addObserver(forName: .habitDataChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in
                AppModel.shared.reload()
                await AppModel.shared.reschedule()
            }
        }
    }

    // MARK: - Reading

    var habits: [Habit] { data.activeHabits }

    func status(_ habit: Habit) -> HabitDayStatus {
        index.status(of: habit, on: today)
    }

    func status(_ habit: Habit, on day: String) -> HabitDayStatus {
        index.status(of: habit, on: day)
    }

    func streak(_ habit: Habit) -> Int {
        index.streak(of: habit, today: today, weekStartsOn: data.settings.weekStartsOn)
    }

    func detail(_ habit: Habit) -> String {
        data.detail(for: habit, status(habit), index: index, day: today, today: today)
    }

    /// Where a habit with rest days stands on a day.
    func scheduleDay(_ habit: Habit, on day: String? = nil) -> ScheduleDay {
        index.scheduleDay(of: habit, on: day ?? today, today: today, weekStartsOn: data.settings.weekStartsOn)
    }

    /// False on a rest day the habit wasn't done anyway.
    func isPlanned(_ habit: Habit, on day: String? = nil) -> Bool {
        data.isPlanned(habit, on: day ?? today, index: index, today: today)
    }

    func habit(_ id: UUID) -> Habit? {
        data.habits.first { $0.id == id }
    }

    var usesHealth: Bool {
        data.habits.contains { Self.healthKinds.contains($0.kind) && $0.source == .health }
    }

    /// Habits that read from Apple Health when it's connected.
    static let healthKinds: Set<HabitKind> = [.steps, .exercise, .sleep]

    var isPro: Bool { data.settings.proUnlocked }

    var displayName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? "Tinystride"
    }

    // MARK: - Changing

    /// Loads the newest copy, applies the change, saves, and re-plans reminders.
    func change(_ body: (inout AppData) -> Void) {
        today = DayKey.key(for: Date())
        var fresh = store.load()
        body(&fresh)
        do {
            try store.save(fresh)
            saveError = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
        }
        set(fresh)
        scheduleReschedule()
        BuddyService.shared.pushSoon(fresh, today: today)
        Syncing.shared.soon()
    }

    /// Joins what came from the person's other phone with the newest copy.
    func edit(_ work: (inout AppData) -> SyncEngine.Outcome) -> Bool {
        today = DayKey.key(for: Date())
        var fresh = store.load()
        let outcome = work(&fresh)
        guard outcome.dataChanged else { return true }
        do {
            try store.save(fresh)
            saveError = nil
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
            return false
        }
        WidgetCenter.shared.reloadAllTimelines()
        set(fresh)
        scheduleReschedule()
        BuddyService.shared.pushSoon(fresh, today: today)
        pushCycleToHealth(outcome.flowDays)
        return true
    }

    func reload() {
        today = DayKey.key(for: Date())
        set(store.load())
    }

    private func set(_ newData: AppData) {
        data = newData
        index = DayIndex(newData)
        WatchLink.shared.push(newData)
    }

    /// A glass of water tapped on the Apple Watch.
    func applyWatchTap(_ tap: WatchTap) {
        change { $0.applyWatchTap(tap) }
    }

    /// A tick or dose mark made on the Apple Watch.
    func applyWatchAction(_ action: WatchAction) {
        change { $0.applyWatchAction(action) }
    }

    /// A manual untick cannot cancel a workout or a minutes goal reached in Health.
    func exerciseCompletedByHealth(_ habit: Habit) -> Bool {
        guard habit.kind == .exercise, habit.source == .health,
              let reading = index.snapshot(habit.id, today) else { return false }
        return reading.workout || (habit.goal > 0 && reading.total >= habit.goal)
    }

    /// What the habit's quick action does.
    enum TapAction { case toggle, addWater, addOne, setAmount, timer, none }

    func tapAction(for habit: Habit) -> TapAction {
        switch habit.kind {
        case .water: return .addWater
        case .steps: return habit.source == .health ? .none : .setAmount
        case .sleep: return habit.source == .health ? .none : .setAmount
        case .exercise, .diet: return .toggle
        case .devTime: return .timer
        case .custom:
            switch habit.input {
            case .tick: return .toggle
            case .count: return .addOne
            case .duration: return .setAmount
            }
        }
    }

    func toggle(_ habit: Habit) {
        let day = today
        change { $0.toggleTick(habit.id, day: day) }
    }

    func addWater() {
        let day = today
        change { data in
            _ = data.logGlassOfWater(day: day, source: .app)
        }
    }

    // MARK: Dev-time timer

    func runningTimer(_ habit: Habit) -> RunningTimer? {
        data.timer(for: habit.id)
    }

    /// Starts the timer, or stops it and logs the minutes.
    func startOrStopTimer(_ habit: Habit) {
        change { data in
            if data.timer(for: habit.id) == nil {
                data.startTimer(habit.id)
            } else {
                data.stopTimer(habit.id)
            }
        }
    }

    func cancelTimer(_ habit: Habit) {
        change { $0.cancelTimer(habit.id) }
    }

    // MARK: Pro

    /// Called by the Pro store (or the test switch in sideloaded builds).
    func setPro(_ on: Bool) {
        guard data.settings.proUnlocked != on else { return }
        change { $0.settings.proUnlocked = on }
    }

    /// Turns on sleep or dev time; sleep also asks Apple Health for sleep access.
    func setProHabit(_ kind: HabitKind, _ on: Bool) async {
        setEnabled(kind, on)
        if kind == .sleep && on && usesHealth {
            change { data in
                if let i = data.habits.firstIndex(where: { $0.kind == .sleep }) { data.habits[i].source = .health }
            }
            try? await health.requestAccess()
            await refreshHealth()
        }
    }

    func addOne(_ habit: Habit) {
        let day = today
        change { $0.log(habit.id, value: 1, day: day) }
    }

    func undoLast(_ habit: Habit) {
        let day = today
        change { $0.undoLast(habit.id, day: day) }
    }

    func setTotal(_ habit: Habit, value: Double) {
        let day = today
        change { $0.setTotal(habit.id, day: day, value: value) }
    }

    func note(_ habit: Habit) -> String? {
        data.note(habit.id, day: today)
    }

    func setNote(_ habit: Habit, _ text: String) {
        let day = today
        change { $0.setNote(habit.id, day: day, note: text) }
    }

    func update(_ habit: Habit) {
        change { data in
            if let i = data.habits.firstIndex(where: { $0.id == habit.id }) { data.habits[i] = habit }
        }
    }

    func setEnabled(_ kind: HabitKind, _ on: Bool) {
        change { data in
            if let i = data.habits.firstIndex(where: { $0.kind == kind }) { data.habits[i].enabled = on }
        }
    }

    /// The goal check's "Change the goal" button; only ever on the person's tap.
    func setGoal(habitID: UUID, _ goal: Double) {
        change { data in
            if let i = data.habits.firstIndex(where: { $0.id == habitID }) { data.habits[i].goal = max(goal, 1) }
        }
    }

    var insights: [Insight] { Insights.all(data, index: index, today: today) }

    func setGoal(_ kind: HabitKind, _ goal: Double) {
        change { data in
            if let i = data.habits.firstIndex(where: { $0.kind == kind }) { data.habits[i].goal = max(goal, 1) }
        }
    }

    @discardableResult
    func addCustomHabit(name: String, icon: String, color: HabitColor, input: InputType,
                        goal: Double, unit: String, schedule: HabitSchedule = .daily) -> Bool {
        var added = false
        change { data in
            if var habit = data.addCustomHabit(name: name, icon: icon, color: color, input: input,
                                               goal: goal, unit: unit) {
                habit.schedule = schedule.effective
                if let i = data.habits.firstIndex(where: { $0.id == habit.id }) { data.habits[i] = habit }
                added = true
            }
        }
        return added
    }

    func setSchedule(_ habit: Habit, _ schedule: HabitSchedule) {
        change { data in
            if let i = data.habits.firstIndex(where: { $0.id == habit.id }) { data.habits[i].schedule = schedule }
        }
    }

    // MARK: - Cycle tracking

    var cycle: CycleData { data.cycle }

    var cycleStats: CycleStats { CycleStats(data.cycle, today: today) }

    var cycleMessage: String?

    func updateCycle(_ edit: (inout CycleData) -> Void) {
        change { edit(&$0.cycle) }
    }

    /// Saves one day and, with Apple Health on, the same day there.
    func setCycleDay(_ entry: CycleDay) {
        let before = data.cycle.entry(entry.day)?.flow
        var e = entry
        if e.flow != before { e.source = .app }
        change { $0.cycle.set(e) }
        if e.flow != before { pushCycleToHealth([e.day]) }
    }

    /// Shown for a few seconds after a change to the period log, with an Undo button.
    struct CycleUndoOffer: Identifiable {
        let id = UUID()
        let message: String
        let change: CycleChange
    }
    var cycleUndo: CycleUndoOffer?

    func startPeriod(on day: String) {
        let change = editCycle { $0.startPeriod(on: day, through: today) }
        if !change.days.isEmpty { offerUndo("Period start logged", change) }
    }

    /// Clears flow from the whole period that includes `day`, here and in Apple Health.
    func removePeriod(containing day: String) {
        if let change = editCycle({ $0.removePeriod(containing: day) }) {
            offerUndo("Period removed", change)
        }
    }

    func undoCycleChange() {
        guard let offer = cycleUndo else { return }
        cycleUndo = nil
        _ = editCycle { $0.undo(offer.change) }
    }

    private func offerUndo(_ message: String, _ change: CycleChange) {
        let offer = CycleUndoOffer(message: message, change: change)
        cycleUndo = offer
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if cycleUndo?.id == offer.id { cycleUndo = nil }
        }
    }

    /// Applies a change to the cycle log and sends every day whose flow changed to Apple Health.
    private func editCycle<T>(_ edit: (inout CycleData) -> T) -> T {
        let before = Dictionary(data.cycle.days.map { ($0.day, $0.flow) }, uniquingKeysWith: { a, _ in a })
        var result: T!
        change { result = edit(&$0.cycle) }
        let after = Dictionary(data.cycle.days.map { ($0.day, $0.flow) }, uniquingKeysWith: { a, _ in a })
        let changed = Set(before.keys).union(after.keys).filter { (before[$0] ?? nil) != (after[$0] ?? nil) }
        pushCycleToHealth(Array(changed))
        return result
    }

    func endPeriod(on day: String) {
        let before = Set(data.cycle.days.filter { $0.flow != nil }.map(\.day))
        change { $0.cycle.endPeriod(on: day) }
        let after = Set(data.cycle.days.filter { $0.flow != nil }.map(\.day))
        pushCycleToHealth(Array(before.subtracting(after)))
    }

    /// Turning the "before your period" heads-up on asks for notification permission the first time.
    func setPeriodReminder(_ on: Bool) async {
        if on {
            let allowed = await NotificationService.requestPermission()
            notificationsDenied = !allowed
        }
        updateCycle { $0.remindBeforePeriod = on }
    }

    /// Removes every logged cycle day from this app. Apple Health keeps its own copy.
    func deleteAllCycleData() {
        change {
            $0.cycle.days = []
            $0.cycle.healthTemperatures = [:]
            $0.cycle.healthPositiveLH = []
            $0.cycle.hiddenHealthDays = []
        }
    }

    /// Turns Apple Health sync on (asking for access) or off.
    func setCycleHealthSync(_ on: Bool) async {
        if on {
            do {
                try await health.requestCycleAccess()
                updateCycle { $0.syncHealth = true }
                cycleMessage = nil
                await syncCycleFromHealth()
                // Save what was logged here before sync was on.
                pushCycleToHealth(data.cycle.days.filter { $0.source == .app && $0.flow != nil }.map(\.day))
            } catch {
                cycleMessage = "Apple Health isn't available in this build: \(error.localizedDescription)"
            }
        } else {
            updateCycle {
                $0.syncHealth = false
                $0.healthTemperatures = [:]
                $0.healthPositiveLH = []
            }
        }
    }

    /// Adds period days from Apple Health to days with nothing logged here, and
    /// drops days that came from Health and are gone from it.
    func syncCycleFromHealth() async {
        guard data.cycle.enabled, data.cycle.syncHealth, health.isAvailable, !Self.isScreenshotMode else { return }
        do {
            // Covers types added after sync was first turned on; no sheet if already asked.
            try? await health.requestCycleAccess()
            let fromHealth = try await health.cycleDays()
            let signs = try await health.ovulationSigns()
            change { data in
                data.cycle.healthTemperatures = signs.temperatures
                data.cycle.healthPositiveLH = signs.positiveTests
                // Days cleared here stay cleared: Habits can't delete what another app saved to Health.
                for (day, flow) in fromHealth where !data.cycle.hiddenHealthDays.contains(day) {
                    var e = data.cycle.entry(day) ?? CycleDay(day: day, source: .health)
                    if e.flow == nil || e.source == .health {
                        e.flow = flow
                        e.source = .health
                        data.cycle.set(e, fromHealth: true)
                    }
                }
                for var e in data.cycle.days where e.source == .health && e.flow != nil && fromHealth[e.day] == nil {
                    e.flow = nil
                    data.cycle.set(e, fromHealth: true)
                }
            }
        } catch {
            cycleMessage = "Couldn't read Apple Health: \(error.localizedDescription)"
        }
    }

    private func pushCycleToHealth(_ days: [String]) {
        guard data.cycle.syncHealth, !days.isEmpty, !Self.isScreenshotMode else { return }
        let cycle = data.cycle
        let latest = cycle.days.last?.day ?? today
        let starts = Set(CycleStats(cycle, today: max(latest, today)).periods.map(\.start))
        Task {
            // Days that came from Health are already there; writing them would make a second copy.
            for day in days.sorted() where cycle.entry(day)?.source != .health {
                let flow = cycle.entry(day)?.flow
                do {
                    try await health.saveCycleDay(day, flow: flow, periodStart: starts.contains(day))
                } catch {
                    cycleMessage = "Couldn't save to Apple Health: \(error.localizedDescription)"
                    return
                }
            }
        }
    }

    // MARK: - Backup and restore

    /// What a picked file holds, read before anything changes.
    enum RestoreFile {
        case backup(AppData)
        case csv(String)
    }

    func readRestoreFile(_ url: URL) throws -> RestoreFile {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let raw = try Data(contentsOf: url)
        do {
            return .backup(try Backup.read(raw))
        } catch Backup.Problem.newerVersion {
            throw Backup.Problem.newerVersion
        } catch {
            // Not a backup; maybe the CSV export.
        }
        if var text = String(data: raw, encoding: .utf8) {
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            if text.lowercased().hasPrefix("date,habit") { return .csv(text) }
        }
        throw Backup.Problem.notABackup
    }

    /// Replaces everything with the backup's habits, history, reminders and settings.
    func restore(_ backup: AppData) {
        change { data in
            Syncing.shared.beforeRestore(&data)
            data = Backup.restore(backup, over: data)
        }
    }

    /// Adds the CSV's history to days that have nothing logged yet.
    func importCSV(_ text: String) throws -> CSVImport.Result {
        var result = CSVImport.Result()
        var failure: Error?
        change { data in
            do { result = try CSVImport.merge(text, into: &data) } catch { failure = error }
        }
        if let failure { throw failure }
        return result
    }

    /// Deletes a custom habit and everything logged for it.
    func delete(_ habit: Habit) {
        change { $0.deleteHabit(habit.id) }
    }

    /// Brings an archived habit back. False at the free limit.
    @discardableResult
    func unarchive(_ habit: Habit) -> Bool {
        var ok = false
        change { ok = $0.unarchiveHabit(habit.id) }
        return ok
    }

    func archive(_ habit: Habit) {
        change { $0.archiveHabit(habit.id) }
    }

    func updateSettings(_ edit: (inout AppSettings) -> Void) {
        change { edit(&$0.settings) }
    }

    // MARK: - Reminders

    func reminder(_ kind: ReminderKind) -> Reminder? {
        data.reminders.first { $0.kind == kind }
    }

    func update(_ reminder: Reminder) {
        change { data in
            if let i = data.reminders.firstIndex(where: { $0.id == reminder.id }) { data.reminders[i] = reminder }
        }
    }

    /// Turning a reminder on asks for notification permission the first time.
    func setOn(_ reminder: Reminder, _ on: Bool) async {
        if on {
            let allowed = await NotificationService.requestPermission()
            notificationsDenied = !allowed
        }
        var r = reminder
        r.isOn = on
        update(r)
    }

    /// Turning "Ring as an alarm" on asks for alarm permission the first time.
    func setRingsAsAlarm(_ reminder: Reminder, _ on: Bool) async {
        if on {
            alarmsDenied = !(await AlarmService.requestPermission())
        }
        var r = reminder
        r.ringsAsAlarm = on
        update(r)
    }

    private func scheduleReschedule() {
        rescheduleTask?.cancel()
        rescheduleTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            await self.reschedule()
        }
    }

    /// Re-plans every pending notification from today's numbers.
    func reschedule() async {
        today = DayKey.key(for: Date())
        guard !Self.isScreenshotMode else { return }
        let plan = ReminderPlanner().plan(reminders: data.reminders, today: todayState(), now: Date())
            + data.medicines.plannedNotifications(now: Date())
        // Reminders set to ring as alarms go to AlarmKit; any it can't set fall back to notifications.
        let leftOver = await AlarmService.apply(plan.filter(\.alarm))
        await NotificationService.apply(plan.filter { !$0.alarm } + leftOver)
        if data.reminders.contains(where: { $0.isOn }) || data.medicines.active.contains(where: \.remind) {
            notificationsDenied = await NotificationService.isDenied()
        } else {
            notificationsDenied = false
        }
    }

    func todayState() -> ReminderPlanner.TodayState {
        func active(_ kind: HabitKind) -> Habit? {
            data.habit(kind).flatMap { $0.enabled && !$0.archived ? $0 : nil }
        }
        // No "behind on steps" nudge on a rest day.
        let steps = active(.steps).flatMap { scheduleDay($0).isRest ? nil : status($0) }
        let water = active(.water).map { status($0) }
        var habits: [UUID: (name: String, done: Bool)] = [:]
        var habitWeekdays: [UUID: Set<Int>] = [:]
        for h in data.habits where h.kind == .custom && h.enabled && !h.archived {
            // A per-week habit whose week is already met has nothing to remind about today.
            habits[h.id] = (name: h.name, done: status(h).done || scheduleDay(h).isRest)
            habitWeekdays[h.id] = h.schedule.plannedWeekdays
        }
        var periodSoon: (day: String, daysBefore: Int)?
        if data.cycle.enabled, data.cycle.remindBeforePeriod {
            let stats = cycleStats
            if stats.currentPeriod == nil, let next = stats.nextStart {
                let before = min(max(data.cycle.remindDaysBefore, 1), 7)
                periodSoon = (day: DayKey.adding(-before, to: next), daysBefore: before)
            }
        }
        var state = ReminderPlanner.TodayState(steps: steps, water: water, habits: habits,
                                               waterProgress: water.map { data.waterProgress($0) },
                                               proUnlocked: data.settings.proUnlocked,
                                               habitWeekdays: habitWeekdays,
                                               stepsWeekdays: active(.steps)?.schedule.plannedWeekdays,
                                               periodSoon: periodSoon)
        // Today's note is known; tomorrow's is worked out from what's logged so far,
        // and planned again after every change.
        for day in [today, DayKey.adding(1, to: today)] {
            if let note = ProgressNote.note(for: data, today: day) { state.dailyNotes[day] = note }
        }
        return state
    }

    // MARK: - Today's lines

    /// The one-line progress note at the top of Today, or nil.
    var progressNote: String? {
        guard data.settings.showProgressNote else { return nil }
        return ProgressNote.note(for: data, today: today)
    }

    /// Today's daily line, or nil when it's turned off or the list is empty.
    var dailyLine: String? {
        guard data.settings.showDailyLine else { return nil }
        return DailyLines.line(for: today, start: data.settings.dailyLineStart ?? today)
    }

    /// Line 1 falls on the first day a line is shown.
    func startDailyLinesIfNeeded() {
        guard data.settings.dailyLineStart == nil, !DailyLines.lines.isEmpty else { return }
        let day = today
        change { $0.settings.dailyLineStart = day }
    }

    // MARK: - Apple Health

    /// Shows Apple Health's permission sheet and switches steps and exercise to Health.
    func connectHealth() async {
        do {
            try await health.requestAccess()
            change { data in
                data.settings.healthAsked = true
                for i in data.habits.indices where Self.healthKinds.contains(data.habits[i].kind) {
                    data.habits[i].source = .health
                }
            }
            healthMessage = nil
            startObservingSteps()
            await refreshHealth()
        } catch {
            change { $0.settings.healthAsked = true }
            healthMessage = "Apple Health couldn't be connected in this build (\(error.localizedDescription)). Steps and exercise stay as habits you log by hand."
        }
    }

    /// Switches steps and exercise between Apple Health and logging by hand.
    func setUseHealth(_ on: Bool) async {
        if on {
            await connectHealth()
        } else {
            change { data in
                for i in data.habits.indices where Self.healthKinds.contains(data.habits[i].kind) {
                    data.habits[i].source = .manual
                }
            }
        }
    }

    /// Reads the last few weeks of steps, exercise minutes and workouts into day snapshots.
    func refreshHealth(days: Int = 35) async {
        guard usesHealth, health.isAvailable else { return }
        isRefreshingHealth = true
        defer { isRefreshingHealth = false }
        do {
            let readings = try await health.readings(days: days)
            let sleepHabit = data.habit(.sleep)
            let wantsSleep = isPro && sleepHabit.map { $0.enabled && $0.source == .health } == true
            let nights: [String: Double] = wantsSleep ? ((try? await health.sleepNights(days: days)) ?? [:]) : [:]
            change { data in
                let steps = data.habit(.steps)
                let exercise = data.habit(.exercise)
                let now = Date()
                for (day, reading) in readings {
                    if let steps, steps.source == .health {
                        data.setSnapshot(steps.id, day: day, total: reading.steps, at: now)
                    }
                    if let exercise, exercise.source == .health {
                        data.setSnapshot(exercise.id, day: day, total: reading.exerciseMinutes,
                                         workout: reading.workout, at: now)
                    }
                }
                if let sleep = data.habit(.sleep), sleep.source == .health {
                    for (day, hours) in nights {
                        data.setSnapshot(sleep.id, day: day, total: (hours * 10).rounded() / 10, at: now)
                    }
                }
            }
        } catch {
            // Health can't be read while the phone is locked; keep the saved values.
        }
    }

    private func startObservingSteps() {
        health.observeSteps {
            await AppModel.backgroundUpdate()
        }
    }

    // MARK: - Medicines

    var medicines: MedicineData { data.medicines }

    func doses(on day: String? = nil) -> [Dose] {
        data.medicines.doses(on: day ?? today, now: Date())
    }

    func markDose(_ dose: Dose, _ mark: DoseMark, source: LogSource = .app) {
        change { _ = $0.medicines.mark(dose.medicine.id, day: dose.day, slot: dose.slot, as: mark, source: source) }
    }

    func undoDose(_ dose: Dose) {
        change { _ = $0.medicines.undo(dose.medicine.id, day: dose.day, slot: dose.slot) }
    }

    /// A Taken tap on a dose notification.
    func markDose(medicineID: UUID, day: String, slot: TimeOfDay) {
        change { _ = $0.medicines.mark(medicineID, day: day, slot: slot, as: .taken, source: .app) }
    }

    func save(_ medicine: Medicine) {
        change { data in
            if let i = data.medicines.medicines.firstIndex(where: { $0.id == medicine.id }) {
                data.medicines.medicines[i] = medicine
            } else {
                data.medicines.medicines.append(medicine)
            }
        }
    }

    func refill(_ medicine: Medicine, adding amount: Double) {
        change { $0.medicines.refill(medicine.id, adding: amount) }
    }

    /// Removes the medicine and every dose marked for it.
    func deleteMedicine(_ medicine: Medicine) {
        change { data in
            data.medicines.medicines.removeAll { $0.id == medicine.id }
            data.medicines.doses.removeAll { $0.medicineID == medicine.id }
        }
    }

    // MARK: - Buddy

    /// Turn sharing on or off for one habit. Off for every habit until its owner turns it on.
    func setShared(_ habit: Habit, _ on: Bool) {
        change { data in
            if on, Buddy.blocked(habit) == nil { data.buddy.sharedHabits.insert(habit.id) }
            else { data.buddy.sharedHabits.remove(habit.id) }
        }
    }

    func setBuddyName(_ name: String) {
        change { $0.buddy.displayName = String(name.prefix(40)) }
    }

    func setBuddySharing(_ on: Bool) {
        change { $0.buddy.isSharing = on }
    }

    var buddyCard: BuddyCard { Buddy.card(from: data, today: today) }

    func refreshBuddy() async {
        let service = BuddyService.shared
        guard service.isAvailable, !Self.isScreenshotMode else { return }
        await service.checkAccount()
        await service.refreshBuddies()
        service.pushSoon(data, today: today)
    }

    // MARK: - App life cycle

    /// At every launch, background launches included.
    func startBackgroundWork() {
        guard !Self.isScreenshotMode else { return }
        if usesHealth { startObservingSteps() }
    }

    func becameActive() async {
        reload()
        await refreshHealth()
        await syncCycleFromHealth()
        await reschedule()
        await Syncing.shared.becameActive()
        await refreshBuddy()
    }

    /// Apple Health background delivery and the app-refresh task both end up here.
    static func backgroundUpdate() async {
        let model = shared
        model.reload()
        await model.refreshHealth(days: 2)
        await Syncing.shared.becameActive()
        await model.reschedule()
    }

    static func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: - Storage location

    /// If the App Group appears after data was first saved in the app's own folder
    /// (possible with sideloading), copy the data across so nothing is lost.
    private static func moveDataIntoAppGroupIfNeeded() {
        guard let container = AppGroup.container else { return }
        let fm = FileManager.default
        let target = container.appendingPathComponent("Data/habits.json")
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let local = support.appendingPathComponent("Data/habits.json")
        guard !fm.fileExists(atPath: target.path), fm.fileExists(atPath: local.path) else { return }
        try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: local, to: target)
    }
}
