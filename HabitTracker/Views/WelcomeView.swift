import SwiftUI
import HabitCore

/// First run: connect Apple Health, set the step goal, pick the two main reminders.
/// Everything here can be changed later in Settings and Reminders.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var stepsReminder = false
    @State private var waterReminder = false
    @State private var connecting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Steps, exercise, water, medicines and habits of your own, with as little tapping as possible.")
                        Text("Everything stays on this iPhone unless you choose to sync or share.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    if model.usesHealth {
                        Label("Connected", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button {
                            connecting = true
                            Task {
                                await model.connectHealth()
                                connecting = false
                            }
                        } label: {
                            HStack {
                                Label("Connect Apple Health", systemImage: "heart.fill")
                                if connecting {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                    }
                    if let message = model.healthMessage {
                        Text(message).font(.footnote).foregroundStyle(.orange)
                    }
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Reads your steps, exercise minutes and workouts so you don't have to log them. You can skip this and log by hand.")
                }

                if let steps = model.data.habit(.steps) {
                    Section("Daily step goal") {
                        Stepper("\(Format.whole(steps.goal)) steps",
                                value: Binding(get: { steps.goal }, set: { model.setGoal(.steps, $0) }),
                                in: 1000...50000, step: 500)
                    }
                }

                Section {
                    Toggle("At 7 PM if I'm behind on steps", isOn: $stepsReminder)
                    Toggle("Water every 2 hours, 9 AM to 8 PM", isOn: $waterReminder)
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("Every reminder has its own switch and time in the Reminders tab.")
                }
            }
            .navigationTitle("Welcome")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") { finish() }
                }
            }
        }
    }

    private func finish() {
        Task {
            if stepsReminder, let r = model.reminder(.stepsBehind) { await model.setOn(r, true) }
            if waterReminder, let r = model.reminder(.water) { await model.setOn(r, true) }
            model.updateSettings { $0.onboarded = true }
            dismiss()
        }
    }
}
