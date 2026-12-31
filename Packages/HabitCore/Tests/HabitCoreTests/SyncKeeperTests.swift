import XCTest
@testable import HabitCore

/// The Sync page's buttons, on phones that share the local Supabase. The same cases as SyncKeeperTest.kt.
@MainActor
final class SyncKeeperTests: XCTestCase {
    let day = "2026-12-31"

    /// One phone: the app's data, what it keeps about syncing, and a line that can be cut.
    @MainActor
    final class App: SyncHost {
        final class Shelf: SyncShelf, @unchecked Sendable {
            private let lock = NSLock()
            private var kept: [String: Data] = [:]
            func read(_ name: String) -> Data? { lock.withLock { kept[name] } }
            func write(_ name: String, _ data: Data?) { lock.withLock { kept[name] = data } }
            var names: Set<String> { lock.withLock { Set(kept.keys) } }
        }
        let shelf = Shelf()
        let line = SyncServerTests.Line()
        let server: SyncServer
        var data = Defaults.newData()
        var diskFull = false
        var keeper: SyncKeeper!

        init(_ server: SyncServer) {
            self.server = server
            restart()
        }
        /// The app is closed and opened again.
        func restart() {
            data = try! HabitFileStore.makeDecoder().decode(AppData.self, from: HabitFileStore.makeEncoder().encode(data))
            keeper = SyncKeeper(server: server, shelf: shelf, host: self, http: line)
        }
        func edit(_ work: (inout AppData) -> SyncEngine.Outcome) -> Bool {
            var fresh = data
            if work(&fresh).dataChanged {
                if diskFull { return false }
                data = fresh
            }
            return true
        }
        func signIn(_ who: String) async throws {
            let (page, secret) = keeper.signInPage(provider: "keycloak")
            await keeper.finishSignIn(try await SyncServerTests.Browser().signIn(page, as: who), secret: secret)
        }
        func tap(_ day: String) { data.logGlassOfWater(day: day, source: .app) }
        func water(_ day: String) -> Double { DayIndex(data).manualTotal(data.habit(.water)!.id, day) }
        func addMedicine(_ name: String) { data.medicines.medicines.append(Medicine(name: name, times: [], startDay: "2026-12-30")) }
        var medicines: Set<String> { Set(data.medicines.medicines.map(\.name)) }
        var status: SyncKeeper.Status { keeper.status }
    }

    func server() throws -> SyncServer {
        guard let s = ProcessInfo.processInfo.environment["SYNC_TEST_SERVER"], !s.isEmpty else { throw XCTSkip("no local server") }
        return SyncServer(url: URL(string: s)!, key: "test")
    }
    func someone() -> String { "\(UUID().uuidString.prefix(8).lowercased())@example.com" }
    func pair(_ who: String) async throws -> (App, App) {
        let x = App(try server()), y = App(try server())
        try await x.signIn(who); try await y.signIn(who)
        return (x, y)
    }

    func testEverydaySync() async throws {
        let who = someone(), (x, y) = try await pair(who)
        XCTAssertEqual(x.status.name, who)
        XCTAssertNotNil(x.status.lastSync)
        x.tap(day); y.tap(day)
        await x.keeper.sync(); await y.keeper.sync(); await x.keeper.sync()
        XCTAssertEqual(x.water(day), 500); XCTAssertEqual(y.water(day), 500)
        // Offline, closed and opened: taps wait, then join.
        x.line.down = true
        x.tap(day)
        await x.keeper.sync()
        XCTAssertEqual(x.status.note, SyncKeeper.offline)
        XCTAssertEqual(x.status.name, who)
        x.restart()
        x.tap(day)
        x.line.down = false
        await x.keeper.sync(); await y.keeper.sync()
        XCTAssertNil(x.status.note)
        XCTAssertEqual(y.water(day), 1000)
        // Nothing about medicines goes anywhere until the switch is on.
        x.addMedicine("Thyrox")
        await x.keeper.sync(); await y.keeper.sync()
        XCTAssertEqual(y.medicines, [])
    }

    func testNobodySignedInNeverUsesTheInternet() async throws {
        let x = App(SyncServer(url: URL(string: "http://127.0.0.1:1")!, key: ""))
        x.tap(day)
        await x.keeper.sync()
        x.keeper.beforeRestore(&x.data)
        XCTAssertEqual(x.status, SyncKeeper.Status())
        XCTAssertEqual(x.line.count, 0)
        XCTAssertEqual(x.shelf.names, [])
    }

    func testFullPhoneNeverLosesATap() async throws {
        let who = someone(), (x, y) = try await pair(who)
        y.tap(day); await y.keeper.sync()
        x.tap(day)
        x.diskFull = true
        await x.keeper.sync()
        XCTAssertNotNil(x.status.note)
        x.diskFull = false
        await x.keeper.sync(); await y.keeper.sync()
        XCTAssertEqual(x.water(day), 500); XCTAssertEqual(y.water(day), 500)
    }

