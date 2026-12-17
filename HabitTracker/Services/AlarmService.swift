import Foundation
import SwiftUI
import HabitCore
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Rings chosen reminders as real alarms with Apple's AlarmKit (iOS 26 and later):
/// full screen, with sound, even in Silent mode or a Focus. Older iOS keeps them as notifications.
enum AlarmService {
    static var isSupported: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    /// Asks once; later calls return the saved answer.
    static func requestPermission() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .authorized: return true
            case .denied: return false
            default:
                return (try? await AlarmManager.shared.requestAuthorization()) == .authorized
            }
        }
        #endif
        return false
    }

    static var isDenied: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return AlarmManager.shared.authorizationState == .denied }
        #endif
        return false
    }

    /// Makes the app's alarms match `plan`. Returns the items it couldn't set as alarms,
    /// so the caller can send them as notifications instead.
    static func apply(_ plan: [PlannedNotification]) async -> [PlannedNotification] {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            return await AlarmScheduler.apply(plan)
        }
        #endif
        return plan
    }

    /// A stable alarm id for a planned item, so re-planning leaves unchanged alarms alone.
    static func uuid(for key: String) -> UUID {
        func fnv(_ seed: UInt64) -> UInt64 {
            var h: UInt64 = 0xcbf29ce484222325 ^ seed
            for b in key.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            return h
        }
        let a = fnv(0), b = fnv(0x9e3779b97f4a7c15)
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8((a >> (8 * UInt64(i))) & 0xff)
            bytes[8 + i] = UInt8((b >> (8 * UInt64(i))) & 0xff)
        }
        bytes[6] = (bytes[6] & 0x0f) | 0x50   // version 5 style
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct HabitAlarmData: AlarmMetadata {
    var kind: String = ""
}

@available(iOS 26.0, *)
enum AlarmScheduler {
    static func apply(_ plan: [PlannedNotification]) async -> [PlannedNotification] {
        let manager = AlarmManager.shared
        let wanted = Dictionary(plan.map { (AlarmService.uuid(for: $0.id), $0) }, uniquingKeysWith: { a, _ in a })
        let existing = Set(((try? manager.alarms) ?? []).map(\.id))

        for id in existing where wanted[id] == nil {
            try? manager.cancel(id: id)
        }
        guard !plan.isEmpty else { return [] }
        guard manager.authorizationState == .authorized else { return plan }

        var failed: [PlannedNotification] = []
        for (id, item) in wanted where !existing.contains(id) {
            let alert = AlarmPresentation.Alert(
                title: LocalizedStringResource("\(item.title)"),
                stopButton: AlarmButton(text: "Done", textColor: .white, systemImageName: "checkmark"),
                secondaryButton: nil,
                secondaryButtonBehavior: nil)
            let attributes = AlarmAttributes<HabitAlarmData>(presentation: AlarmPresentation(alert: alert),
                                                             metadata: HabitAlarmData(kind: item.kind.rawValue),
                                                             tintColor: .green)
            do {
                _ = try await manager.schedule(id: id, configuration: .alarm(schedule: .fixed(item.date),
                                                                            attributes: attributes))
            } catch {
                failed.append(item)
            }
        }
        return failed
    }
}
#endif
