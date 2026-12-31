import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto   // Apple's own copy of CryptoKit for Linux, where the tests run
#endif

/// The app's Supabase project. The key is the publishable one, made to be seen by anyone: what a
/// person can reach is decided by the database (supabase/setup.sql), not by this key. A secret or
/// service key must never be put here.
public struct SyncServer: Hashable, Sendable {
    public var url: URL
    public var key: String

    public init(url: URL, key: String) {
        self.url = url
        self.key = key
    }

    public static let main = SyncServer(url: URL(string: "https://pkysvchjkppluyhifpyv.supabase.co")!,
                                        key: "sb_publishable_dYFVguGMcG71pvUTDug8qQ_frXJxgpj")
    /// Where the sign-in page comes back to.
    public static let scheme = "app.tinystride"
    public static let comeBack = "app.tinystride://signed-in"
}

/// A signed-in account. Kept in the phone's keychain, never in the saved data or a backup.
public struct SyncSession: Codable, Hashable, Sendable {
    /// The account's id at the server. The same on every phone.
    public var user: String
    /// What to show: the address, or "Apple account" when the person chose to hide theirs.
    public var name: String
    var access: String
    var refresh: String
    var expires: Date
}

/// Sends one request. The app and the tests use the real one.
public protocol SyncHTTP: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

public struct SyncWeb: SyncHTTP {
    private let session: URLSession
    public init() {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.httpCookieStorage = nil
        c.urlCache = nil
        session = URLSession(configuration: c)
    }

    public func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// Signs in and out, and keeps this phone's rows on the server. No account code runs unless the
/// person signs in, and the app never waits for it.
public actor SyncClient: SyncDrive {
    public let server: SyncServer
    public private(set) var session: SyncSession?
    private let http: any SyncHTTP
    /// Called with every new session, and nil when the account is gone, before anything else is done with it.
    private let keep: @Sendable (SyncSession?) -> Void
    private var renewing: Task<SyncSession, Error>?

    public init(_ server: SyncServer, session: SyncSession? = nil, http: any SyncHTTP = SyncWeb(),
                keep: @escaping @Sendable (SyncSession?) -> Void = { _ in }) {
        self.server = server
        self.session = session
        self.http = http
        self.keep = keep
    }

    // MARK: - Signing in

    /// A secret made for one sign-in, so a page or app that catches the answer can't use it.
    public static func newVerifier() -> String {
        var random = SystemRandomNumberGenerator()
        return base64URL(Data((0..<32).map { _ in UInt8.random(in: 0...255, using: &random) }))
    }

    /// The page to open in the system's own sign-in window.
    public nonisolated func signInPage(provider: String = "google", verifier: String) -> URL {
        var c = URLComponents(url: server.url.appendingPathComponent("auth/v1/authorize"), resolvingAgainstBaseURL: false)!
        c.queryItems = [
            URLQueryItem(name: "provider", value: provider),
            URLQueryItem(name: "redirect_to", value: SyncServer.comeBack),
            URLQueryItem(name: "code_challenge", value: Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))),
            URLQueryItem(name: "code_challenge_method", value: "s256"),
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        return c.url!
    }

