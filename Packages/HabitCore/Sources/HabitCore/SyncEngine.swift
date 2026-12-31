import Foundation

/// One of the files the phones keep on the sync server: a row of its own there.
public struct SyncRemoteFile: Hashable, Sendable {
    public var id: String
    public var name: String
    /// Fingerprint of the contents, which changes whenever the file does.
    public var md5: String
    /// The day it was last sent, by the server's clock.
    public var day: String?

    public init(id: String, name: String, md5: String, day: String? = nil) {
        self.id = id
        self.name = name
        self.md5 = md5
        self.day = day
    }
}

/// The few things sync needs from the server. `SyncClient` is the real one; tests also use a folder.
public protocol SyncDrive {
    func list() async throws -> [SyncRemoteFile]
    func read(_ id: String) async throws -> Data
    func create(name: String, _ data: Data) async throws -> SyncRemoteFile
    func replace(_ id: String, _ data: Data) async throws -> SyncRemoteFile
    func delete(_ id: String) async throws
}

public enum SyncFailure: Error, Equatable {
    /// The synced copy was deleted on another phone.
    case copyDeleted
    /// Only medicines and Cycle were, by turning their switch off on another phone.
    case privateCopyDeleted
    /// Another phone runs a newer version of the app that this one can't read.
    case newerVersion
    /// The file isn't there (any more).
    case notFound
    /// No internet, or the server is down or paused. Nothing is lost; the next sync carries on.
    case unreachable
    /// The sign-in ran out or the account was deleted: the person has to sign in again.
    case signedOut
    /// The sign-in didn't go through.
    case notSignedIn
    /// The account has no room left on the server.
    case full
    /// Medicines and Cycle there were locked with another code.
    case wrongCode
}

/// What this phone remembers about syncing, in a file of its own next to the saved data.
/// It never goes into a backup and never leaves the phone as such.
public struct SyncState: Codable, Sendable {
    public struct Sent: Codable, Hashable, Sendable {
        public var id: String
        /// Fingerprint of what was sent, so an unchanged file isn't sent again.
        public var hash: String
        public var md5: String
    }

    /// The account's id at the server, and the name to show.
    public var account: String
    public var accountName: String
    /// This phone's name in file names and stamps. Random; says nothing about the phone.
    public var device: String
    /// The same text as in `AppData.syncLink` once the saved data and the record belong together.
    public var link: String?
    /// The "medicines and Cycle" switch, and whether those have been joined yet.
    public var includePrivate = false
    public var privateLinked = false
    public var clock = SyncClock()
    public var record = SyncRecord()
    /// Files already joined, by id, with their fingerprint.
    public var seen: [String: String] = [:]
    /// This phone's own files, by part.
    public var sent: [String: Sent] = [:]
    public var lastSync: Date?

    public init(account: String, accountName: String, device: String = SyncState.newDevice()) {
        self.account = account
        self.accountName = accountName
        self.device = device
    }

    /// Medicines and Cycle stop syncing. What's on the phone stays; the record forgets them, so
    /// turning the switch on again joins both phones afresh.
    public mutating func forgetPrivate() {
        includePrivate = false
        privateLinked = false
        record.items = record.items.filter { !$0.key.hasPrefix("p/") }
        record.fields = record.fields.filter { !$0.key.hasPrefix("p/") }
        sent = sent.filter { !SyncFile.isPrivate(part: $0.key) }
    }

    public func encoded() throws -> Data { try HabitFileStore.makeEncoder().encode(self) }
    public static func decode(_ raw: Data) throws -> SyncState { try HabitFileStore.makeDecoder().decode(SyncState.self, from: raw) }

    public static func newDevice() -> String {
        String(UUID().uuidString.lowercased().filter { $0 != "-" }.prefix(12))
    }
}

/// One sync is: `fetch` what's new, `join` it with the saved data in one go, `send` what changed.
/// Nothing is lost if it stops half way: the next sync carries on.
public enum SyncEngine {
    public struct Incoming: Sendable {
        var files: [(remote: SyncRemoteFile, file: SyncFile)] = []
        var listed: [SyncRemoteFile] = []
        /// Ids of files that can't be read. They're left alone and tried again when they change.
        public var damaged: [String] = []
        public var isEmpty: Bool { files.isEmpty }
    }

