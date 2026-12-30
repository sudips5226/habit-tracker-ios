import Foundation
import WidgetKit
import HabitCore

extension Notification.Name {
    /// Posted when something other than the app's screens changed the saved data
    /// (a Siri or Shortcuts action run inside the app's process).
    static let habitDataChanged = Notification.Name("app.tinystride.dataChanged")
}

/// Reading and writing the saved habits from places that aren't the app's screens:
/// widgets, the Control Center button, Siri and Shortcuts.
enum HabitData {
    enum Failure: Error, CustomLocalizedStringResourceConvertible {
        case noSharedStorage

        var localizedStringResource: LocalizedStringResource {
            "This install can't share data with its widgets. Log water in the app instead."
        }
    }

    static var store: HabitFileStore { HabitFileStore(directory: AppGroup.dataDirectory) }

    /// True inside the widget extension, false inside the app.
    static var inExtension: Bool { Bundle.main.bundleURL.pathExtension == "appex" }

    /// The extension can only reach the app's data through the App Group.
    static var canReachData: Bool { !inExtension || AppGroup.isShared }

    static func glance(at date: Date = Date()) -> Glance {
        Glance(store.load(), day: DayKey.key(for: date), now: date)
    }

    /// Adds one glass to today, refreshes the widgets and tells the app.
    @discardableResult
    static func logGlassOfWater(source: LogSource) throws -> Glance {
        guard canReachData else { throw Failure.noSharedStorage }
        let day = DayKey.key(for: Date())
        let data = try store.update { _ = $0.logGlassOfWater(day: day, source: source) }
        WidgetCenter.shared.reloadAllTimelines()
        NotificationCenter.default.post(name: .habitDataChanged, object: nil)
        return Glance(data, day: day)
    }
}
