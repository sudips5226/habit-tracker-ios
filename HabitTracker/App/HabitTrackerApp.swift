import SwiftUI
import UserNotifications
import HabitCore

@main
struct HabitTrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        // Backup for Apple Health's background delivery: iOS runs this now and then.
        .backgroundTask(.appRefresh(AppModel.refreshTaskID)) {
            await AppModel.backgroundUpdate()
            await MainActor.run { AppModel.scheduleAppRefresh() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Apple Health wakes the app in the background when new steps arrive;
        // the observer has to be set up again at every launch for that to work.
        AppModel.shared.startBackgroundWork()
        ProStore.shared.start()
        WatchLink.shared.start()
        return true
    }

    /// Show reminders even while the app is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// A tap on the Sunday look-back reminder opens the look-back.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let thread = response.notification.request.content.threadIdentifier
        guard thread == ReminderKind.weeklyReview.rawValue else { return }
        await MainActor.run { AppModel.shared.showLookBack = true }
    }
}