    public struct Outcome: Sendable {
        /// The saved data has to be written.
        public var dataChanged = false
        /// Cycle days whose flow changed, for a phone that keeps Apple Health in step.
        public var flowDays: [String] = []
    }

    public static func fetch(_ state: SyncState, _ drive: some SyncDrive) async throws -> Incoming {
        var incoming = Incoming()
        let all = try await drive.list()
        incoming.listed = all.filter { SyncFile.parse(name: $0.name) != nil }

        // This phone's files are gone: someone chose to delete the synced copy. Putting it back would undo that.
        for isPrivate in [false, true] {
            let mine = state.sent.filter { SyncFile.isPrivate(part: $0.key) == isPrivate }.map(\.value.id).sorted()
            guard let first = mine.first, !(isPrivate && !state.includePrivate),
                  !incoming.listed.contains(where: { mine.contains($0.id) }) else { continue }
            do {
                _ = try await drive.read(first)   // it's there after all; the list was behind
            } catch SyncFailure.notFound {
                for f in incoming.listed {
                    guard let name = SyncFile.parse(name: f.name), name.device == state.device,
                          !isPrivate || SyncFile.isPrivate(part: name.part) else { continue }
                    try? await drive.delete(f.id)
                }
                throw isPrivate ? SyncFailure.privateCopyDeleted : SyncFailure.copyDeleted
            }
        }

        // Medicines and Cycle this phone's code doesn't open.
        var locked: [String] = []
        for f in incoming.listed.sorted(by: { ($0.name, $0.id) < ($1.name, $1.id) }) {
            guard let name = SyncFile.parse(name: f.name), state.includePrivate || !SyncFile.isPrivate(part: name.part) else { continue }
            if state.seen[f.id] == f.md5 || state.sent[name.part].map({ $0.id == f.id && $0.md5 == f.md5 }) ?? false { continue }
            do {
                incoming.files.append((f, try SyncFile.read(try await drive.read(f.id))))
            } catch SyncFile.Problem.newerVersion {
                throw SyncFailure.newerVersion
            } catch SyncFile.Problem.notASyncFile {
                incoming.damaged.append(f.id)
            } catch SyncFailure.wrongCode {
                if name.device != state.device { locked.append(f.id) }   // its own old ones are about to be sent again
            } catch SyncFailure.notFound {
                continue   // replaced or deleted a moment ago
            }
        }
        // Another phone's opens, so the code is right and these are some old phone's.
        let opens = incoming.listed.contains { f in
            guard let name = SyncFile.parse(name: f.name), SyncFile.isPrivate(part: name.part), name.device != state.device else { return false }
            return state.seen[f.id] != nil || incoming.files.contains { $0.remote.id == f.id }
        }
        if !locked.isEmpty && !opens { throw SyncFailure.wrongCode }
        incoming.damaged += locked
        return incoming
    }

