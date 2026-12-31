import Foundation

/// Where a phone keeps its sign-in, its code and what it remembers of the last sync. Never part of a backup.
public protocol SyncShelf: Sendable {
    func read(_ name: String) -> Data?
    /// Nil removes it.
    func write(_ name: String, _ data: Data?)
}

/// The app's saved data, as sync needs it.
@MainActor
public protocol SyncHost: AnyObject {
    /// Runs `work` on the newest data in one go and saves it when that changed something.
    /// False when it couldn't be saved.
    func edit(_ work: (inout AppData) -> SyncEngine.Outcome) -> Bool
}

/// Everything the Sync page and the app do with syncing. Each call waits for the one before it, so a
/// tap never gets in the way of a sync that's under way. A twin of SyncKeeper.kt.
@MainActor
public final class SyncKeeper {
    /// What the Sync page shows.
    public struct Status: Equatable, Sendable {
        /// Nil when nobody is signed in.
        public var name: String?
        public var includePrivate = false
        public var code: String?
        public var lastSync: Date?
        public var note: String?
        /// The note says why something stopped. It stays, also after a restart, until the person has dealt with it.
        public var stopped = false

        public init(name: String? = nil, includePrivate: Bool = false, code: String? = nil, lastSync: Date? = nil,
                    note: String? = nil, stopped: Bool = false) {
            self.name = name
            self.includePrivate = includePrivate
            self.code = code
            self.lastSync = lastSync
            self.note = note
            self.stopped = stopped
        }
    }

    public enum Private: Sendable { case on, needsCode, wrongCode, failed }

    public static let offline = "Couldn't reach the sync server. Everything is safe on this iPhone, and it will try again by itself."

    private let shelf: any SyncShelf
    private weak var host: (any SyncHost)?
    private let client: SyncClient
    private let now: () -> Date
    private let changed: (Status) -> Void
    /// Reads and writes the phone's memory of the last sync, which grows to a few megabytes, away from the screen.
    private let desk = DispatchQueue(label: "app.tinystride.sync")
    private var state: SyncState?
    private var stateIsRead = false
    private var session: SyncSession?
    private var last: Task<Void, Never>?
    public private(set) var status = Status()

    public init(server: SyncServer, shelf: any SyncShelf, host: any SyncHost, http: any SyncHTTP = SyncWeb(),
                now: @escaping () -> Date = Date.init, changed: @escaping (Status) -> Void = { _ in }) {
        self.shelf = shelf
        self.host = host
        self.now = now
        self.changed = changed
        session = shelf.read("session").flatMap { try? JSONDecoder().decode(SyncSession.self, from: $0) }
        client = SyncClient(server, session: session, http: http) { new in
            shelf.write("session", new.flatMap { try? JSONEncoder().encode($0) })
        }
        show(nil)
        if session != nil {
            inLine { await self.readState(); self.show(self.status.stopped ? nil : self.status.note) }
        }
    }

    /// Runs `work` after everything asked for before it.
    @discardableResult
    private func inLine<T: Sendable>(_ work: @escaping @MainActor () async -> T) -> Task<T, Never> {
        let before = last
        let task = Task { @MainActor in
            await before?.value
            let answer = await work()
            self.session = await self.client.session
            return answer
        }
        last = Task { _ = await task.value }
        return task
    }

    private var code: String? {
        get { shelf.read("code").map { String(decoding: $0, as: UTF8.self) } }
        set { shelf.write("code", newValue.map { Data($0.utf8) }) }
    }

    private func readState() async {
        guard !stateIsRead else { return }
        let shelf = shelf
        let read: SyncState? = await withCheckedContinuation { done in
            desk.async { done.resume(returning: shelf.read("state").flatMap { try? SyncState.decode($0) }) }
        }
        if !stateIsRead { state = read; stateIsRead = true }
    }

    /// Only ever after the data itself is saved: a record that knows of a tap the file doesn't have would read as an undo.
    private func saveState() {
        let state = state, shelf = shelf
        desk.async { shelf.write("state", state.flatMap { try? $0.encoded() }) }
    }

    private func show(_ passing: String?) {
        let why = shelf.read("stopped").map { String(decoding: $0, as: UTF8.self) }
        status = Status(note: why ?? passing, stopped: why != nil)
        if let session {
            status.name = session.name
            status.includePrivate = state?.includePrivate ?? false
            status.code = code
            status.lastSync = state?.lastSync
        }
        changed(status)
    }

    /// Remembers why something stopped, or forgets it.
    private func why(_ text: String?) async {
        shelf.write("stopped", text.map { Data($0.utf8) })
        session = await client.session
        show(nil)
    }

    /// The person has read why something stopped.
    public func dismiss() async { await inLine { await self.why(nil) }.value }

    // MARK: - Signing in and out

    /// The page for the system's sign-in window, and the secret `finishSignIn` needs afterwards.
    public func signInPage(provider: String = "google") -> (page: URL, secret: String) {
        let secret = SyncClient.newVerifier()
        return (client.signInPage(provider: provider, verifier: secret), secret)
    }

    /// Takes the address the page came back to, then syncs.
    public func finishSignIn(_ answer: URL, secret: String) async {
        await start { try await self.client.finishSignIn(answer, verifier: secret) }
    }

    public func signInWithApple(token: String, nonce: String) async {
        await start { try await self.client.signInWithApple(token: token, nonce: nonce) }
    }

