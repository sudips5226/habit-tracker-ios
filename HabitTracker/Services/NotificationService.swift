import Foundation
import UserNotifications
import HabitCore

/// Turns the planner's list into local notifications. Everything stays on the
/// phone: no push server.
enum NotificationService {
    static var center: UNUserNotificationCenter { .current() }

    /// Asks once; later calls return the saved answer.
    static func requestPermission() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        @unknown default:
            return false
        }
    }

    /// Dose notifications carry a Taken button.
    static let doseCategory = "DOSE"
    static let takenAction = "DOSE_TAKEN"

    static func registerCategories() {
        let taken = UNNotificationAction(identifier: takenAction, title: "Taken", options: [])
        let dose = UNNotificationCategory(identifier: doseCategory, actions: [taken], intentIdentifiers: [],
                                          options: [.hiddenPreviewsShowTitle])
        center.setNotificationCategories([dose])
    }

    /// The medicine, day and time in a dose notification's id ("dose-<uuid>-<day>-<minutes>[-follow]").
    static func dose(fromID id: String) -> (medicineID: UUID, day: String, slot: TimeOfDay)? {
        guard id.hasPrefix("dose-") else { return nil }
        let rest = id.dropFirst(5)
        guard rest.count > 36, let uuid = UUID(uuidString: String(rest.prefix(36))) else { return nil }
        let parts = rest.dropFirst(37).split(separator: "-")
        guard parts.count >= 4, let minutes = Int(parts[3]) else { return nil }
        return (uuid, "\(parts[0])-\(parts[1])-\(parts[2])", TimeOfDay(minutes: minutes))
    }

    static func isDenied() async -> Bool {
        await center.notificationSettings().authorizationStatus == .denied
    }

    /// Replaces every pending notification with the new plan.
    static func apply(_ plan: [PlannedNotification], calendar: Calendar = .current) async {
        center.removeAllPendingNotificationRequests()
        guard !plan.isEmpty else { return }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }

        for item in plan {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.threadIdentifier = item.kind.rawValue
            if item.kind == .medicine {
                content.categoryIdentifier = Self.doseCategory
            }
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            let request = UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }
}