    /// Finishes with the address the page came back to.
    @discardableResult
    public func finishSignIn(_ answer: URL, verifier: String) async throws -> SyncSession {
        let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw SyncFailure.notSignedIn }
        return try await signIn("pkce", ["auth_code": code, "code_verifier": verifier])
    }

    /// Finishes Sign in with Apple. `nonce` is the text whose SHA-256 went to Apple.
    @discardableResult
    public func signInWithApple(token: String, nonce: String) async throws -> SyncSession {
        try await signIn("id_token", ["provider": "apple", "id_token": token, "nonce": nonce])
    }

    public static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func signIn(_ grant: String, _ body: [String: String]) async throws -> SyncSession {
        let (data, status) = try await ask("POST", "auth/v1/token?grant_type=\(grant)", body: try JSONEncoder().encode(body), token: nil)
        guard status == 200, let new = Self.readSession(data) else {
            throw status >= 500 || status == 429 ? SyncFailure.unreachable : SyncFailure.notSignedIn
        }
        set(new)
        return new
    }

    /// Only this phone is signed out. The server is told if it can be reached; the phone forgets either way.
    public func signOut() async {
        if let session { _ = try? await ask("POST", "auth/v1/logout?scope=local", token: session.access) }
        set(nil)
    }

    /// Removes the account and everything it kept on the server, for good.
    public func deleteAccount() async throws {
        _ = try await rest("POST", "rpc/delete_my_account", body: Data("{}".utf8))
        set(nil)
    }

    private func set(_ new: SyncSession?) {
        session = new
        keep(new)
    }

    private struct Answer: Decodable {
        struct User: Decodable {
            var id: String
            var email: String?
        }
        var access_token: String
        var refresh_token: String
        var expires_in: Double
        var user: User
    }

    private static func readSession(_ data: Data) -> SyncSession? {
        guard let a = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        let email = a.user.email ?? ""
        return SyncSession(user: a.user.id, name: email.isEmpty || email.hasSuffix("@privaterelay.appleid.com") ? "Apple account" : email,
                           access: a.access_token, refresh: a.refresh_token, expires: Date().addingTimeInterval(a.expires_in))
    }

    /// The pass for the next request, renewed when it's about to run out or was turned down.
    private func pass(not refused: String? = nil) async throws -> String {
        guard let session else { throw SyncFailure.signedOut }
        if session.access != refused, session.expires > Date().addingTimeInterval(60) { return session.access }
        if let renewing { return try await renewing.value.access }
        let task = Task { try await self.renew(session) }
        renewing = task
        defer { renewing = nil }
        return try await task.value.access
    }

    private func renew(_ old: SyncSession) async throws -> SyncSession {
        let (data, status) = try await ask("POST", "auth/v1/token?grant_type=refresh_token",
                                           body: try JSONEncoder().encode(["refresh_token": old.refresh]), token: nil)
        if status == 200, var new = Self.readSession(data) {
            new.name = old.name
            // Signed out while this was on its way: stay signed out.
            guard session?.user == old.user else { throw SyncFailure.signedOut }
            set(new)
            return new
        }
        // Only the sign-in service's own "no" ends the sign-in. A paused or broken server never does.
        if (400..<500).contains(status), status != 429, let code = Problem.read(data)?.error_code, code != "over_request_rate_limit" {
            set(nil)
            throw SyncFailure.signedOut
        }
        throw SyncFailure.unreachable
    }

    // MARK: - The rows

    private struct Row: Codable {
        var device: String
        var part: String
        var hash: String?
        var body: String?
        var updated_at: String?

        var file: SyncRemoteFile {
            // Only the day matters, and the server's clock writes it first.
            SyncRemoteFile(id: SyncFile.name(part: part, device: device), name: SyncFile.name(part: part, device: device),
                           md5: hash ?? "", day: updated_at.map { String($0.prefix(10)) })
        }
    }

    public func list() async throws -> [SyncRemoteFile] {
        var all: [SyncRemoteFile] = []
        while true {   // the server answers with at most 1000 rows at a time
            let page = try await rows("GET", "sync_files?select=device,part,hash,updated_at&order=device,part&limit=500&offset=\(all.count)")
            all += page.map(\.file)
            if page.count < 500 { return all }
        }
    }

    public func read(_ id: String) async throws -> Data {
        guard let body = try await rows("GET", "sync_files?select=device,part,body&\(try Self.at(id))").first?.body else { throw SyncFailure.notFound }
        return Data(body.utf8)
    }

    public func create(name: String, _ data: Data) async throws -> SyncRemoteFile {
        guard let n = SyncFile.parse(name: name) else { throw SyncFailure.notFound }
        let row = Row(device: n.device, part: n.part, hash: syncHash(data), body: String(decoding: data, as: UTF8.self))
        guard let new = try await rows("POST", "sync_files?select=device,part,hash", [row], prefer: "resolution=merge-duplicates,return=representation").first
        else { throw SyncFailure.unreachable }
        return new.file
    }

    public func replace(_ id: String, _ data: Data) async throws -> SyncRemoteFile {
        let body = try JSONEncoder().encode(["hash": syncHash(data), "body": String(decoding: data, as: UTF8.self)])
        guard let new = try await rows("PATCH", "sync_files?select=device,part,hash&\(try Self.at(id))", body: body, prefer: "return=representation").first
        else { throw SyncFailure.notFound }
        return new.file
    }

    public func delete(_ id: String) async throws {
        if try await rows("DELETE", "sync_files?select=device,part&\(try Self.at(id))", prefer: "return=representation").isEmpty { throw SyncFailure.notFound }
    }

    private static func at(_ id: String) throws -> String {
        guard let n = SyncFile.parse(name: id) else { throw SyncFailure.notFound }
        return "device=eq.\(n.device)&part=eq.\(n.part)"
    }

    private func rows(_ method: String, _ path: String, _ send: [Row], prefer: String) async throws -> [Row] {
        try await rows(method, path, body: try JSONEncoder().encode(send), prefer: prefer)
    }

    private func rows(_ method: String, _ path: String, body: Data? = nil, prefer: String? = nil) async throws -> [Row] {
        let answer = try await rest(method, path, body: body, prefer: prefer)
        guard let rows = try? JSONDecoder().decode([Row].self, from: answer) else { throw SyncFailure.unreachable }
        return rows
    }

    private struct Problem: Decodable {
        /// The database's code, and the sign-in service's.
        var code: String?
        var error_code: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            code = try? c.decode(String.self, forKey: .code)   // a number from the sign-in service
            error_code = try? c.decode(String.self, forKey: .error_code)
        }
        enum Keys: String, CodingKey { case code, error_code }
        static func read(_ data: Data) -> Problem? { try? JSONDecoder().decode(Problem.self, from: data) }
    }

    /// Signed in, and with one more try when the pass was turned down.
    private func rest(_ method: String, _ path: String, body: Data? = nil, prefer: String? = nil) async throws -> Data {
        var pass = try await pass()
        var (data, status) = try await ask(method, "rest/v1/\(path)", body: body, token: pass, prefer: prefer)
        if status == 401 {
            pass = try await self.pass(not: pass)
            (data, status) = try await ask(method, "rest/v1/\(path)", body: body, token: pass, prefer: prefer)
        }
        if (200..<300).contains(status) { return data }
        switch Problem.read(data)?.code {
        case "53100": throw SyncFailure.full
        case "23503":   // the account was deleted from another phone
            set(nil)
            throw SyncFailure.signedOut
        default: throw SyncFailure.unreachable
        }
    }

    private func ask(_ method: String, _ path: String, body: Data? = nil, token: String?, prefer: String? = nil) async throws -> (Data, Int) {
        var r = URLRequest(url: URL(string: server.url.absoluteString + "/" + path)!)
        r.httpMethod = method
        r.setValue(server.key, forHTTPHeaderField: "apikey")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let prefer { r.setValue(prefer, forHTTPHeaderField: "Prefer") }
        if let body {
            r.httpBody = body
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            return try await http.send(r)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw SyncFailure.unreachable
        }
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
