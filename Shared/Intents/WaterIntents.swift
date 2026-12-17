import AppIntents
import HabitCore

/// "Log a glass of water" for Siri, Shortcuts and the Action button.
struct LogWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a Glass of Water"
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let glance = try HabitData.logGlassOfWater(source: .siri)
        return .result(dialog: "\(glance.waterSpoken)")
    }
}

/// The + button on the water widget.
struct LogWaterFromWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a Glass of Water"
    static let openAppWhenRun: Bool = false
    static let isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        try HabitData.logGlassOfWater(source: .widget)
        return .result()
    }
}

/// The Control Center (and Lock Screen) water button.
struct LogWaterFromControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Water"
    static let openAppWhenRun: Bool = false
    static let isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        try HabitData.logGlassOfWater(source: .control)
        return .result()
    }
}
