import Foundation
import Observation
import CloudKit
import HabitCore

/// Buddy sharing through iCloud (CloudKit sharing).
///
/// Each person keeps their card in a zone of their own private iCloud database
/// and shares that whole zone, read-only, with the people they invite. A buddy
/// reads it from their shared database. The developer has no access to either.
///
/// It needs an iCloud container on the App ID, so it is off unless the build sets
/// `TSCloudKitContainer` in Info.plist (build setting TS_CLOUDKIT_CONTAINER).
/// Without it nothing here touches CloudKit, because CloudKit stops the app when
/// it is asked for a container the app isn't entitled to.
@MainActor
@Observable
final class BuddyService {
    static let shared = BuddyService()

    static let containerID: String? = {
        let id = (Bundle.main.object(forInfoDictionaryKey: "TSCloudKitContainer") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return id.hasPrefix("iCloud.") ? id : nil
    }()

    /// One buddy's card, read from the shared database.
    struct Received: Identifiable, Hashable {
        let zoneID: CKRecordZone.ID
        let card: BuddyCard
        var id: String { zoneID.ownerName + "/" + zoneID.zoneName }
    }

    enum Account: Equatable { case unknown, available, noAccount, restricted, unavailable }

    private(set) var account: Account = .unknown
    private(set) var buddies: [Received] = []
    private(set) var isWorking = false
    /// The last problem, in plain words, for the Buddy screen.
    var message: String?

    var isAvailable: Bool { Self.containerID != nil }

    @ObservationIgnored private lazy var container: CKContainer? = Self.containerID.map { CKContainer(identifier: $0) }
    @ObservationIgnored private var pushTask: Task<Void, Never>?

    private static let zoneName = "Buddy"
    private static let recordType = "BuddyCard"
    private let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
    private var cardID: CKRecord.ID { CKRecord.ID(recordName: "card", zoneID: zoneID) }
    private var shareID: CKRecord.ID { CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID) }

    // MARK: - Account

    func checkAccount() async {
        guard let container else { return }
        do {
            switch try await container.accountStatus() {
            case .available: account = .available
            case .noAccount: account = .noAccount
            case .restricted: account = .restricted
            default: account = .unavailable
            }
        } catch {
            account = .unavailable
        }
    }

    // MARK: - Sharing my card

    /// Saves the card and makes (or finds) the zone-wide share, for the sharing sheet.
    func prepareShare(card: BuddyCard) async throws -> CKShare {
        guard let container else { throw BuddyError.notInThisBuild }
        let db = container.privateCloudDatabase
        isWorking = true
        defer { isWorking = false }
        _ = try await db.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        if let existing = try? await db.record(for: shareID) as? CKShare {
            try await save(card, in: db)
            return existing
        }
        let share = CKShare(recordZoneID: zoneID)
        let title = card.name.isEmpty ? "My Tinystride habits" : "\(card.name)'s Tinystride habits"
        share[CKShare.SystemFieldKey.title] = title as CKRecordValue
        share.publicPermission = .none          // only people who are invited
        let record = makeRecord(card)
        do {
            // Atomic in a custom zone: the card and the share are saved together or not at all.
            let (results, _) = try await db.modifyRecords(saving: [record, share], deleting: [],
                                                          savePolicy: .allKeys, atomically: true)
            try Self.check(results)
        } catch {
            // Nothing was shared, so take the empty zone away too; the next try starts clean.
            _ = try? await db.modifyRecordZones(saving: [], deleting: [zoneID])
            throw error
        }
        return share
    }

