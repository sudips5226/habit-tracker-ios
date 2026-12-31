import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HabitCore

/// The sync client against a real Supabase running on this computer (supabase/test/start.sh).
/// Skipped where SYNC_TEST_SERVER isn't set, such as on the Mac machine.
final class SyncServerTests: XCTestCase {
    /// What the person's browser does with the sign-in page. The stand-in for Google signs in whoever is hinted.
    final class Browser: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
        func signIn(_ page: URL, as who: String) async throws -> URL {
            let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            var url = URL(string: page.absoluteString + "&login_hint=\(who)")!
            while url.scheme == "http" {
                url = URL(string: url.absoluteString.replacingOccurrences(of: "ts-idp:8080", with: "127.0.0.1:54322"))!
                let (_, response) = try await session.data(from: url)
                url = URL(string: try XCTUnwrap((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location")))!
            }
            return url
        }
    }

    /// Counts requests, and can lose the line or play a broken server.
    final class Line: SyncHTTP, @unchecked Sendable {
        let web = SyncWeb()
        var down = false
        var answer: (String, Int)?
        var count = 0
        func send(_ request: URLRequest) async throws -> (Data, Int) {
            count += 1
            if down { throw URLError(.notConnectedToInternet) }
            if let answer { return (Data(answer.0.utf8), answer.1) }
            return try await web.send(request)
        }
    }

    final class Kept: @unchecked Sendable { var session: SyncSession?; var changes = 0 }

    func server() throws -> SyncServer {
        guard let s = ProcessInfo.processInfo.environment["SYNC_TEST_SERVER"], !s.isEmpty else { throw XCTSkip("no local server") }
        return SyncServer(url: URL(string: s)!, key: "test")
    }
    func signedIn(_ who: String, line: Line = Line(), kept: Kept = Kept()) async throws -> SyncClient {
        let c = SyncClient(try server(), http: line) { kept.session = $0; kept.changes += 1 }
        let secret = SyncClient.newVerifier()
        try await c.finishSignIn(try await Browser().signIn(c.signInPage(provider: "keycloak", verifier: secret), as: who), verifier: secret)
        return c
    }
    func someone() -> String { "\(UUID().uuidString.prefix(8).lowercased())@example.com" }
    func fails(_ want: SyncFailure, _ what: () async throws -> Void, line: UInt = #line) async {
        do { try await what(); XCTFail("went through", line: line) } catch { XCTAssertEqual(error as? SyncFailure, want, "\(error)", line: line) }
    }

    func testTwoPhonesOneAccountAndAStranger() async throws {
        let who = someone()
        let a = try await signedIn(who), b = try await signedIn(who), other = try await signedIn(someone())
        let user = await a.session!.user, same = await b.session!.user, name = await a.session!.name
        XCTAssertEqual(user, same)
        XCTAssertEqual(name, who)
        let lock = SyncLock(code: SyncLock.newCode(), user: user)!
        let da = LockedDrive(a, lock: lock), db = LockedDrive(b, lock: lock)
        let x = Phone(device: "aaaaaaaaaaaa"), y = Phone(device: "bbbbbbbbbbbb")
        x.data.medicines.medicines.append(Medicine(name: "Thyrox", times: [], startDay: "2026-12-30"))
        x.data.setNote(x.data.habit(.water)!.id, day: "2026-12-31", note: "मीठा \"quoted\" \\ 💧\u{0}\u{7}")
        try await x.sync(da); try await y.sync(db)
        x.glass("2026-12-31"); y.glass("2026-12-31")
        for _ in 0..<2 { try await x.sync(da); try await y.sync(db) }
        XCTAssertEqual(x.water("2026-12-31"), 500)
        XCTAssertEqual(y.water("2026-12-31"), 500)
        XCTAssertEqual(y.data.medicines.medicines.map(\.name), ["Thyrox"])
        XCTAssertEqual(y.data.note(y.data.habit(.water)!.id, day: "2026-12-31"), x.data.note(x.data.habit(.water)!.id, day: "2026-12-31"))

        // On the server the medicine can't be read; the habits can.
        let rows = try await a.list()
        XCTAssertTrue(rows.contains { $0.name.contains("p-main") })
        for f in rows {
            let text = String(decoding: try await a.read(f.id), as: UTF8.self)
            XCTAssertFalse(text.contains("Thyrox"))
            XCTAssertEqual(text.hasPrefix("locked1:"), f.name.contains("_p-"))
        }
        // Somebody else's account sees none of it, even asking by name.
        let seen = try await other.list()
        XCTAssertEqual(seen, [])
        await fails(.notFound) { _ = try await other.read(rows[0].id) }
        await fails(.notFound) { try await other.delete(rows[0].id) }
        await fails(.notFound) { _ = try await other.replace(rows[0].id, Data("{}".utf8)) }
    }

    func testCodeIsAskedForAndCheckedBeforeAnythingIsJoined() async throws {
        let who = someone()
        let a = try await signedIn(who), b = try await signedIn(who)
        let user = await a.session!.user
        let right = SyncLock(code: SyncLock.newCode(), user: user)!, wrong = SyncLock(code: SyncLock.newCode(), user: user)!
        let empty = try await LockedDrive(b, lock: nil).check(device: nil)
        XCTAssertEqual(empty, .none)
        let x = Phone(device: "aaaaaaaaaaaa")
        x.data.medicines.medicines.append(Medicine(name: "Thyrox", times: [], startDay: "2026-12-30"))
        try await x.sync(LockedDrive(a, lock: right))
        let mine = try await LockedDrive(a, lock: right).check(device: "aaaaaaaaaaaa")
        XCTAssertEqual(mine, .none)
        for (lock, want) in [(nil, LockedDrive<SyncClient>.Copy.locked), (wrong, .locked), (right, .opens)] {
            let got = try await LockedDrive(b, lock: lock).check(device: "bbbbbbbbbbbb")
            XCTAssertEqual(got, want)
        }
        // With the wrong code nothing private is joined or sent.
        let y = Phone(device: "bbbbbbbbbbbb")
        await fails(.wrongCode) { try await y.sync(LockedDrive(b, lock: wrong)) }
        XCTAssertNil(y.state.link)
        // "I don't have the code": the locked copy goes, this phone starts one with a new code, the first phone's switch turns off.
        try await SyncEngine.deleteCopy(b, onlyPrivate: true)
        try await y.sync(LockedDrive(b, lock: wrong))
        await fails(.privateCopyDeleted) { try await x.sync(LockedDrive(a, lock: right)) }
        x.state.forgetPrivate()
        try await x.sync(a)
        XCTAssertEqual(x.data.medicines.medicines.count, 1)
        // The first phone comes back with the second one's code, over its own rows locked with the old one.
        x.state.includePrivate = true; y.state.includePrivate = true
        for _ in 0..<2 { try await x.sync(LockedDrive(a, lock: wrong)); try await y.sync(LockedDrive(b, lock: wrong)) }
        XCTAssertEqual(y.data.medicines.medicines.map(\.name), ["Thyrox"])
    }

    func testOfflineAndPausedServerLoseNothing() async throws {
        let line = Line(), kept = Kept()
        let a = try await signedIn(someone(), line: line, kept: kept)
        let x = Phone(device: "aaaaaaaaaaaa", isPrivate: false)
        try await x.sync(a)
        x.glass("2026-12-31")
        line.down = true
        await fails(.unreachable) { try await x.sync(a) }
        line.down = false
        for broken in [("<html>Project paused</html>", 540), ("", 503), ("{\"message\":\"no\"}", 401), ("{\"message\":\"no\"}", 404), ("<html>", 200)] {
            line.answer = broken
            await fails(.unreachable) { try await x.sync(a) }
            XCTAssertNotNil(kept.session, "\(broken.1) must not sign out")
        }
        line.answer = nil
        XCTAssertEqual(x.water("2026-12-31"), 250)
        try await x.sync(a)
        let y = Phone(device: "bbbbbbbbbbbb", isPrivate: false)
        try await y.sync(a)
        XCTAssertEqual(y.water("2026-12-31"), 250)
    }

    func testPassIsRenewedAndSurvivesARestart() async throws {
        let kept = Kept()
        let a = try await signedIn(someone(), kept: kept)
        _ = try await a.list()
        var old = kept.session!
        old.expires = Date().addingTimeInterval(-5)
        let b = SyncClient(try server(), session: old) { kept.session = $0; kept.changes += 1 }
        async let one = b.list(), two = b.list(), three = b.list()
        _ = try await (one, two, three)
        XCTAssertEqual(kept.changes, 2, "asked for one new pass, not three")
        XCTAssertNotEqual(kept.session!.refresh, old.refresh)
        // A pass the server turns down is renewed once and tried again.
        old = kept.session!
        old.access = String(old.access.dropLast(6)) + "AAAAAA"
        let c = SyncClient(try server(), session: old) { kept.session = $0 }
        _ = try await c.list()
        XCTAssertNotEqual(kept.session!.refresh, old.refresh)
    }

    func testSignOutIsThisPhoneOnlyAndDeletingIsForEverybody() async throws {
        let who = someone(), kept = Kept(), keptB = Kept()
        let a = try await signedIn(who, kept: kept), b = try await signedIn(who, kept: keptB)
        let first = await a.session!.user
        let x = Phone(device: "aaaaaaaaaaaa", isPrivate: false), y = Phone(device: "bbbbbbbbbbbb", isPrivate: false)
        try await x.sync(a); try await y.sync(b)
        await a.signOut()
        XCTAssertNil(kept.session)
        await fails(.signedOut) { _ = try await a.list() }
        var rows = try await b.list()
        XCTAssertEqual(Set(rows.compactMap { SyncFile.parse(name: $0.name)?.device }), ["aaaaaaaaaaaa", "bbbbbbbbbbbb"])

        let a2 = try await signedIn(who)
        let x2 = try await signedIn(who, kept: kept)
        try await a2.deleteAccount()
        await fails(.copyDeleted) { try await y.sync(b) }
        // A phone with something new to send finds out too, and so does one whose pass has run out.
        await fails(.signedOut) { _ = try await x2.create(name: "tinystride_main_cccccccccccc.json", Data("{}".utf8)) }
        XCTAssertNil(kept.session)
        var old = keptB.session!
        old.expires = .distantPast
        let late = SyncClient(try server(), session: old) { keptB.session = $0 }
        await fails(.signedOut) { _ = try await late.list() }
        XCTAssertNil(keptB.session)
        // Signing in again makes a new, empty account.
        let again = try await signedIn(who)
        let second = await again.session!.user
        rows = try await again.list()
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(rows, [])
    }

    func testCancelledOrForgedSignIn() async throws {
        let c = SyncClient(try server())
        await fails(.notSignedIn) { try await c.finishSignIn(URL(string: "app.tinystride://signed-in?error=access_denied")!, verifier: "x") }
        let secret = SyncClient.newVerifier()
        let back = try await Browser().signIn(c.signInPage(provider: "keycloak", verifier: secret), as: someone())
        await fails(.notSignedIn) { try await c.finishSignIn(back, verifier: SyncClient.newVerifier()) }
        await fails(.notSignedIn) { try await c.signInWithApple(token: "a.b.c", nonce: "n") }
    }

    func testLongHistoryComesInPages() async throws {
        let a = try await signedIn(someone())
        for i in 0..<520 {
            _ = try await a.create(name: "tinystride_\(2000 + i / 12)-\(String(format: "%02d", i % 12 + 1))_aaaaaaaaaaaa.json", Data("{}".utf8))
        }
        let all = try await a.list()
        XCTAssertEqual(Set(all.map(\.id)).count, 520)
        XCTAssertEqual(all[0].day?.count, 10)
    }
}

final class SyncLockTests: XCTestCase {
    /// Made with this code and opened by the Android app's, and the other way round.
    struct Case: Codable { var code, user, name, clear, locked: String }

    func testSameLockOnBothPhones() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("sync-lock.json")
        if ProcessInfo.processInfo.environment["MAKE_LOCK_FILE"] != nil {
            let code = "7KQ2M4XW9PC0DE5TART1", user = "11111111-2222-3333-4444-555555555555", name = "tinystride_p-main_aaaaaaaaaaaa.json", clear = "{\"मीठा\":1}"
            let locked = String(decoding: try SyncLock(code: code, user: user)!.seal(Data(clear.utf8), name: name), as: UTF8.self)
            try JSONEncoder().encode([Case(code: code, user: user, name: name, clear: clear, locked: locked)]).write(to: file)
        }
        for c in try JSONDecoder().decode([Case].self, from: Data(contentsOf: file)) {
            let lock = try XCTUnwrap(SyncLock(code: c.code, user: c.user))
            XCTAssertEqual(String(decoding: try lock.open(Data(c.locked.utf8), name: c.name), as: UTF8.self), c.clear)
        }
    }

    func testOnlyTheRightCodeAccountAndFileOpenIt() throws {
        let code = SyncLock.newCode(), lock = SyncLock(code: code, user: "u")!
        let closed = try lock.seal(Data("Thyrox".utf8), name: "a")
        XCTAssertNotEqual(closed, try lock.seal(Data("Thyrox".utf8), name: "a"))
        XCTAssertEqual(try lock.open(closed, name: "a"), Data("Thyrox".utf8))
        XCTAssertThrowsError(try lock.open(closed, name: "b"))
        XCTAssertThrowsError(try SyncLock(code: code, user: "v")!.open(closed, name: "a"))
        XCTAssertThrowsError(try SyncLock(code: SyncLock.newCode(), user: "u")!.open(closed, name: "a"))
        XCTAssertThrowsError(try lock.open(Data("{}".utf8), name: "a"))
        XCTAssertThrowsError(try lock.open(closed.dropLast(4), name: "a"))
    }

    func testCodeIsForgivingToType() {
        XCTAssertEqual(SyncLock(code: "7kq2m-4xw9p cOde5 tarti", user: "u")?.code, "7KQ2M4XW9PC0DE5TART1")
        XCTAssertNil(SyncLock(code: "7KQ2M 4XW9P", user: "u"))
        XCTAssertNil(SyncLock(code: "7KQ2M 4XW9P C0DE5 TARTU", user: "u"))
        XCTAssertEqual(SyncLock.pretty("7KQ2M4XW9PC0DE5TART1"), "7KQ2M 4XW9P C0DE5 TART1")
        XCTAssertEqual(SyncLock.newCode().count, 20)
    }

    func testMedicinesAreNeverSentUnlocked() async throws {
        let drive = FakeDrive()
        do { _ = try await LockedDrive(drive, lock: nil).create(name: "tinystride_p-main_aaaaaaaaaaaa.json", Data()); XCTFail() } catch {}
        XCTAssertTrue(drive.files.isEmpty)
    }
}