    private func start(_ signIn: @escaping @MainActor () async throws -> SyncSession) async {
        await inLine {
            await self.readState()
            do {
                let user = try await signIn()
                self.session = user
                // The same account as last time carries on where it was. Another one starts afresh.
                if self.state?.account != user.user {
                    self.state = SyncState(account: user.user, accountName: user.name)
                    self.code = nil
                    self.saveState()
                }
                await self.why(nil)
                await self.run()
            } catch {
                self.show(error as? SyncFailure == .unreachable ? Self.offline : "You're not signed in. Nothing has changed on this iPhone.")
            }
        }.value
    }

    /// This phone only. What's on it stays, and so does the synced copy.
    public func signOut() async {
        await inLine {
            await self.client.signOut()
            await self.why(nil)
        }.value
    }

    /// Removes the account and the synced copy for good. What's on the phones stays. True when it's done.
    @discardableResult
    public func deleteAccount() async -> Bool {
        await inLine {
            do {
                try await self.client.deleteAccount()
            } catch SyncFailure.signedOut {
                await self.why("You've been signed out, so the account isn't deleted yet. Sign in once more to delete it.")
                return false
            } catch {
                self.show("The account isn't deleted yet. \(Self.offline)")
                return false
            }
            self.forgetAll()
            self.session = nil
            self.show("The account and its synced copy are deleted. Everything is still on this iPhone.")
            return true
        }.value
    }

    private func forgetAll() {
        state = nil
        stateIsRead = true
        saveState()
        code = nil
    }

    // MARK: - Syncing

    /// Brings in what's new and sends what changed here. Does nothing when nobody is signed in.
    public func sync() async {
        guard session != nil else { return }
        await inLine { await self.run() }.value
    }

    private func run() async {
        guard let user = await client.session, let host else { return }
        await readState()
        if state == nil { state = SyncState(account: user.user, accountName: user.name) }
        do {
            let drive = LockedDrive(client, lock: code.flatMap { SyncLock(code: $0, user: user.user) })
            let first = state!.link == nil
            let incoming = try await SyncEngine.fetch(state!, drive)
            guard host.edit({ SyncEngine.join(incoming, state: &self.state!, data: &$0, now: self.now()) }) else {
                // The phone is full. What it remembers must not run ahead of its data.
                stateIsRead = false
                await readState()
                return show("Couldn't save on this iPhone. It may be out of space.")
            }
            var sending = state!, sent = false
            defer { if sent || first || !incoming.isEmpty { saveState() } }
            try await SyncEngine.send(&sending, drive) { sent = true; self.state?.sent = $0.sent }
            try await SyncEngine.tidy(sending, incoming, drive, now: now())
            show(nil)
        } catch {
            await stopped(error)
        }
    }

    private func stopped(_ error: Error) async {
        switch error as? SyncFailure {
        case .copyDeleted:
            await client.signOut()
            forgetAll()
            await why("Syncing stopped because the synced copy was deleted. Everything is still on this iPhone. Sign in to start again.")
        case .privateCopyDeleted:
            stopPrivate()
            await why("Medicines and Cycle stopped syncing because that was turned off on another phone. They're still on this iPhone.")
        case .wrongCode:
            stopPrivate()
            await why("Medicines and Cycle stopped syncing because another phone locked them with a new code. Turn the switch on again and type that code.")
        case .signedOut, .notSignedIn:
            await why("Sign in again to keep syncing. Everything is still on this iPhone.")
        case .newerVersion:
            show("Your other phone has a newer Tinystride. Update it here to keep syncing.")
        case .full:
            show("There's no room left for the synced copy. Everything is still on this iPhone.")
        case .unreachable, .notFound, nil:
            show(Self.offline)
        }
    }

    private func stopPrivate() {
        state?.forgetPrivate()
        code = nil
        saveState()
    }

    /// A backup is about to replace `data`. What was logged since the last sync goes into the record
    /// first, so the restore can't make it look as if it never happened.
    public func beforeRestore(_ data: inout AppData) {
        if !stateIsRead {   // the app was opened a moment ago
            state = shelf.read("state").flatMap { try? SyncState.decode($0) }
            stateIsRead = true
        }
        guard state?.link != nil else { return }
        _ = SyncEngine.join(SyncEngine.Incoming(), state: &state!, data: &data, now: now())
    }

    // MARK: - Medicines and Cycle

    /// Turns them on. The first phone gets a new code to show; on the next one the person types it,
    /// so without `typed` this may answer that it's needed.
    public func turnOnPrivate(typed: String? = nil) async -> Private {
        await inLine { await self.startPrivate(typed) }.value
    }

    private func startPrivate(_ typed: String?) async -> Private {
        guard let user = await client.session?.user else { return .failed }
        await readState()
        let lock = (typed ?? code).flatMap { SyncLock(code: $0, user: user) }
        if typed != nil && lock == nil { return .wrongCode }
        do {
            if try await LockedDrive(client, lock: lock).check(device: state?.device) == .locked { return typed == nil ? .needsCode : .wrongCode }
        } catch {
            await stopped(error)
            return .failed
        }
        code = lock?.code ?? SyncLock.newCode()
        state?.includePrivate = true
        await why(nil)
        await run()
        return .on
    }

    /// For someone who no longer has the code: the locked copy goes, and this phone starts one with a new code.
    public func startPrivateOver() async {
        await inLine { if await self.deletePrivate() { _ = await self.startPrivate(nil) } }.value
    }

    /// Stops syncing them on every phone and removes the locked copy. Each phone keeps what it has.
    public func turnOffPrivate() async {
        await inLine { if await self.deletePrivate() { await self.run() } }.value
    }

    private func deletePrivate() async -> Bool {
        do {
            try await SyncEngine.deleteCopy(client, onlyPrivate: true)
        } catch {
            await stopped(error)
            return false
        }
        stopPrivate()
        return true
    }
}
