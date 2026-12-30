import SwiftUI
import HabitCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var showAddHabit = false
    @State private var showLimit = false
    @State private var showPaywall = false
    @State private var path: [UUID] = []
    @State private var showMonth = false

    private var dateTitle: String {
        Date().formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// Rest days don't count toward the day's total.
    private var planned: [Habit] {
        model.habits.filter { model.isPlanned($0) }
    }

    private var doneCount: Int {
        planned.filter { model.status($0).done }.count
    }

    private var headerText: String {
        let rest = model.habits.count - planned.count
        let main = "\(doneCount) of \(planned.count) done"
        switch rest {
        case 0: return main
        case 1: return "\(main), 1 rest day"
        default: return "\(main), \(rest) rest days"
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(headerText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    TodayLines(note: model.progressNote, line: model.dailyLine)

                    TodayDosesSection()

                    if let message = model.saveError {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    ForEach(model.habits) { habit in
                        HabitCard(habit: habit) { path.append(habit.id) }
                    }

                    if model.habits.isEmpty {
                        ContentUnavailableView("No habits on",
                                               systemImage: "checklist",
                                               description: Text("Turn habits on in Settings, or add your own."))
                    }

                    BuddyTodaySection()
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(dateTitle)
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                model.reload()
                await model.refreshHealth()
                await model.reschedule()
                await model.refreshBuddy()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Your week", systemImage: "chart.bar") { model.showLookBack = true }
                        Button("Your month", systemImage: "calendar") { showMonth = true }
                    } label: {
                        Label("Reports", systemImage: "chart.bar")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if model.data.canAddCustomHabit { showAddHabit = true } else { showLimit = true }
                    } label: {
                        Label("Add habit", systemImage: "plus")
                    }
                }
            }
            .onAppear {
                model.startDailyLinesIfNeeded()
                // Screenshot of a habit's history page.
                if AppModel.screenshotScreen == "detail", path.isEmpty, let water = model.data.habit(.water) {
                    path = [water.id]
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let habit = model.habit(id) {
                    HabitDetailView(habitID: habit.id)
                }
            }
            .sheet(isPresented: $showAddHabit) {
                AddHabitView()
            }
            .sheet(isPresented: $showMonth) {
                MonthReportView()
            }
            .sheet(isPresented: $showPaywall) {
                NavigationStack { PaywallView() }
            }
            .alert("Three custom habits in the free version", isPresented: $showLimit) {
                Button("See Pro") { showPaywall = true }
                Button("OK", role: .cancel) {}
            } message: {
                Text("Pro removes the limit. You can also archive a habit from its History page to make room.")
            }
        }
    }
}

