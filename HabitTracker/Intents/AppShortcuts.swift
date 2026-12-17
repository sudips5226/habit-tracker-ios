import AppIntents
import HabitCore

/// "How many steps today" for Siri and Shortcuts. Runs in the app so it can ask
/// Apple Health for a fresh count; falls back to the last saved one.
struct StepsTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Steps Today"
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let model = AppModel.shared
        model.reload()
        await model.refreshHealth(days: 1)
        let glance = HabitData.glance()
        return .result(value: Int(glance.steps?.value ?? 0), dialog: "\(glance.stepsSpoken)")
    }
}

/// The phrases Siri knows without any setup.
struct HabitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogWaterIntent(),
            phrases: [
                "Log a glass of water in \(.applicationName)",
                "Log water in \(.applicationName)",
                "Add a glass of water in \(.applicationName)",
            ],
            shortTitle: "Log Water",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: StepsTodayIntent(),
            phrases: [
                "How many steps today in \(.applicationName)",
                "My steps in \(.applicationName)",
                "\(.applicationName) steps",
            ],
            shortTitle: "Steps Today",
            systemImageName: "figure.walk"
        )
    }
}
