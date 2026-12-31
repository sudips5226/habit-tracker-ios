import SwiftUI
import HabitCore

struct SettingsView: View {
    @State private var shotPage: String? = AppModel.screenshotScreen
    /// Opened from the gear at the top right, as a sheet with a Done button.
    var asSheet = false
    @Environment(\.dismiss) private var dismiss

    private func shotBinding(_ name: String) -> Binding<Bool> {
        Binding(get: { shotPage == name }, set: { if !$0 { shotPage = nil } })
    }

    @Environment(AppModel.self) private var model
    @State private var pendingDelete: Habit?

    private let glassSizes: [Double] = [200, 250, 300, 350, 400, 500]

    var body: some View {
        NavigationStack {
            Form {
                proSection
                healthSection
                goalsSection
                habitsSection
                todayScreenSection
                medicinesSection
                buddySection
                cycleSection
                syncSection
                BackupSection()
                aboutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            // Screenshots of the Medicines and Buddy pages.
            .navigationDestination(isPresented: shotBinding("buddy")) { BuddyView() }
            .navigationDestination(isPresented: Binding(get: { shotPage?.hasPrefix("sync") == true }, set: { if !$0 { shotPage = nil } })) { SyncView() }
            .toolbar {
                if asSheet {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.foregroundStyle(.white)
                    }
                }
            }
            .brandHeader("Settings", subtitle: "Habits, medicines, buddy and backups.", systemImage: "gearshape.fill")
            .confirmationDialog("Delete \(pendingDelete?.name ?? "habit")?",
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Delete habit and history", role: .destructive) {
                    if let h = pendingDelete { model.delete(h) }
                    pendingDelete = nil
                }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            } message: {
                Text("This removes the habit, everything logged for it and its reminder.")
            }
        }
    }

    // MARK: Today screen

    private var todayScreenSection: some View {
        Section {
            Toggle(isOn: Binding(get: { model.data.settings.showProgressNote },
                                 set: { on in model.updateSettings { $0.showProgressNote = on } })) {
                Label("Progress note", systemImage: "sparkles")
            }
            Toggle(isOn: Binding(get: { model.data.settings.showDailyLine },
                                 set: { on in model.updateSettings { $0.showDailyLine = on } })) {
                Label("Daily line", systemImage: "text.quote")
            }
        } header: {
            Text("Top of Today")
        } footer: {
            Text("The progress note is one line about your own habits, worked out from what you logged up to yesterday. The daily line is a short line that changes each day; the Daily line widget shows the same one.")
        }
    }

    // MARK: Medicines

    private var medicinesSection: some View {
        Section {
            NavigationLink {
                MedicinesView()
            } label: {
                LabeledContent {
                    Text(model.medicines.active.isEmpty ? "None" : "\(model.medicines.active.count)")
                } label: {
                    Label("Medicines", systemImage: "pills")
                }
            }
            Toggle(isOn: Binding(get: { model.data.settings.widgetMedicineNames },
                                 set: { on in model.updateSettings { $0.widgetMedicineNames = on } })) {
                Label("Medicine names in widgets", systemImage: "lock.rectangle")
            }
            NavigationLink {
                DoctorReportView()
            } label: {
                Label("Doctor summary (PDF)", systemImage: "doc.richtext")
            }
        } footer: {
            Text("Each dose shows on Today as a card with a Taken button. Widgets and the lock screen say \"Medicine\" unless you turn names on, and a medicine with a hidden name always stays hidden. The doctor summary is a PDF of what you logged, with only the parts you pick.")
        }
    }

    // MARK: Buddy

    private var buddySection: some View {
        Section {
            NavigationLink {
                BuddyView()
            } label: {
                LabeledContent {
                    Text(model.data.buddy.isSharing ? "Sharing" : "Off")
                } label: {
                    Label("Buddy", systemImage: "person.2")
                }
            }
        } footer: {
            Text("Share whether you ticked chosen habits with someone, and see theirs.")
        }
    }

    // MARK: Sync

    private var syncSection: some View {
        Section {
            NavigationLink {
                SyncView()
            } label: {
                LabeledContent {
                    Text(Syncing.shared.status.stopped ? "Stopped" : Syncing.shared.isOn ? "On" : "Off")
                } label: {
                    Label("Sync with your other phone", systemImage: "arrow.triangle.2.circlepath")
                }
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("Optional. Keeps an iPhone and an Android phone the same.")
        }
    }

    // MARK: Cycle

    private var cycleSection: some View {
        Section {
            Toggle(isOn: Binding(get: { model.cycle.enabled },
                                 set: { on in model.updateCycle { $0.enabled = on } })) {
                Label("Period tracker", systemImage: "drop")
            }
            if model.cycle.enabled {
                NavigationLink {
                    CycleSettingsView()
                } label: {
                    Label("Cycle settings", systemImage: "slider.horizontal.3")
                }
            }
        } header: {
            Text("Cycle")
        } footer: {
            Text("Adds a Cycle tab for logging periods and seeing predictions. Turning it off hides the tab and keeps what you've logged.")
        }
    }

    // MARK: Pro

    private var proSection: some View {
        Section {
            NavigationLink {
                PaywallView()
            } label: {
                Label(model.isPro ? "Pro is unlocked" : "Unlock Pro", systemImage: "star.fill")
            }
            if model.isPro {
                NavigationLink {
                    ExportView()
                } label: {
                    Label("Export data as CSV", systemImage: "square.and.arrow.up")
                }
            }
        } footer: {
            if !model.isPro {
                Text("One-time purchase: your month report, the doctor summary PDF, the Sunday look-back, sleep, the Apple Watch app, export and unlimited habits.")
            }
        }
    }

    // MARK: Apple Health

    private var healthSection: some View {
        Section {
            Toggle(isOn: Binding(get: { model.usesHealth },
                                 set: { on in Task { await model.setUseHealth(on) } })) {
                Label("Steps and exercise from Apple Health", systemImage: "heart.fill")
            }
            if model.usesHealth {
                Button {
                    Task { await model.refreshHealth() }
                } label: {
                    HStack {
                        Text("Update from Apple Health now")
                        if model.isRefreshingHealth {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
            }
            if let message = model.healthMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Apple Health")
        } footer: {
            Text("The app only reads steps, exercise minutes, workouts and, with Pro, sleep. If you said no in Apple Health, steps stay at 0: allow them in the Health app under Sharing > Apps, or turn this off to log by hand.")
        }
    }

    // MARK: Goals

    private var goalsSection: some View {
        let settings = model.data.settings
        return Section("Goals and units") {
            if let steps = model.data.habit(.steps) {
                Stepper("Steps: \(Format.whole(steps.goal))",
                        value: Binding(get: { steps.goal }, set: { model.setGoal(.steps, $0) }),
                        in: 1000...50000, step: 500)
            }
            if let exercise = model.data.habit(.exercise) {
                Stepper("Exercise: \(Format.whole(exercise.goal)) min",
                        value: Binding(get: { exercise.goal }, set: { model.setGoal(.exercise, $0) }),
                        in: 5...240, step: 5)
            }
            if let water = model.data.habit(.water) {
                Stepper("Water: \(model.data.waterAmount(water.goal)) \(model.data.waterUnitName)",
                        value: Binding(get: { water.goal },
                                       set: { model.setGoal(.water, $0) }),
                        in: 250...6000, step: settings.waterUnit == .glasses ? settings.glassML : 250)
            }
            Picker("Water in", selection: Binding(get: { settings.waterUnit },
                                                  set: { unit in model.updateSettings { $0.waterUnit = unit } })) {
                Text("Glasses").tag(WaterUnit.glasses)
                Text("Millilitres").tag(WaterUnit.millilitres)
            }
            Picker("Glass size", selection: Binding(get: { settings.glassML },
                                                    set: { ml in model.updateSettings { $0.glassML = ml } })) {
                ForEach(glassSizes, id: \.self) { ml in
                    Text("\(Format.whole(ml)) ml").tag(ml)
                }
            }
        }
    }

    // MARK: Habits

    private var habitsSection: some View {
        Section {
            ForEach([HabitKind.steps, .exercise, .water], id: \.self) { kind in
                if let habit = model.data.habit(kind) {
                    Toggle(isOn: Binding(get: { habit.enabled }, set: { model.setEnabled(kind, $0) })) {
                        Label(habit.name, systemImage: habit.icon)
                    }
                }
            }
            ForEach(model.data.habits.filter { $0.kind == .custom && !$0.archived }) { habit in
                Toggle(isOn: Binding(get: { habit.enabled }, set: { on in
                    var h = habit
                    h.enabled = on
                    model.update(h)
                })) {
                    Label(habit.name, systemImage: habit.icon)
                }
                .swipeActions {
                    Button(role: .destructive) { pendingDelete = habit } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
            let archived = model.data.habits.filter { $0.kind == .custom && $0.archived }
            if !archived.isEmpty {
                NavigationLink {
                    ArchivedHabitsView()
                } label: {
                    Label("Archived habits (\(archived.count))", systemImage: "archivebox")
                }
            }
            ForEach([HabitKind.sleep], id: \.self) { kind in
                if model.isPro, let habit = model.data.habit(kind) {
                    Toggle(isOn: Binding(get: { habit.enabled },
                                         set: { on in Task { await model.setProHabit(kind, on) } })) {
                        Label(habit.name, systemImage: habit.icon)
                    }
                } else {
                    NavigationLink {
                        PaywallView()
                    } label: {
                        HStack {
                            Label("Sleep", systemImage: "bed.double.fill")
                            Spacer()
                            Text("Pro").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: {
            Text("Habits on the Today screen")
        } footer: {
            Text(model.isPro
                 ? "Add habits of your own with + on the Today screen. Swipe left on one here to delete it, or archive it from its History page. Sleep is read from Apple Health when it's connected."
                 : "Free version: up to \(Defaults.freeCustomHabits) habits of your own. Add them with + on the Today screen. Swipe left on one here to delete it, or archive it from its History page.")
        }
    }

    // MARK: About

    private var aboutSection: some View {
        Section {
            LabeledContent("App", value: model.displayName)
            LabeledContent("Version", value: version)
            if !AppGroup.isShared {
                Text("This build has no shared App Group, so the widgets and the Control Center button can't see your data. That's expected for some sideloaded builds and goes away in a signed build.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("About")
        } footer: {
            Text(Syncing.shared.isOn || model.data.buddy.isSharing
                 ? "No ads, no tracking. Only what you sync or share leaves this iPhone."
                 : "Everything stays on this iPhone unless you turn on Sync or Buddy. No ads, no tracking.")
        }
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}

/// Archived habits: bring one back to Today, or delete it for good.
struct ArchivedHabitsView: View {
    @Environment(AppModel.self) private var model
    @State private var pendingDelete: Habit?
    @State private var limitHit = false

    var body: some View {
        List {
            ForEach(model.data.habits.filter { $0.kind == .custom && $0.archived }) { habit in
                HStack {
                    Label(habit.name, systemImage: habit.icon)
                    Spacer()
                    Button("Restore") {
                        if !model.unarchive(habit) { limitHit = true }
                    }
                    .buttonStyle(.borderless)
                }
                .swipeActions {
                    Button(role: .destructive) { pendingDelete = habit } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle("Archived habits")
        .brandBar()
        .confirmationDialog("Delete \(pendingDelete?.name ?? "habit")?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete habit and history", role: .destructive) {
                if let h = pendingDelete { model.delete(h) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
        .alert("You're at the free limit", isPresented: $limitHit) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Archive or delete another habit first, or unlock Pro for unlimited habits.")
        }
    }
}
