import SwiftUI
import UIKit
import HabitCore

/// Every reminder with its own switch, time and days. All start off.
struct RemindersView: View {
    @Environment(AppModel.self) private var model

    private let mainKinds: [ReminderKind] = [.stepsBehind, .water, .moveBreak, .bedtime, .dailyNote]

    /// One reminder per custom habit that isn't archived.
    private var customReminders: [Reminder] {
        model.data.reminders.filter { reminder in
            guard reminder.kind == .habit, let id = reminder.habitID, let habit = model.habit(id) else { return false }
            return !habit.archived
        }
    }

    var body: some View {
        NavigationStack {
            List {
                BrandHeader(title: "Reminders", subtitle: "Each one has its own switch and time.", systemImage: "bell.fill").asRow
                if model.notificationsDenied {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Notifications are turned off for this app, so reminders can't show.")
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                        }
                        .font(.subheadline)
                    }
                }

                ForEach(mainKinds, id: \.self) { kind in
                    if let reminder = model.reminder(kind) {
                        ReminderSection(reminder: reminder)
                    }
                }

                ForEach(customReminders) { reminder in
                    ReminderSection(reminder: reminder)
                }

                if model.isPro, let weekly = model.reminder(.weeklyReview) {
                    ReminderSection(reminder: weekly)
                } else {
                    Section {
                        NavigationLink {
                            PaywallView()
                        } label: {
                            HStack {
                                Label("Sunday look-back", systemImage: "chart.bar")
                                Spacer()
                                Text("Pro").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Reminders")
            .navigationBarTitleDisplayMode(.inline)
            .brandRootBar()
        }
    }
}

private struct ReminderSection: View {
    @Environment(AppModel.self) private var model
    let reminder: Reminder

    private var title: String {
        switch reminder.kind {
        case .stepsBehind: return "Behind on steps"
        case .water: return "Water"
        case .moveBreak: return "Move break"
        case .bedtime: return "Bedtime"
        case .weeklyReview: return "Sunday look-back"
        case .period: return "Period coming"
        case .dailyNote: return "Morning progress note"
        case .medicine: return "Medicine"
        case .habit:
            return reminder.habitID.flatMap { model.habit($0)?.name } ?? "Habit"
        }
    }

    private var icon: String {
        switch reminder.kind {
        case .stepsBehind: return "figure.walk"
        case .water: return "drop.fill"
        case .moveBreak: return "figure.stand"
        case .bedtime: return "moon.fill"
        case .weeklyReview: return "chart.bar"
        case .period: return "drop.circle"
        case .dailyNote: return "sparkles"
        case .medicine: return "pills"
        case .habit: return reminder.habitID.flatMap { model.habit($0)?.icon } ?? "bell"
        }
    }

    private var explanation: String {
        switch reminder.kind {
        case .stepsBehind:
            return "Fires only if you're under your step goal, and says how many steps are left. The number can be up to an hour old, because iOS decides when the app may check Apple Health in the background."
        case .water:
            return "Every few hours inside the window. Stops for the day once you reach your water goal."
        case .moveBreak:
            return "A nudge to stand up and move inside your work hours."
        case .bedtime:
            return "A nudge to start winding down."
        case .weeklyReview:
            return "Opens your weekly look-back."
        case .period:
            return "A heads-up a few days before your next period."
        case .dailyNote:
            return "The same line as at the top of Today, as a notification. Skipped on days with nothing to say."
        case .medicine:
            return "Set in each medicine's settings."
        case .habit:
            return "Skipped once you've done this habit for the day."
        }
    }

    private var isOn: Binding<Bool> {
        Binding(get: { reminder.isOn },
                set: { on in Task { await model.setOn(reminder, on) } })
    }

    private var alarmOn: Binding<Bool> {
        Binding(get: { reminder.ringsAsAlarm },
                set: { on in Task { await model.setRingsAsAlarm(reminder, on) } })
    }

    private var footerText: String {
        guard reminder.isOn, reminder.ringsAsAlarm, reminder.canRingAsAlarm, AlarmService.isSupported else {
            return explanation
        }
        if model.alarmsDenied {
            return explanation + " Alarms are turned off for this app in Settings, so this comes as a normal notification."
        }
        return explanation + " Rings like a clock alarm, even in Silent mode or a Focus."
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Reminder, T>) -> Binding<T> {
        Binding(get: { reminder[keyPath: keyPath] },
                set: { value in
                    var r = reminder
                    r[keyPath: keyPath] = value
                    model.update(r)
                })
    }

    private func timeBinding(_ keyPath: WritableKeyPath<Reminder, TimeOfDay>) -> Binding<Date> {
        Binding(get: { reminder[keyPath: keyPath].date },
                set: { date in
                    var r = reminder
                    r[keyPath: keyPath] = TimeOfDay(date: date)
                    model.update(r)
                })
    }

    var body: some View {
        Section {
            Toggle(isOn: isOn) {
                Label(title, systemImage: icon)
            }
            if reminder.isOn {
                if reminder.repeatsInWindow {
                    DatePicker("From", selection: timeBinding(\.windowStart), displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: timeBinding(\.windowEnd), displayedComponents: .hourAndMinute)
                    Picker("Every", selection: binding(\.intervalMinutes)) {
                        Text("30 minutes").tag(30)
                        Text("45 minutes").tag(45)
                        Text("1 hour").tag(60)
                        Text("90 minutes").tag(90)
                        Text("2 hours").tag(120)
                        Text("3 hours").tag(180)
                    }
                } else {
                    DatePicker("Time", selection: timeBinding(\.time), displayedComponents: .hourAndMinute)
                }
                WeekdayPicker(selection: binding(\.weekdays))
                    .padding(.vertical, 4)
                if reminder.canRingAsAlarm && AlarmService.isSupported {
                    Toggle(isOn: alarmOn) {
                        Label("Ring as an alarm", systemImage: "alarm")
                    }
                }
            }
        } footer: {
            Text(footerText)
        }
    }
}
