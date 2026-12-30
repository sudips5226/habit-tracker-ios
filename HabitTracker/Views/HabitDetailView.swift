import SwiftUI
import HabitCore

/// One habit's history (the last five weeks), streak and daily goal.
struct HabitDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let habitID: UUID
    @State private var confirmArchive = false
    @State private var confirmDelete = false

    private let weeks = 5

    var body: some View {
        if let habit = model.habit(habitID) {
            content(habit)
        } else {
            ContentUnavailableView("Habit not found", systemImage: "questionmark")
        }
    }

    private func content(_ habit: Habit) -> some View {
        let days = gridDays()
        let shown = days.compactMap { $0 }
        let doneDays = shown.filter { model.status(habit, on: $0).done }.count
        let plannedDays = shown.filter { model.isPlanned(habit, on: $0) }.count
        return List {
            Section {
                HStack(spacing: 16) {
                    ProgressRing(fraction: model.status(habit).fraction, tint: habit.tint,
                                 icon: habit.icon, size: 64, lineWidth: 8)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.detail(habit)).font(.headline)
                        Text(streakText(model.streak(habit), daily: habit.schedule.isDaily))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                calendarGrid(habit, days: days)
                    .padding(.vertical, 6)
            } header: {
                Text("Last \(weeks) weeks")
            } footer: {
                Text(habit.schedule.isDaily
                     ? "Done on \(doneDays) of the days shown."
                     : "Done on \(doneDays) days. \(plannedDays) of the days shown were planned; the faded ones were rest days.")
            }

            if habit.canHaveRestDays {
                Section {
                    ScheduleEditor(schedule: scheduleBinding(habit))
                } header: {
                    Text("Days")
                } footer: {
                    Text(ScheduleEditor.footer)
                }
            }

            if let goal = goalEditor(habit) {
                Section("Daily goal") { goal }
            }

            if habit.kind == .steps || habit.kind == .exercise {
                Section {
                    Text(habit.source == .health
                         ? "Comes from Apple Health. You can switch to logging by hand in Settings."
                         : "Logged by hand. Connect Apple Health in Settings to fill this in automatically.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if habit.kind == .custom {
                Section {
                    Button("Archive this habit") { confirmArchive = true }
                    Button("Delete this habit", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Archiving takes the habit off Today and keeps its history, so you can bring it back from Settings. Deleting removes the habit and everything logged for it.")
                }
            } else {
                Section {
                    Button("Hide from Today") {
                        model.setEnabled(habit.kind, false)
                        dismiss()
                    }
                } footer: {
                    Text("Built-in habits can't be deleted. You can turn them back on in Settings.")
                }
            }
        }
        .navigationTitle(habit.name)
        .brandBar()
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Archive \(habit.name)?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive") {
                model.archive(habit)
                dismiss()
            }
        }
        .confirmationDialog("Delete \(habit.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete habit and history", role: .destructive) {
                dismiss()
                model.delete(habit)
            }
        } message: {
            Text("This removes everything logged for \(habit.name). It can't be undone, unless you have a backup file.")
        }
    }

    private func streakText(_ streak: Int, daily: Bool) -> String {
        switch streak {
        case 0: return "No streak yet"
        case 1: return daily ? "1 day in a row" : "1 day without a miss"
        default: return daily ? "\(streak) days in a row" : "\(streak) days without a miss"
        }
    }

    private func scheduleBinding(_ habit: Habit) -> Binding<HabitSchedule> {
        Binding(get: { model.habit(habit.id)?.schedule ?? habit.schedule },
                set: { model.setSchedule(habit, $0) })
    }

    /// Day keys laid out in weeks (rows), starting on the user's first weekday.
    /// nil marks days after today.
    private func gridDays() -> [String?] {
        let cal = Calendar.current
        let today = DayKey.date(for: model.today) ?? Date()
        let weekday = cal.component(.weekday, from: today)
        let offsetInWeek = (weekday - cal.firstWeekday + 7) % 7
        let start = cal.date(byAdding: .day, value: -(offsetInWeek + 7 * (weeks - 1)), to: today) ?? today
        return (0..<(7 * weeks)).map { i in
            guard let d = cal.date(byAdding: .day, value: i, to: start), d <= today else { return nil }
            return DayKey.key(for: d)
        }
    }

    private func calendarGrid(_ habit: Habit, days: [String?]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        let symbols = Calendar.current.veryShortWeekdaySymbols
        let first = Calendar.current.firstWeekday
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                Text(symbols[(first - 1 + i) % 7])
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(days.enumerated()), id: \.offset) { _, key in
                if let key {
                    let done = model.status(habit, on: key).done
                    let rest = !done && !model.isPlanned(habit, on: key)
                    let isToday = key == model.today
                    Text(dayNumber(key))
                        .font(.caption.monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background(done ? habit.tint : Color.secondary.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(done ? Color.white : Color.primary)
                        .opacity(rest ? 0.4 : 1)
                        .overlay(RoundedRectangle(cornerRadius: 7)
                                    .stroke(isToday ? habit.tint : .clear, lineWidth: 2))
                        .accessibilityLabel("\(key), \(done ? "done" : rest ? "rest day" : "not done")")
                } else {
                    Color.clear.frame(minHeight: 30)
                }
            }
        }
    }

    private func dayNumber(_ key: String) -> String {
        String(Int(key.split(separator: "-").last ?? "") ?? 0)
    }

    /// A stepper for habits whose goal is a number.
    private func goalEditor(_ habit: Habit) -> AnyView? {
        let settings = model.data.settings
        switch habit.kind {
        case .steps:
            return AnyView(Stepper("\(Format.whole(habit.goal)) steps",
                                   value: goalBinding(habit), in: 1000...50000, step: 500))
        case .exercise:
            return AnyView(Stepper("\(Format.whole(habit.goal)) minutes",
                                   value: goalBinding(habit), in: 5...240, step: 5))
        case .water:
            if settings.waterUnit == .glasses {
                let glasses = Binding<Double>(
                    get: { (habit.goal / max(settings.glassML, 1)).rounded() },
                    set: { model.setGoal(.water, $0 * settings.glassML) })
                return AnyView(Stepper("\(Format.compact(glasses.wrappedValue)) glasses of \(Format.whole(settings.glassML)) ml",
                                       value: glasses, in: 1...20, step: 1))
            }
            return AnyView(Stepper("\(Format.whole(habit.goal)) ml",
                                   value: goalBinding(habit), in: 250...6000, step: 250))
        case .custom where habit.input != .tick:
            return AnyView(Stepper("\(Format.compact(habit.goal)) \(habit.unit)",
                                   value: goalBinding(habit), in: 1...10000, step: 1))
        default:
            return nil
        }
    }

    private func goalBinding(_ habit: Habit) -> Binding<Double> {
        Binding(get: { habit.goal }, set: { newValue in
            var h = habit
            h.goal = newValue
            model.update(h)
        })
    }
}