    func testMedicinesWithACode() async throws {
        let who = someone(), (x, y) = try await pair(who)
        x.addMedicine("Thyrox"); y.addMedicine("Shelcal")
        func turn(_ a: App, code: String? = nil, _ want: SyncKeeper.Private, line: UInt = #line) async {
            let got = await a.keeper.turnOnPrivate(typed: code)
            XCTAssertEqual(got, want, line: line)
        }
        await turn(x, .on)
        let code = try XCTUnwrap(x.status.code)
        XCTAssertTrue(x.status.includePrivate)
        await turn(y, .needsCode)
        await turn(y, code: "abc", .wrongCode)
        await turn(y, code: SyncLock.newCode(), .wrongCode)
        XCTAssertFalse(y.status.includePrivate)
        XCTAssertNil(y.status.code)
        await turn(y, code: SyncLock.pretty(code).lowercased(), .on)
        await x.keeper.sync()
        XCTAssertEqual(x.medicines, ["Thyrox", "Shelcal"]); XCTAssertEqual(x.medicines, y.medicines)
        // Still on after the app is opened again.
        y.restart()
        y.addMedicine("Dolo")
        await y.keeper.sync(); await x.keeper.sync()
        XCTAssertEqual(x.medicines.count, 3)

        // Off on one phone: gone from the server, the other phone is told, both keep theirs.
        await y.keeper.turnOffPrivate()
        XCTAssertFalse(y.status.includePrivate)
        await x.keeper.sync()
        XCTAssertFalse(x.status.includePrivate)
        XCTAssertTrue(x.status.note!.contains("turned off on another phone"))
        XCTAssertEqual(x.medicines.count, 3); XCTAssertEqual(y.medicines.count, 3)
        x.restart()
        await x.keeper.sync()
        XCTAssertTrue(x.status.stopped, "stays until it's been read")
        await x.keeper.dismiss(); await x.keeper.sync()
        XCTAssertNil(x.status.note)
        // On again: a new code, and no doubles.
        await turn(x, .on)
        XCTAssertNotEqual(x.status.code, code)
        await turn(y, code: x.status.code, .on)
        await x.keeper.sync()
        XCTAssertEqual(x.data.medicines.medicines.count, 3); XCTAssertEqual(y.data.medicines.medicines.count, 3)
    }

    func testCodeLost() async throws {
        let who = someone(), (x, y) = try await pair(who)
        x.addMedicine("Thyrox")
        _ = await x.keeper.turnOnPrivate()
        await y.keeper.startPrivateOver()
        XCTAssertTrue(y.status.includePrivate)
        await x.keeper.sync()
        XCTAssertFalse(x.status.includePrivate)
        let on = await x.keeper.turnOnPrivate(typed: y.status.code)
        XCTAssertEqual(on, .on)
        await y.keeper.sync()
        XCTAssertEqual(y.medicines, ["Thyrox"])
    }

    func testSwitchOffWithNoLineStaysOn() async throws {
        let x = App(try server())
        try await x.signIn(someone())
        _ = await x.keeper.turnOnPrivate()
        x.line.down = true
        await x.keeper.turnOffPrivate()
        XCTAssertTrue(x.status.includePrivate, "nothing says it's off while the copy is still there")
        XCTAssertEqual(x.status.note, SyncKeeper.offline)
        let deleted = await x.keeper.deleteAccount()
        XCTAssertFalse(deleted)
        XCTAssertNotNil(x.status.name)
    }

    func testSignOutAndBackIn() async throws {
        let who = someone(), (x, y) = try await pair(who)
        x.tap(day)
        await x.keeper.sync(); await y.keeper.sync()
        await x.keeper.signOut()
        XCTAssertNil(x.status.name)
        x.tap(day)
        y.data.undoLast(y.data.habit(.water)!.id, day: day)
        await y.keeper.sync(); await x.keeper.sync()
        XCTAssertEqual(x.water(day), 500)
        x.restart()
        try await x.signIn(who)
        await y.keeper.sync()
        XCTAssertEqual(x.water(day), 250); XCTAssertEqual(y.water(day), 250)
        // Another account: this phone's own things go there too, nothing is mixed up.
        await x.keeper.signOut()
        try await x.signIn(someone())
        await x.keeper.sync()
        XCTAssertEqual(x.water(day), 250)
    }

    func testDeleteAccountOnOnePhone() async throws {
        let who = someone(), (x, y) = try await pair(who)
        x.tap(day)
        await x.keeper.sync(); await y.keeper.sync()
        let deleted = await x.keeper.deleteAccount()
        XCTAssertTrue(deleted)
        XCTAssertNil(x.status.name)
        await y.keeper.sync()
        XCTAssertNil(y.status.name)
        XCTAssertTrue(y.status.stopped)
        try await Task.sleep(nanoseconds: 200_000_000)   // the memory of the last sync goes in the background
        XCTAssertEqual(x.shelf.names, [])
        XCTAssertEqual(y.shelf.names, ["stopped"])
        XCTAssertEqual(x.water(day), 250); XCTAssertEqual(y.water(day), 250)
        try await x.signIn(who); try await y.signIn(who)
        await x.keeper.sync()
        XCTAssertEqual(x.water(day), 250); XCTAssertEqual(y.water(day), 250)
    }

    func testRestoreKeepsWhatWasntSentYet() async throws {
        let who = someone(), (x, y) = try await pair(who)
        let backup = try Backup.make(x.data)
        x.tap(day)
        x.restart()
        // As AppModel.restore does it.
        x.keeper.beforeRestore(&x.data)
        x.data = Backup.restore(try Backup.read(backup), over: x.data)
        await x.keeper.sync(); await y.keeper.sync()
        XCTAssertEqual(x.water(day), 250); XCTAssertEqual(y.water(day), 250)
    }

    func testManyTapsAtOnceWaitTheirTurn() async throws {
        let x = App(try server()), who = someone()
        try await x.signIn(who)
        async let a: Void = x.keeper.sync(), b = x.keeper.turnOnPrivate(), c: Void = x.keeper.sync(), d: Void = x.keeper.turnOffPrivate()
        _ = await (a, b, c, d)
        // In whichever order they were taken, the switch and the server agree, and nothing went wrong.
        XCTAssertNil(x.status.note)
        XCTAssertEqual(x.status.includePrivate, x.status.code != nil)
        let y = App(try server())
        try await y.signIn(who)
        let there = await y.keeper.turnOnPrivate()
        XCTAssertEqual(there, x.status.includePrivate ? .needsCode : .on)
    }
}
