import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Locks medicines and Cycle on the phone before they're sent, so the server holds text nobody can
/// read without the code: not Supabase, and not whoever runs the app. The first phone makes the
/// code, the person types it on the second. A twin of SyncLock.kt; the shared test file
/// `sync-lock.json` keeps both the same.
public struct SyncLock: Hashable, Sendable {
    /// Easy to read out and type: no I, L, O or U. 20 of them is 100 random bits.
    static let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let length = 20
    static let mark = "locked1:"

    /// As stored: 20 letters and digits, no spaces.
    public let code: String
    private let key: SymmetricKey

    /// Nil when the text can't be a code. Small letters, spaces and dashes are fine.
    public init?(code text: String, user: String) {
        let code = String(text.uppercased().compactMap { c -> Character? in
            switch c {
            case "O": return "0"
            case "I", "L": return "1"
            default: return c == "-" || c.isWhitespace ? nil : c
            }
        })
        guard code.count == Self.length, code.allSatisfy(Self.letters.contains) else { return nil }
        self.code = code
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(code.utf8)), salt: Data("app.tinystride.sync".utf8),
                                     info: Data(user.utf8), outputByteCount: 32)
    }

    public static func newCode() -> String {
        var random = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in letters.randomElement(using: &random)! })
    }

    /// "7KQ2M 4XW9P …", for showing.
    public static func pretty(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 5).map { String(Array(code)[$0..<min($0 + 5, code.count)]) }.joined(separator: " ")
    }

    /// The file's name is sealed in too, so one file can't be passed off as another.
    func seal(_ data: Data, name: String) throws -> Data {
        Data((Self.mark + (try AES.GCM.seal(data, using: key, authenticating: Data(name.utf8))).combined!.base64EncodedString()).utf8)
    }

    func open(_ data: Data, name: String) throws -> Data {
        guard let text = String(data: data, encoding: .utf8), text.hasPrefix(Self.mark),
              let raw = Data(base64Encoded: String(text.dropFirst(Self.mark.count))),
              let box = try? AES.GCM.SealedBox(combined: raw), let clear = try? AES.GCM.open(box, using: key, authenticating: Data(name.utf8))
        else { throw SyncFailure.wrongCode }
        return clear
    }

    public static func == (a: SyncLock, b: SyncLock) -> Bool { a.code == b.code }
    public func hash(into h: inout Hasher) { h.combine(code) }
}

/// The server, with medicines and Cycle locked on the way out and opened on the way in.
public struct LockedDrive<Drive: SyncDrive>: SyncDrive {
    let drive: Drive
    let lock: SyncLock?

    public init(_ drive: Drive, lock: SyncLock?) {
        self.drive = drive
        self.lock = lock
    }

    public enum Copy { case none, opens, locked }

    /// Whether other phones already keep medicines and Cycle there, and if this code opens them.
    public func check(device: String?) async throws -> Copy {
        var found = Copy.none
        for f in try await drive.list() {
            guard Self.isLocked(f.name), SyncFile.parse(name: f.name)?.device != device else { continue }
            found = .locked
            guard lock != nil else { return found }
            do {
                _ = try await read(f.id)
                return .opens
            } catch SyncFailure.wrongCode { continue } catch SyncFailure.notFound { continue }
        }
        return found
    }

    private static func isLocked(_ name: String) -> Bool { SyncFile.parse(name: name).map { SyncFile.isPrivate(part: $0.part) } ?? false }

    public func list() async throws -> [SyncRemoteFile] { try await drive.list() }
    public func delete(_ id: String) async throws { try await drive.delete(id) }

    /// On the server a file's id is its name.
    public func read(_ id: String) async throws -> Data {
        let data = try await drive.read(id)
        guard Self.isLocked(id) else { return data }
        guard let lock else { throw SyncFailure.wrongCode }
        return try lock.open(data, name: id)
    }

    public func create(name: String, _ data: Data) async throws -> SyncRemoteFile { try await drive.create(name: name, try closed(name, data)) }
    public func replace(_ id: String, _ data: Data) async throws -> SyncRemoteFile { try await drive.replace(id, try closed(id, data)) }

    /// Never sends medicines or Cycle unlocked.
    private func closed(_ name: String, _ data: Data) throws -> Data {
        guard Self.isLocked(name) else { return data }
        guard let lock else { throw SyncFailure.wrongCode }
        return try lock.seal(data, name: name)
    }
}
