import SwiftUI
import HabitCore

/// Keep navigation and logging as sibling controls. Tapping a number never changes it.
struct HabitCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    let habit: Habit
    var openDetail: () -> Void
    @State private var showAmount = false
    @State private var showNote = false
    @State private var confirmRemove = false

    private var status: HabitDayStatus { model.status(habit) }
    private var tone: Color { habit.dashboardColor(dark: scheme == .dark) }

    var body: some View {
        let s = status
        let action = model.tapAction(for: habit)
        let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        VStack(alignment: .leading, spacing: 3) {
            Button(action: openDetail) {
                HStack(spacing: 7) {
                    Image(systemName: habit.dashboardSymbol).imageScale(.large)
                    Text(habit.name).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2.bold())
                }
                .font(.subheadline.bold())
                .foregroundStyle(tone)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("\(habit.name), \(model.detail(habit))")
            .accessibilityHint("Opens history and goal")
            HStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 2) {
                    metric(s)
                        .font(.title.bold().monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.58)
                        .accessibilityHidden(model.runningTimer(habit) == nil)
                    Text(caption(s))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                control(action, s)
            }
            graphic(s)
            details(s)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 13)
        .padding(.top, 1)
        .padding(.bottom, 11)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .background {
            shape.fill(Color(.secondarySystemGroupedBackground))
                .overlay(shape.fill(habit.tint.opacity(scheme == .dark ? 0.17 : 0.115)))
                .shadow(color: .black.opacity(scheme == .dark ? 0.15 : 0.04), radius: 5, y: 2)
        }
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

    @ViewBuilder private func metric(_ s: HabitDayStatus) -> some View {
        if let timer = model.runningTimer(habit) {
            Text(timer.start, style: .timer)
        } else if habit.input == .tick {
            Text(s.done ? "Done" : habit.kind == .diet ? "Check in" : "To do")
        } else if habit.kind == .water {
            Text(model.data.waterAmount(s.value))
        } else if habit.kind == .sleep {
            Text("\(Format.compact(s.value)) h")
        } else if habit.kind == .steps {
            Text(Format.whole(s.value))
        } else {
            Text("\(Format.compact(s.value))/\(Format.compact(s.goal))")
        }
    }

    private func caption(_ s: HabitDayStatus) -> String {
        switch habit.kind {
        case .water:
            return "of \(model.data.waterAmount(s.goal)) \(model.data.waterUnitName)"
        case .steps: return "of \(Format.whole(s.goal))"
        case .sleep: return "of \(Format.compact(s.goal)) h"
        case .exercise where habit.source == .health && s.value > 0:
            return "\(Format.whole(s.value)) of \(Format.whole(s.goal)) min"
        case .devTime where model.runningTimer(habit) != nil:
            return "\(Format.compact(s.value)) min logged"
        default:
            if habit.input != .tick { return habit.unit.isEmpty ? "Today" : "\(habit.unit) today" }
            if !model.isPlanned(habit) { return "Rest day" }
            if s.done {
                let days = model.streak(habit)
                return days > 1 ? "\(days) day streak" : "Completed today"
            }
            return habit.kind == .diet ? "Ate well today?" : "Tap to complete"
        }
    }

    @ViewBuilder private func details(_ s: HabitDayStatus) -> some View {
        let schedule = model.scheduleDay(habit)
        Group {
            if schedule.isRest && !s.done && habit.input != .tick { Text("Rest day") }
            if let done = schedule.doneThisWeek, let total = schedule.timesPerWeek {
                Text("\(done) of \(total) this week")
            }
            if habit.input != .tick || (habit.kind == .exercise && habit.source == .health && s.value > 0) || !s.done {
                let days = model.streak(habit)
                if days >= 2 { Label("\(days) day streak", systemImage: "flame.fill").foregroundStyle(tone) }
            }
            if let note = model.note(habit), !note.isEmpty {
                Text(note).lineLimit(2)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private func graphic(_ s: HabitDayStatus) -> some View {
        if habit.kind == .steps {
            let days = DayKey.range(endingAt: model.today, count: 7)
            let values = days.map { model.status(habit, on: $0).value }
            StepBars(values: values, goal: s.goal, tone: tone)
        } else if habit.kind == .water && model.data.settings.waterUnit == .glasses,
                  let fill = DashboardProgress.glasses(s, glassML: model.data.settings.glassML) {
            GlassStrip(fill: fill, tone: tone)
        } else if habit.input != .tick {
            ProgressView(value: s.fraction).tint(tone)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: s.fraction)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func control(_ action: AppModel.TapAction, _ s: HabitDayStatus) -> some View {
        if action == .none || (habit.kind == .exercise && model.exerciseCompletedByHealth(habit)) {
            Image(systemName: s.done ? "checkmark.circle.fill" : "heart.fill")
                .font(.title2).foregroundStyle(tone)
                .frame(width: 44, height: 44)
                .accessibilityLabel("From Apple Health")
        } else {
            let emptyTick = action == .toggle && !s.done
            Button { perform(action) } label: {
                ZStack {
                    if emptyTick {
                        Circle().strokeBorder(tone, lineWidth: 2).frame(width: 34, height: 34)
                    } else {
                        Circle().fill(tone).frame(width: 34, height: 34)
                        Image(systemName: symbol(action)).font(.body.bold())
                            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                    }
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(controlLabel(action, s))
            .modifier(PopOnComplete(complete: s.done, tint: tone, enabled: !reduceMotion))
        }
    }

    private func symbol(_ action: AppModel.TapAction) -> String {
        switch action {
        case .toggle: return "checkmark"
        case .addWater, .addOne: return "plus"
        case .timer: return model.runningTimer(habit) == nil ? "play.fill" : "stop.fill"
        case .setAmount: return "pencil"
        case .none: return "heart.fill"
        }
    }

    private func controlLabel(_ action: AppModel.TapAction, _ s: HabitDayStatus) -> String {
        switch action {
        case .toggle: return s.done ? "Undo \(habit.name)" : "Complete \(habit.name)"
        case .addWater: return "Add a glass of water"
        case .addOne: return "Add one to \(habit.name)"
        case .timer: return model.runningTimer(habit) == nil ? "Start \(habit.name)" : "Stop \(habit.name)"
        case .setAmount: return "Enter amount for \(habit.name)"
        case .none: return "From Apple Health"
        }
    }

    @ViewBuilder private func menu(_ action: AppModel.TapAction) -> some View {
        if action == .timer && model.runningTimer(habit) != nil {
            Button(role: .destructive) { model.cancelTimer(habit) } label: {
                Label("Cancel timer", systemImage: "xmark.circle")
            }
        }
        if action != .none && !model.exerciseCompletedByHealth(habit) {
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

private struct StepBars: View {
    let values: [Double]
    let goal: Double
    let tone: Color

    var body: some View {
        let peak = max(goal, values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(values.indices, id: \.self) { i in
                Capsule()
                    .fill(tone.opacity(i == values.count - 1 ? 1 : 0.42))
                    .frame(height: max(2, 18 * values[i] / peak))
            }
        }
        .frame(height: 18, alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Steps over seven days, ending today")
        .accessibilityValue(values.map { Format.whole($0) }.joined(separator: ", "))
    }
}

private struct GlassStrip: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fill: [Double]
    let tone: Color

    var body: some View {
        HStack(spacing: 3) {
            ForEach(fill.indices, id: \.self) { i in
                let shape = RoundedRectangle(cornerRadius: 2)
                shape.strokeBorder(tone.opacity(0.65), lineWidth: 1.2)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(tone).frame(height: 15 * fill[i])
                    }
                    .clipShape(shape)
                    .frame(maxWidth: 13)
                    .frame(height: 15)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: fill)
        .accessibilityHidden(true)
    }
}

extension Habit {
    var dashboardSymbol: String {
        switch kind {
        case .steps: return "shoeprints.fill"
        case .water: return "drop"
        case .diet: return "leaf"
        case .sleep: return "moon"
        default: return icon
        }
    }

    func dashboardColor(dark: Bool) -> Color {
        let pair: (UInt32, UInt32)
        switch HabitColor(rawValue: color) ?? .purple {
        case .green: pair = (0x087646, 0x63E6A5)
        case .blue: pair = (0x145DC0, 0x86C3FF)
        case .orange: pair = (0xAF4809, 0xFFB071)
        case .mint, .teal: pair = (0x026F68, 0x5DE5D2)
        case .pink: pair = (0xBA2455, 0xFF97BA)
        case .red: pair = (0xB6252D, 0xFFA39D)
        case .yellow: pair = (0x856007, 0xFBDD78)
        case .purple: pair = (0x6933BE, 0xDBABFF)
        case .indigo: pair = (0x4F43C9, 0xAEA8FF)
        }
        let rgb = dark ? pair.1 : pair.0
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}
