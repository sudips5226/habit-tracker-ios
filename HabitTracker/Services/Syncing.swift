import Foundation
import Observation
import Security
import UIKit
import HabitCore

/// Keeps this iPhone in step with the person's other phone, if they signed in on the Sync page.
/// Nothing here runs, and nothing uses the internet, until then.
@MainActor
@Observable
final class Syncing {
    static let shared = Syncing()

    private(set) var status = SyncKeeper.Status()
    /// While something the person asked for is on its way.
    private(set) var busy = false
    @ObservationIgnored private var keeper: SyncKeeper?
    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// Sign in with Apple needs a paid signing account, so builds installed by hand don't show it.
    #if SIDELOAD
    static let hasApple = false
    #else
    static let hasApple = true
    #endif

    var isOn: Bool { status.name != nil }

    private init() {
        guard !AppModel.isScreenshotMode else {
            if AppModel.screenshotScreen != "syncoff" {
                status = .init(name: "asha@example.com", includePrivate: true, code: "7KQ2M4XW9PC0DE5TART1", lastSync: Date())
            }
            return
        }
        open()
    }

    private func open() {
        keeper = SyncKeeper(server: .main, shelf: SyncFiles(), host: AppModel.shared) { [weak self] in self?.status = $0 }
        status = keeper!.status
    }

    /// The app came to the front.
    func becameActive() async {
        // iOS can start the app before the phone's first unlock, when the sign-in can't be read yet.
        if !isOn, !busy, keeper != nil { open() }
        await keeper?.sync()
    }

    /// A moment after the last of several quick changes.
    func soon() {
        guard isOn, let keeper else { return }
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { await keeper.sync() }
        }
    }

    /// Once a minute while the app is open, for what the other phone does meanwhile.
    func watch() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            if !Task.isCancelled { await keeper?.sync() }
        }
    }

    /// Sends the last taps while the app goes to the background.
    func leaving() {
        guard isOn, let keeper else { return }
        waiting?.cancel()
        var task = UIBackgroundTaskIdentifier.invalid
        func end() {
            if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        }
        task = UIApplication.shared.beginBackgroundTask { end() }
        Task { await keeper.sync(); end() }
    }

    func beforeRestore(_ data: inout AppData) { keeper?.beforeRestore(&data) }

    // MARK: What the Sync page's buttons do

    private func ask<T>(_ work: (SyncKeeper) async -> T) async -> T? {
        guard let keeper, !busy else { return nil }
        busy = true
        defer { busy = false }
        return await work(keeper)
    }

    func syncNow() async { _ = await ask { await $0.sync() } }
    func signOut() async { _ = await ask { await $0.signOut() } }
    func deleteAccount() async { _ = await ask { await $0.deleteAccount() } }
    func dismiss() async { _ = await ask { await $0.dismiss() } }
    func turnOnPrivate(_ typed: String? = nil) async -> SyncKeeper.Private { await ask { await $0.turnOnPrivate(typed: typed) } ?? .failed }
    func startPrivateOver() async { _ = await ask { await $0.startPrivateOver() } }
    func turnOffPrivate() async { _ = await ask { await $0.turnOffPrivate() } }

    /// `open` shows a page in the system's sign-in window and gives back the address it ended at.
    func signInWithGoogle(_ open: (URL) async throws -> URL) async {
        _ = await ask { keeper in
            let (page, secret) = keeper.signInPage()
            guard let answer = try? await open(page) else { return }   // closed by the person
            await keeper.finishSignIn(answer, secret: secret)
        }
    }

    func signInWithApple(token: String, nonce: String) async {
        _ = await ask { await $0.signInWithApple(token: token, nonce: nonce) }
    }
}

/// The sign-in and the code are in the keychain and never leave this iPhone. The memory of the last
/// sync is a file that isn't part of any backup.
private struct SyncFiles: SyncShelf {
    private static let secrets: Set<String> = ["session", "code"]
    private let folder: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = support.appendingPathComponent("Sync", isDirectory: true)
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        // The keychain outlives a deleted app. A fresh install starts signed out, like everything else in it.
        for name in Self.secrets { SecItemDelete(query(name) as CFDictionary) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var f = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? f.setResourceValues(values)
    }

    private func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.tinystride.sync", kSecAttrAccount: name]
    }

    func read(_ name: String) -> Data? {
        guard Self.secrets.contains(name) else { return try? Data(contentsOf: folder.appendingPathComponent(name)) }
        var found: CFTypeRef?
        let q = query(name).merging([kSecReturnData: true]) { $1 }
        return SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
    }

    func write(_ name: String, _ data: Data?) {
        if Self.secrets.contains(name) {
            guard let data else { SecItemDelete(query(name) as CFDictionary); return }
            let new: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
            if SecItemUpdate(query(name) as CFDictionary, new as CFDictionary) == errSecItemNotFound {
                SecItemAdd(query(name).merging(new) { $1 } as CFDictionary, nil)
            }
        } else {
            let file = folder.appendingPathComponent(name)
            guard let data else { try? FileManager.default.removeItem(at: file); return }
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
