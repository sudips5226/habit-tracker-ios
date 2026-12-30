import Foundation
import WatchConnectivity
import HabitCore

/// The iPhone's side of the Apple Watch link.
///
/// Sends today's snapshot to the watch whenever the data changes, and logs the
/// glasses of water tapped on the watch. Watch taps arrive through
/// transferUserInfo, which iOS queues until the phone can take them.
final class WatchLink: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchLink()

    private let appliedKey = "watch.appliedTaps"
    private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }

    func start() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    /// The last 50 watch taps this phone has logged.
    var appliedTaps: [UUID] {
        (UserDefaults.standard.stringArray(forKey: appliedKey) ?? []).compactMap(UUID.init(uuidString:))
    }

    private func markApplied(_ id: UUID) {
        var ids = appliedTaps.map(\.uuidString)
        ids.append(id.uuidString)
        UserDefaults.standard.set(Array(ids.suffix(50)), forKey: appliedKey)
    }

    private let appliedActionsKey = "watch.appliedActions"

    /// The last 100 watch ticks and dose marks this phone has applied.
    var appliedActions: [UUID] {
        (UserDefaults.standard.stringArray(forKey: appliedActionsKey) ?? []).compactMap(UUID.init(uuidString:))
    }

    private func markActionApplied(_ id: UUID) {
        var ids = appliedActions.map(\.uuidString)
        ids.append(id.uuidString)
        UserDefaults.standard.set(Array(ids.suffix(100)), forKey: appliedActionsKey)
    }

    /// Sends today's snapshot. Cheap: the watch only ever keeps the newest one.
    @MainActor
    func push(_ data: AppData) {
        guard let session, session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled else { return }
        let snapshot = WatchSnapshot(data, day: DayKey.key(for: Date()), appliedTaps: appliedTaps,
                                     appliedActions: appliedActions)
        guard let payload = snapshot.encoded() else { return }
        try? session.updateApplicationContext(["snapshot": payload])
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        Task { @MainActor in self.push(AppModel.shared.data) }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.push(AppModel.shared.data) }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // A different watch was paired; start again with it.
        session.activate()
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let payload = userInfo["action"] as? Data, let action = WatchAction.decode(payload) {
            Task { @MainActor in
                if !self.appliedActions.contains(action.id) {
                    self.markActionApplied(action.id)
                    AppModel.shared.applyWatchAction(action)
                } else {
                    self.push(AppModel.shared.data)
                }
            }
            return
        }
        guard let payload = userInfo["tap"] as? Data, let tap = WatchTap.decode(payload) else { return }
        Task { @MainActor in
            if !self.appliedTaps.contains(tap.id) {
                self.markApplied(tap.id)
                AppModel.shared.applyWatchTap(tap)
            } else {
                self.push(AppModel.shared.data)
            }
        }
    }
}
