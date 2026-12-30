import Foundation
import Observation
import HealthKit
import WatchConnectivity
import WidgetKit
import WatchKit
import HabitCore

/// The watch app's state: the iPhone's latest snapshot, glasses tapped here that
/// the iPhone hasn't confirmed yet, and today's steps read from Apple Health on
/// the watch itself.
@MainActor
@Observable
final class WatchModel {
    static let shared = WatchModel()

    private(set) var snapshot: WatchSnapshot?
    private(set) var pending: [WatchTap] = []
    private(set) var pendingActions: [WatchAction] = []
    private(set) var healthSteps: Double?
    private(set) var today = DayKey.key(for: Date())

    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private let folder: URL

    init() {
        if let container = AppGroup.container {
            folder = container.appendingPathComponent("Watch", isDirectory: true)
        } else {
            folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Watch", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if Self.isScreenshotMode {
            snapshot = WatchSnapshot(Demo.data(today: today), day: today)
            return
        }
        snapshot = (try? Data(contentsOf: file("snapshot.json"))).flatMap(WatchSnapshot.decode)
        pending = (try? Data(contentsOf: file("pending.json")))
            .flatMap { try? JSONDecoder().decode([WatchTap].self, from: $0) } ?? []
        pendingActions = (try? Data(contentsOf: file("actions.json")))
            .flatMap { try? JSONDecoder().decode([WatchAction].self, from: $0) } ?? []
    }

    /// App Store screenshots: sample data, no iPhone and no Apple Health prompt.
    static let isScreenshotMode = ProcessInfo.processInfo.arguments.contains("-screenshots")
    static var startsOnHabits: Bool { ProcessInfo.processInfo.arguments.contains("habits") }

    var displayName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? "Tinystride"
    }

    var water: Glance.Item? { snapshot?.water(on: today, pending: pending) }
    var steps: Glance.Item? { snapshot?.steps(on: today, health: healthSteps) }

    /// Taps not yet sent through or confirmed by the iPhone.
    var waitingForPhone: Int { snapshot?.unconfirmed(pending).count ?? pending.count }

    /// Ticks and dose marks the iPhone hasn't confirmed yet.
    var actionsWaiting: Int { snapshot?.unconfirmed(pendingActions).count ?? pendingActions.count }

    var doses: [WatchDose] { snapshot?.doses(today: today, pending: pendingActions) ?? [] }

    func isDone(_ item: WatchSnapshot.Item) -> Bool {
        snapshot?.isDone(item, today: today, pending: pendingActions) ?? false
    }

    /// Ticks or unticks a habit here at once and sends it to the iPhone.
    func toggle(_ item: WatchSnapshot.Item) {
        today = DayKey.key(for: Date())
        let done = isDone(item)
        send(WatchAction(kind: done ? .untick : .tick, target: item.id, day: today))
        WKInterfaceDevice.current().play(done ? .click : .success)
    }

    func mark(_ dose: WatchDose, _ kind: WatchAction.Kind) {
        send(WatchAction(kind: kind, target: dose.medicineID, day: dose.day, slot: dose.slot))
        WKInterfaceDevice.current().play(kind == .taken ? .success : .click)
    }

    private func send(_ action: WatchAction) {
        pendingActions.append(action)
        saveActions()
        WatchSync.shared.send(action)
    }

    /// Whether the iPhone can be reached right now (otherwise marks wait in a queue).
    var phoneReachable: Bool { WCSession.isSupported() && WCSession.default.isReachable }

    // MARK: Actions

    func start() {
        guard !Self.isScreenshotMode else { return }
        WatchSync.shared.start()
    }

    /// On launch and whenever the app comes to the front.
    func refresh() async {
        today = DayKey.key(for: Date())
        guard !Self.isScreenshotMode else { return }
        await readSteps()
        saveGlance()
    }

    /// One glass, logged here at once and sent to the iPhone (queued if it's out of reach).
    func addGlass() {
        today = DayKey.key(for: Date())
        let tap = WatchTap(day: today)
        pending.append(tap)
        savePending()
        WatchSync.shared.send(tap)
        WKInterfaceDevice.current().play(water?.done == true ? .success : .click)
        saveGlance()
    }

    /// A new snapshot from the iPhone.
    func received(_ new: WatchSnapshot) {
        snapshot = new
        if let data = new.encoded() { try? data.write(to: file("snapshot.json"), options: .atomic) }
        pending = new.unconfirmed(pending)
        savePending()
        pendingActions = new.unconfirmed(pendingActions)
        saveActions()
        saveGlance()
    }

    // MARK: Apple Health

    private func readSteps() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let type = HKQuantityType(.stepCount)
        do {
            try await health.requestAuthorization(toShare: [], read: [type])
            let start = Calendar.current.startOfDay(for: Date())
            let predicate = HKQuery.predicateForSamples(withStart: start, end: nil)
            let query = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: predicate),
                                                    options: .cumulativeSum)
            healthSteps = try await query.result(for: health)?.sumQuantity()?.doubleValue(for: .count())
        } catch {
            // No access or no data: fall back to the iPhone's saved count.
        }
    }

    // MARK: Files

    private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }

    private func saveActions() {
        if let data = try? JSONEncoder().encode(pendingActions) {
            try? data.write(to: file("actions.json"), options: .atomic)
        }
    }

    private func savePending() {
        if let data = try? JSONEncoder().encode(pending) { try? data.write(to: file("pending.json"), options: .atomic) }
    }

    /// What the watch-face complication shows.
    private func saveGlance() {
        let glance = WatchGlance(day: today, pro: snapshot?.pro ?? false, water: water, steps: steps)
        if let data = try? JSONEncoder().encode(glance) {
            try? data.write(to: file("glance.json"), options: .atomic)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// The watch's side of the iPhone link.
final class WatchSync: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchSync()

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// transferUserInfo is queued by the system and delivered when the iPhone is reachable.
    func send(_ tap: WatchTap) {
        guard WCSession.isSupported(), let payload = tap.encoded() else { return }
        WCSession.default.transferUserInfo(["tap": payload])
    }

    func send(_ action: WatchAction) {
        guard WCSession.isSupported(), let payload = action.encoded() else { return }
        WCSession.default.transferUserInfo(["action": payload])
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        if let payload = context["snapshot"] as? Data, let snapshot = WatchSnapshot.decode(payload) {
            Task { @MainActor in WatchModel.shared.received(snapshot) }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let payload = context["snapshot"] as? Data, let snapshot = WatchSnapshot.decode(payload) else { return }
        Task { @MainActor in WatchModel.shared.received(snapshot) }
    }
}
