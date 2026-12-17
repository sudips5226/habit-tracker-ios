import SwiftUI
import HabitCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var showWelcome = false

    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Today", systemImage: "checkmark.circle") }
            RemindersView()
                .tabItem { Label("Reminders", systemImage: "bell") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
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
