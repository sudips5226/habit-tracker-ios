import SwiftUI
import UIKit
import Combine
import HabitCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var showWelcome = false
    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "checkmark.circle") }
                .tag(0)
            InsightsView()
                .tabItem { Label("Insights", systemImage: "chart.bar") }
                .tag(4)
            if model.showsMedicinesTab {
                MedicinesTab()
                    .tabItem { Label("Medicines", systemImage: "pills") }
                    .tag(5)
            }
            if model.cycle.enabled {
                CycleView()
                    .tabItem { Label("Cycle", systemImage: "drop") }
                    .tag(3)
            }
            RemindersView()
                .tabItem { Label("Reminders", systemImage: "bell") }
                .tag(1)
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView(asSheet: true)
        }
        .sheet(isPresented: $model.showAddMedicine) {
            AddMedicineSheet()
        }
        .sheet(isPresented: Binding(get: { model.importedMedicines != nil }, set: { if !$0 { model.importedMedicines = nil } })) {
            ImportMedicinesSheet()
        }
        .alert("Couldn't open the medicine file",
               isPresented: Binding(get: { model.importProblem != nil }, set: { if !$0 { model.importProblem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.importProblem ?? "")
        }
        .onOpenURL { url in model.openMedicineFile(url) }
        .onChange(of: model.showsMedicinesTab) { _, shows in
            if !shows && model.tab == 5 { model.tab = 0 }
        }
        .onAppear {
            showWelcome = !model.data.settings.onboarded
        }
        .sheet(isPresented: $showWelcome) {
            WelcomeView()
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: Binding(get: { model.showLookBack && !showWelcome },
                                    set: { model.showLookBack = $0 })) {
            LookBackView()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            guard scenePhase == .active else { return }
            Task { await model.becameActive() }
        }
        .task(id: scenePhase) { if scenePhase == .active { await Syncing.shared.watch() } }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await model.becameActive() }
            case .background:
                AppModel.scheduleAppRefresh()
                Syncing.shared.leaving()
            default:
                break
            }
        }
    }
}