    /// Joins what came in with the newest saved data. Quick, and touches no network, so the app
    /// can do it in one step and nothing tapped meanwhile is missed.
    /// Write `data` first and `state` after it, never the other way round.
    public static func join(_ incoming: Incoming, state: inout SyncState, data: inout AppData, now: Date = Date()) -> Outcome {
        var out = Outcome()
        let linked = state.link != nil && data.syncLink == state.link
        let wasPrivate = linked && state.privateLinked

        if linked {
            SyncJoin.take(&data, into: &state.record, mode: .following, includePrivate: state.includePrivate && wasPrivate,
                          clock: &state.clock, device: state.device, now: now)
        }

        var news = false
        for (remote, file) in incoming.files {
            let name = SyncFile.parse(name: remote.name)
            for f in file.record.fields.values { state.clock.see(f.t) }
            let changed = state.record.join(file.record)
            news = news || changed
            state.seen[remote.id] = remote.md5
            guard let name, name.device == state.device else { continue }
            if changed {
                // Another phone is using this phone's name, which happens when one was copied
                // from the other's backup. From now on this one has its own.
                state.device = SyncState.newDevice()
                state.sent = [:]
            } else {
                state.sent[name.part] = SyncState.Sent(id: remote.id, hash: "", md5: remote.md5)
            }
        }
        let ids = Set(incoming.listed.map(\.id))
        state.seen = state.seen.filter { ids.contains($0.key) }

        if !linked {
            let mode: SyncJoin.Mode = data.syncLink == SyncView.restored ? .restored : .first
            SyncJoin.take(&data, into: &state.record, mode: mode, includePrivate: state.includePrivate, isNew: state.link == nil,
                          clock: &state.clock, device: state.device, now: now)
            state.link = UUID().uuidString
            data.syncLink = state.link
        } else if state.includePrivate && !wasPrivate {
            SyncJoin.take(&data, into: &state.record, mode: .first, includePrivate: true, onlyPrivate: true,
                          clock: &state.clock, device: state.device, now: now)
        }
        let firstPrivate = state.includePrivate && !wasPrivate
        state.privateLinked = state.includePrivate

        if news || !linked || firstPrivate {
            out.flowDays = SyncJoin.bring(state.record, into: &data, includePrivate: state.includePrivate)
            out.dataChanged = true
        }
        state.lastSync = now
        return out
    }

    /// Sends this phone's files that changed. `saved` is called after each, so a sync that stops
    /// half way doesn't send the same file twice.
    public static func send(_ state: inout SyncState, _ drive: some SyncDrive, saved: (SyncState) -> Void = { _ in }) async throws {
        for (part, record) in SyncFile.split(state.record, includePrivate: state.includePrivate).sorted(by: { $0.key < $1.key }) {
            let bytes = try SyncFile(device: state.device, part: part, record: record).encoded()
            let hash = syncHash(bytes)
            let old = state.sent[part]
            if old?.hash == hash { continue }
            let remote: SyncRemoteFile
            if let old {
                do {
                    remote = try await drive.replace(old.id, bytes)
                } catch SyncFailure.notFound {
                    // Deleted since the list was read.
                    throw SyncFile.isPrivate(part: part) ? SyncFailure.privateCopyDeleted : SyncFailure.copyDeleted
                }
            } else {
                remote = try await drive.create(name: SyncFile.name(part: part, device: state.device), bytes)
            }
            state.sent[part] = SyncState.Sent(id: remote.id, hash: hash, md5: remote.md5)
            saved(state)
        }
    }

    /// Removes files of phones that haven't sent anything for half a year, such as one that was sold
    /// or had the app deleted. This phone has joined them, so its own files hold all they held.
    /// Only after `send`, so that's true on the server too.
    public static func tidy(_ state: SyncState, _ incoming: Incoming, _ drive: some SyncDrive, now: Date = Date()) async throws {
        let limit = DayKey.adding(-180, to: DayKey.key(for: now))
        var last: [String: String] = [:]
        for f in incoming.listed {
            guard let device = SyncFile.parse(name: f.name)?.device else { continue }
            last[device] = max(last[device] ?? "", f.day ?? "9999")
        }
        for f in incoming.listed {
            guard let name = SyncFile.parse(name: f.name), name.device != state.device, last[name.device]! < limit,
                  state.seen[f.id] == f.md5, state.includePrivate || !SyncFile.isPrivate(part: name.part) else { continue }
            do { try await drive.delete(f.id) } catch SyncFailure.notFound { continue }
        }
    }

    /// Removes the synced copy: every phone's files, or only the medicines and Cycle ones.
    /// What's on the phones stays.
    public static func deleteCopy(_ drive: some SyncDrive, onlyPrivate: Bool = false) async throws {
        for f in try await drive.list() {
            guard let name = SyncFile.parse(name: f.name), !onlyPrivate || SyncFile.isPrivate(part: name.part) else { continue }
            do { try await drive.delete(f.id) } catch SyncFailure.notFound { continue }
        }
    }
}