    /// Writes a fresh card if a share is open. Called soon after every change.
    func pushSoon(_ data: AppData, today: String) {
        guard isAvailable, data.buddy.isSharing else { return }
        pushTask?.cancel()
        pushTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let container else { return }
            let card = Buddy.card(from: data, today: today)
            do {
                try await save(card, in: container.privateCloudDatabase)
            } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
                // The share was stopped on another device.
                AppModel.shared.setBuddySharing(false)
            } catch {
                // Offline or iCloud busy: the next change or launch tries again.
            }
        }
    }

    /// Stops sharing: deletes the zone, which removes the share and the card.
    func stopSharing() async {
        guard let container else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [zoneID])
            message = nil
        } catch let error as CKError where error.code == .zoneNotFound {
            message = nil
        } catch {
            message = "Couldn't reach iCloud to stop sharing. Try again when you're online."
            return
        }
        AppModel.shared.setBuddySharing(false)
    }

    private func makeRecord(_ card: BuddyCard) -> CKRecord {
        let record = CKRecord(recordType: Self.recordType, recordID: cardID)
        record["payload"] = (try? card.encoded()) as CKRecordValue?
        return record
    }

    private func save(_ card: BuddyCard, in db: CKDatabase) async throws {
        let (results, _) = try await db.modifyRecords(saving: [makeRecord(card)], deleting: [],
                                                      savePolicy: .allKeys, atomically: true)
        try Self.check(results)
    }

    /// Throws the error that says why a batch failed. In an atomic batch the other records
    /// only report "batch request failed", so that one is passed over when there's a real cause.
    private static func check(_ results: [CKRecord.ID: Result<CKRecord, Error>]) throws {
        let errors = results.values.compactMap { r -> Error? in
            if case .failure(let e) = r { return e } else { return nil }
        }
        if let real = errors.first(where: { ($0 as? CKError)?.code != .batchRequestFailed }) ?? errors.first {
            throw real
        }
    }

    // MARK: - Buddies' cards

    func refreshBuddies() async {
        guard let container else { return }
        let db = container.sharedCloudDatabase
        do {
            let zones = try await db.allRecordZones()
            var found: [Received] = []
            for zone in zones {
                let id = CKRecord.ID(recordName: "card", zoneID: zone.zoneID)
                guard let record = try? await db.record(for: id),
                      let text = record["payload"] as? String,
                      let card = BuddyCard.decode(text) else { continue }
                found.append(Received(zoneID: zone.zoneID, card: card))
            }
            buddies = found.sorted { $0.card.name.localizedCaseInsensitiveCompare($1.card.name) == .orderedAscending }
            message = nil
        } catch {
            // Keep what was shown; say it may be out of date.
            if !buddies.isEmpty { message = "Couldn't reach iCloud, so a buddy's ticks may be out of date." }
        }
    }

    /// Someone tapped an invitation link.
    func accept(_ metadata: CKShare.Metadata) async {
        guard let container, metadata.containerIdentifier == container.containerIdentifier else { return }
        do {
            _ = try await container.accept(metadata)
            await refreshBuddies()
        } catch {
            message = "Couldn't join that buddy's sharing. Ask them to send the invitation again."
        }
    }

    /// Stop seeing a buddy's card.
    func leave(_ buddy: Received) async {
        guard let container else { return }
        do {
            _ = try await container.sharedCloudDatabase.modifyRecordZones(saving: [], deleting: [buddy.zoneID])
            buddies.removeAll { $0.id == buddy.id }
        } catch {
            message = "Couldn't reach iCloud to remove this buddy. Try again when you're online."
        }
    }

    var cloudContainer: CKContainer? { container }
}

/// A plain message for a failed invitation, with Apple's own text kept apart for "Details".
struct BuddyProblem: Equatable {
    let message: String
    let details: String

    init(_ error: Error) {
        details = error.localizedDescription
        if error is BuddyError { message = details; return }
        message = Self.message(for: Self.codes(error), text: details.lowercased())
    }

    /// The error's code, and the codes inside it when it's a partial failure.
    static func codes(_ error: Error) -> [CKError.Code] {
        guard let ck = error as? CKError else { return [] }
        let inner = (ck.partialErrorsByItemID?.values.compactMap { ($0 as? CKError)?.code } ?? [])
            .filter { $0 != .batchRequestFailed }
        return inner + [ck.code]
    }

    static func message(for codes: [CKError.Code], text: String) -> String {
        func has(_ c: CKError.Code...) -> Bool { codes.contains { c.contains($0) } }
        if has(.quotaExceeded) {
            return "Your iCloud storage is full. Free some space in Settings > your name > iCloud, then try again."
        }
        if has(.notAuthenticated) {
            return "This iPhone isn't signed in to iCloud. Sign in in Settings, then try again."
        }
        if has(.networkUnavailable, .networkFailure) {
            return "Your iPhone isn't online right now. Connect to Wi-Fi or mobile data, then try again."
        }
        if has(.managedAccountRestricted, .permissionFailure) {
            return "iCloud is restricted on this iPhone, for example by Screen Time or a work profile, so a buddy can't be invited."
        }
        if has(.serviceUnavailable, .requestRateLimited, .zoneBusy) {
            return "iCloud is busy right now. Try again in a few minutes."
        }
        if text.contains("schema") || has(.serverRejectedRequest, .invalidArguments) {
            // iCloud answered, but Apple's side isn't set up for this yet.
            return "iCloud isn't ready for buddy invitations yet. Nothing is wrong with your phone or your data. Try again in a day."
        }
        return "The invitation couldn't be made. Try again in a little while."
    }
}

enum BuddyError: LocalizedError {
    case notInThisBuild
    var errorDescription: String? { "Buddy sharing needs iCloud, which this build doesn't have yet." }
}