struct HabitCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let habit: Habit
    var openDetail: () -> Void
    @State private var showAmount = false
    @State private var showNote = false
    @State private var confirmRemove = false

    private var status: HabitDayStatus { model.status(habit) }

    var body: some View {
        let s = status
        let action = model.tapAction(for: habit)
        HStack(spacing: 14) {
            Button {
                perform(action)
            } label: {
                HStack(spacing: 14) {
                    ProgressRing(fraction: s.fraction, tint: habit.tint, icon: habit.icon)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(habit.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(model.detail(habit))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let timer = model.runningTimer(habit) {
                            HStack(spacing: 4) {
                                Image(systemName: "timer")
                                Text(timer.start, style: .timer)
                                    .monospacedDigit()
                                Text("since \(timer.start.formatted(date: .omitted, time: .shortened))")
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(habit.tint)
                        }
                        if let note = model.note(habit), !note.isEmpty {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(habit.name), \(model.detail(habit))")
            .accessibilityHint(hint(for: action))

            streakBadge
            trailingButton(action, done: s.done)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .opacity(model.isPlanned(habit) ? 1 : 0.6)
        .sensoryFeedback(.success, trigger: s.done) { old, new in !old && new }
        .contextMenu { menu(action) }
        .confirmationDialog("Delete \(habit.name)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Delete habit and history", role: .destructive) { model.delete(habit) }
            Button("Archive instead") { model.archive(habit) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deleting removes the habit, everything logged for it and its reminder. Archiving keeps the history.")
        }
        .sheet(isPresented: $showAmount) {
            AmountSheet(title: habit.name, unit: amountUnit, initial: amountInitial) { value in
                model.setTotal(habit, value: amountToStore(value))
            }
        }
        .sheet(isPresented: $showNote) {
            NoteSheet(title: "Note for today", initial: model.note(habit) ?? "") { text in
                model.setNote(habit, text)
            }
        }
    }

    @ViewBuilder private var streakBadge: some View {
        let streak = model.streak(habit)
        if streak >= 2 {
            Label("\(streak)", systemImage: "flame.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
                .labelStyle(.titleAndIcon)
                .accessibilityLabel("\(streak) day streak")
        }
    }

    @ViewBuilder private func trailingButton(_ action: AppModel.TapAction, done: Bool) -> some View {
        switch action {
        case .toggle:
            Button { perform(action) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title)
                    .foregroundStyle(done ? habit.tint : Color.secondary)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .symbolEffect(.bounce, value: reduceMotion ? false : done)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Untick \(habit.name)" : "Tick \(habit.name)")
        case .addWater, .addOne:
            Button { perform(action) } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title)
                    .foregroundStyle(habit.tint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(action == .addWater ? "Add a glass of water" : "Add one")
        case .setAmount:
            Button { showAmount = true } label: {
                Image(systemName: "square.and.pencil")
                    .font(.title2)
                    .foregroundStyle(habit.tint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Enter amount")
        case .timer:
            let running = model.runningTimer(habit) != nil
            Button { perform(action) } label: {
                Image(systemName: running ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(habit.tint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(running ? "Stop the \(habit.name) timer" : "Start the \(habit.name) timer")
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder private func menu(_ action: AppModel.TapAction) -> some View {
        if action == .timer && model.runningTimer(habit) != nil {
            Button(role: .destructive) { model.cancelTimer(habit) } label: {
                Label("Cancel timer", systemImage: "xmark.circle")
            }
        }
        if action == .addWater || action == .addOne || action == .setAmount || action == .toggle || action == .timer {
            Button { model.undoLast(habit) } label: {
                Label("Undo last", systemImage: "arrow.uturn.backward")
            }
        }
        if action != .toggle && action != .none {
            Button { showAmount = true } label: {
                Label("Set today's amount", systemImage: "number")
            }
        }
        if habit.kind == .diet || habit.kind == .custom || habit.kind == .exercise || habit.kind == .devTime {
            Button { showNote = true } label: {
                Label("Note for today", systemImage: "note.text")
            }
        }
        Button(action: openDetail) {
            Label("History and goal", systemImage: "calendar")
        }
        Divider()
        if habit.kind == .custom {
            Button(role: .destructive) { confirmRemove = true } label: {
                Label("Delete habit", systemImage: "trash")
            }
        } else {
            Button { model.setEnabled(habit.kind, false) } label: {
                Label("Hide from Today", systemImage: "eye.slash")
            }
        }
    }

    private func perform(_ action: AppModel.TapAction) {
        switch action {
        case .toggle: model.toggle(habit)
        case .addWater: model.addWater()
        case .addOne: model.addOne(habit)
        case .setAmount: showAmount = true
        case .timer: model.startOrStopTimer(habit)
        case .none: Task { await model.refreshHealth() }
        }
    }

    private func hint(for action: AppModel.TapAction) -> String {
        switch action {
        case .toggle: return "Ticks or unticks it for today"
        case .addWater: return "Adds a glass of water"
        case .addOne: return "Adds one"
        case .setAmount: return "Enter today's amount"
        case .timer: return model.runningTimer(habit) == nil ? "Starts the timer" : "Stops the timer and logs the minutes"
        case .none: return "Updates from Apple Health"
        }
    }

    // Water is stored in ml but typed in the user's unit.
    private var amountUnit: String {
        habit.kind == .water ? model.data.waterUnitName : habit.unit
    }

    private var amountInitial: Double {
        let v = status.value
        if habit.kind == .water && model.data.settings.waterUnit == .glasses {
            return v / max(model.data.settings.glassML, 1)
        }
        return v
    }

    private func amountToStore(_ typed: Double) -> Double {
        if habit.kind == .water && model.data.settings.waterUnit == .glasses {
            return typed * model.data.settings.glassML
        }
        return typed
    }
}

/// The progress note and the daily line, kept small so they don't crowd the habits.
struct TodayLines: View {
    let note: String?
    let line: String?

    var body: some View {
        if note != nil || line != nil {
            VStack(alignment: .leading, spacing: 4) {
                if let note {
                    Label(note, systemImage: "sparkles")
                        .font(.subheadline.weight(.medium))
                        .labelStyle(.titleAndIcon)
                }
                if let line {
                    Text(line)
                        .font(.footnote)
                        .italic()
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .combine)
        }
    }
}
