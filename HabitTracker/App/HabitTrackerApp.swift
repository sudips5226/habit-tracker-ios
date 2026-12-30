import SwiftUI
import UserNotifications
import CloudKit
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
        NotificationService.registerCategories()
        // Apple Health wakes the app in the background when new steps arrive;
        // the observer has to be set up again at every launch for that to work.
        AppModel.shared.startBackgroundWork()
        ProStore.shared.start()
        WatchLink.shared.start()
        return true
    }

    /// A scene delegate only to receive buddy invitations (CloudKit share links).
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }

    /// Show reminders even while the app is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// A tap on the Sunday look-back reminder opens the look-back.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == NotificationService.takenAction,
           let dose = NotificationService.dose(fromID: response.notification.request.identifier) {
            await MainActor.run { AppModel.shared.markDose(medicineID: dose.medicineID, day: dose.day, slot: dose.slot) }
            return
        }
        let thread = response.notification.request.content.threadIdentifier
        guard thread == ReminderKind.weeklyReview.rawValue else { return }
        await MainActor.run { AppModel.shared.showLookBack = true }
    }
}

/// Receives a tapped buddy invitation, whether the app was running or not.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Task { @MainActor in await BuddyService.shared.accept(metadata) }
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Task { @MainActor in await BuddyService.shared.accept(cloudKitShareMetadata) }
    }
}
