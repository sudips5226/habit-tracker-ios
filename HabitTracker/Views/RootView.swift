import SwiftUI
import UIKit
import Combine
import HabitCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var showWelcome = false
    @State private var tab: Int = {
        switch AppModel.screenshotScreen {
        case "reminders": return 1
        case "settings", "medicines", "buddy": return 2
        case "cycle": return 3
        case "insights": return 4
        default: return 0
        }
    }()

    var body: some View {
        TabView(selection: $tab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "checkmark.circle") }
                .tag(0)
            InsightsView()
                .tabItem { Label("Insights", systemImage: "chart.bar") }
                .tag(4)
            if model.cycle.enabled {
                CycleView()
                    .tabItem { Label("Cycle", systemImage: "drop") }
                    .tag(3)
            }
            RemindersView()
                .tabItem { Label("Reminders", systemImage: "bell") }
                .tag(1)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(2)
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
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await model.becameActive() }
            case .background:
                AppModel.scheduleAppRefresh()
            default:
                break
            }
        }
    }
}
