import XCTest
@testable import HabitCore

/// The server as a list in memory, with switches for what can go wrong.
final class FakeDrive: SyncDrive {
    var files: [String: (name: String, data: Data)] = [:]
    /// The day a file was last sent, where a test cares.
    var days: [String: String] = [:]
    var count = 0
    var failAfterWrites: Int?
    struct Offline: Error {}

    private func md5(_ d: Data) -> String { syncHash(d) }
    private func write() throws {
        if let n = failAfterWrites { if n <= 0 { throw Offline() }; failAfterWrites = n - 1 }
    }
    func list() async throws -> [SyncRemoteFile] { files.map { SyncRemoteFile(id: $0.key, name: $0.value.name, md5: md5($0.value.data), day: days[$0.key]) } }
    func read(_ id: String) async throws -> Data {
        guard let f = files[id] else { throw SyncFailure.notFound }
        return f.data
    }
    func create(name: String, _ data: Data) async throws -> SyncRemoteFile {
        try write()
        count += 1
        files["f\(count)"] = (name, data)
        return SyncRemoteFile(id: "f\(count)", name: name, md5: md5(data))
    }
    func replace(_ id: String, _ data: Data) async throws -> SyncRemoteFile {
        try write()
        guard let f = files[id] else { throw SyncFailure.notFound }
        files[id] = (f.name, data)
        return SyncRemoteFile(id: id, name: f.name, md5: md5(data))
    }
    func delete(_ id: String) async throws {
        guard files.removeValue(forKey: id) != nil else { throw SyncFailure.notFound }
    }
}

/// One phone: its saved data goes through the real file format at every step.
final class Phone {
    var data: AppData
    var state: SyncState
    var now: Date
    let skew: TimeInterval
    init(_ data: AppData = Defaults.newData(), device: String, skew: TimeInterval = 0, isPrivate: Bool = true) {
        self.data = data
        state = SyncState(account: "a", accountName: "a@example.com", device: device)
        state.includePrivate = isPrivate
        self.skew = skew
        now = Date(timeIntervalSince1970: 1_798_700_000)
    }
    func reopen() throws {
        data = try HabitFileStore.makeDecoder().decode(AppData.self, from: HabitFileStore.makeEncoder().encode(data))
        state = try SyncState.decode(state.encoded())
    }
    func sync(_ drive: some SyncDrive) async throws {
        let incoming = try await SyncEngine.fetch(state, drive)
        _ = SyncEngine.join(incoming, state: &state, data: &data, now: now.addingTimeInterval(skew))
        // What was just written must read back as exactly the same thing, or phones would answer each other for ever.
        let a = SyncView(data, includePrivate: state.includePrivate), b = SyncView(state.record, includePrivate: state.includePrivate)
        XCTAssertEqual(a.items, b.items)
        XCTAssertEqual(a.notes, b.notes)
        for k in Set(a.fields.keys).union(b.fields.keys) where !a.held.contains(k) { XCTAssertEqual(a.fields[k], b.fields[k], k) }
        try reopen()
        try await SyncEngine.send(&state, drive)
        try reopen()
    }
    var view: SyncView { SyncView(data, includePrivate: state.includePrivate) }
    func water(_ day: String) -> Double { DayIndex(data).manualTotal(data.habit(.water)!.id, day) }
    func glass(_ day: String) { data.logGlassOfWater(day: day, source: .app, at: now.addingTimeInterval(skew)) }
}

final class SyncTests: XCTestCase {
    let day = "2026-12-31"

    func pair(_ a: AppData = Defaults.newData(), _ b: AppData = Defaults.newData(), skew: TimeInterval = 0) async throws -> (Phone, Phone, FakeDrive) {
        let drive = FakeDrive()
        let x = Phone(a, device: "aaaaaaaaaaaa"), y = Phone(b, device: "bbbbbbbbbbbb", skew: skew)
        try await both(x, y, drive)
        return (x, y, drive)
    }
    func both(_ x: Phone, _ y: Phone, _ drive: FakeDrive) async throws {
        try await x.sync(drive)
        try await y.sync(drive)
        try await x.sync(drive)
        XCTAssertEqual(x.view.items, y.view.items)
        XCTAssertEqual(x.view.notes, y.view.notes)
        for k in Set(x.view.fields.keys).union(y.view.fields.keys) where !x.view.held.contains(k) && !y.view.held.contains(k) {
            XCTAssertEqual(x.view.fields[k], y.view.fields[k], k)
        }
    }

    func testGlassesOnBothPhonesAddUpAndUndoneOnesStayAway() async throws {
        let (x, y, drive) = try await pair(skew: -7200)   // the second phone's clock is two hours slow
        x.glass(day); x.glass(day); y.glass(day)
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day), 750)
        y.data.undoLast(y.data.habit(.water)!.id, day: day)
        x.glass(day)
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day), 750)
        XCTAssertEqual(y.water(day), 750)
        for _ in 0..<3 { try await both(x, y, drive) }
        XCTAssertEqual(y.water(day), 750)
    }

    func testNothingIsSentWhenNothingChanged() async throws {
        let (x, y, drive) = try await pair()
        x.glass(day)
        try await both(x, y, drive)
        drive.failAfterWrites = 0
        try await both(x, y, drive)
    }

    func testTickOnBothPhonesIsOneTickAndUntickingTakesItAway() async throws {
        let (x, y, drive) = try await pair()
        let h = x.data.addCustomHabit(name: "Stretch", icon: "star.fill", color: .green, input: .tick, goal: 1, unit: "")!
        try await both(x, y, drive)
        x.data.toggleTick(h.id, day: day)
        y.data.toggleTick(h.id, day: day)
        try await both(x, y, drive)
        XCTAssertEqual(x.data.logs.filter { $0.habitID == h.id }.count, 1)
        y.data.toggleTick(h.id, day: day)
        try await both(x, y, drive)
        XCTAssertTrue(x.data.logs.filter { $0.habitID == h.id }.isEmpty)
        XCTAssertEqual(y.data.reminders.filter { $0.habitID == h.id }.count, 1)
    }

    func testTypedTotalsDontAdd() async throws {
        let (x, y, drive) = try await pair()
        let h = x.data.addCustomHabit(name: "Read", icon: "book", color: .green, input: .count, goal: 10, unit: "pages")!
        try await both(x, y, drive)
        x.data.setTotal(h.id, day: day, value: 12)
        y.data.setTotal(h.id, day: day, value: 20)
        y.data.logs[y.data.logs.count - 1].time.addTimeInterval(60)
        y.data.log(h.id, value: 1, day: day)
        try await both(x, y, drive)
        XCTAssertEqual(DayIndex(x.data).manualTotal(h.id, day), 21)
        x.data.setTotal(h.id, day: day, value: 5)
        try await both(x, y, drive)
        XCTAssertEqual(DayIndex(y.data).manualTotal(h.id, day), 5)
        x.data.undoLast(h.id, day: day)
        try await both(x, y, drive)
        XCTAssertEqual(DayIndex(y.data).manualTotal(h.id, day), 0)
    }

    func testEditsToDifferentPartsOfAHabitAreBothKept() async throws {
        let (x, y, drive) = try await pair(skew: 3600)
        let h = x.data.addCustomHabit(name: "Read", icon: "book", color: .green, input: .count, goal: 10, unit: "pages")!
        try await both(x, y, drive)
        x.data.habits[x.data.habits.firstIndex { $0.id == h.id }!].name = "Read slowly"
        y.data.habits[y.data.habits.firstIndex { $0.id == h.id }!].goal = 25
        y.data.habits[y.data.habits.firstIndex { $0.id == h.id }!].schedule = .on([2, 4])
        try await both(x, y, drive)
        for p in [x, y] {
            let got = p.data.habits.first { $0.id == h.id }!
            XCTAssertEqual(got.name, "Read slowly")
            XCTAssertEqual(got.goal, 25)
            XCTAssertEqual(got.schedule, .on([2, 4]))
        }
        // An edit made after seeing the other phone's wins, even with a clock an hour behind it.
        x.data.habits[x.data.habits.firstIndex { $0.id == h.id }!].goal = 7
        try await both(x, y, drive)
        XCTAssertEqual(y.data.habits.first { $0.id == h.id }!.goal, 7)
    }

    func testDeletedHabitStaysDeletedAndArchiveTravels() async throws {
        let (x, y, drive) = try await pair()
        let h = x.data.addCustomHabit(name: "A", icon: "star", color: .green, input: .tick, goal: 1, unit: "")!
        let g = x.data.addCustomHabit(name: "B", icon: "star", color: .green, input: .tick, goal: 1, unit: "")!
        x.data.toggleTick(g.id, day: "2026-12-30")
        try await both(x, y, drive)
        x.data.deleteHabit(h.id)
        y.data.toggleTick(h.id, day: day)
        y.data.archiveHabit(g.id)
        try await both(x, y, drive)
        try await both(x, y, drive)
        for p in [x, y] {
            XCTAssertNil(p.data.habits.first { $0.id == h.id })
            XCTAssertFalse(p.data.logs.contains { $0.habitID == h.id })
            XCTAssertTrue(p.data.habits.first { $0.id == g.id }!.archived)
            XCTAssertEqual(p.data.logs.filter { $0.habitID == g.id }.count, 1)
        }
    }

    func testNotesFromBothPhonesAreKept() async throws {
        let (x, y, drive) = try await pair()
        let ex = x.data.habit(.exercise)!.id, ey = y.data.habit(.exercise)!.id
        x.data.toggleTick(ex, day: day)
        x.data.setNote(ex, day: day, note: "Ran")
        try await both(x, y, drive)
        XCTAssertEqual(y.data.note(ey, day: day), "Ran")
        x.data.setNote(ex, day: day, note: "Ran 5 km")
        y.data.setNote(ey, day: day, note: "Knee was fine")
        try await both(x, y, drive)
        let note = x.data.note(ex, day: day)!
        XCTAssertTrue(note.contains("Ran 5 km") && note.contains("Knee was fine"), note)
        XCTAssertEqual(Set(note.split(separator: "\n")).count, 2)
        y.data.setNote(ey, day: day, note: "Ran 5 km, knee fine")
        try await both(x, y, drive)
        XCTAssertEqual(x.data.note(ex, day: day), "Ran 5 km, knee fine")
        // Unticking keeps the note, here and on the other phone.
        x.data.toggleTick(ex, day: day)
        try await both(x, y, drive)
        XCTAssertEqual(y.data.note(ey, day: day), "Ran 5 km, knee fine")
        XCTAssertFalse(DayIndex(y.data).status(of: y.data.habit(.exercise)!, on: day).done)
        y.data.setNote(ey, day: day, note: "")
        try await both(x, y, drive)
        XCTAssertNil(x.data.note(ex, day: day))
    }

    func testStepsAndSleepStayOnTheirPhone() async throws {
        var a = Defaults.newData()
        for i in a.habits.indices where a.habits[i].kind != .water { a.habits[i].source = .health }
        a.setSnapshot(a.habit(.steps)!.id, day: day, total: 9999)
        a.setSnapshot(a.habit(.exercise)!.id, day: day, total: 77, workout: true)
        a.setSnapshot(a.habit(.sleep)!.id, day: day, total: 6.5)
        a.setTotal(a.habit(.steps)!.id, day: "2026-12-01", value: 4321)
        a.logs.append(LogEntry(habitID: a.habit(.exercise)!.id, day: day, value: 1, source: .health))
        let (x, y, drive) = try await pair(a)
        XCTAssertTrue(y.data.snapshots.isEmpty)
        XCTAssertTrue(y.data.logs.isEmpty)
        XCTAssertEqual(y.data.habit(.steps)!.source, .manual)
        for f in drive.files.values {
            let text = String(decoding: f.data, as: UTF8.self)
            for secret in ["9999", "77", "4321", "6.5"] { XCTAssertFalse(text.contains(":\(secret)"), text) }
        }
        XCTAssertEqual(x.data.snapshots.count, 3)
        XCTAssertEqual(x.data.logs.count, 2)
        // A goal does travel.
        y.data.habits[y.data.habits.firstIndex { $0.kind == .steps }!].goal = 11_000
        try await both(x, y, drive)
        XCTAssertEqual(x.data.habit(.steps)!.goal, 11_000)
        XCTAssertEqual(x.data.habit(.steps)!.source, .health)
    }

    // MARK: The first link

    func testFirstLinkJoinsTwoUsedPhones() async throws {
        var a = Defaults.newData(), b = Defaults.newData()
        a.habits[a.habits.firstIndex { $0.kind == .water }!].goal = 3000
        a.logGlassOfWater(day: "2026-12-30", source: .app)
        a.logGlassOfWater(day: "2026-12-29", source: .app)
        b.logGlassOfWater(day: "2026-12-30", source: .app)          // the same amount on both: one day, counted once
        b.logGlassOfWater(day: "2026-12-29", source: .app)
        b.logGlassOfWater(day: "2026-12-29", source: .app)          // different amounts: all kept
        b.habits[b.habits.firstIndex { $0.kind == .steps }!].goal = 6000
        let ra = a.addCustomHabit(name: "Read", icon: "book", color: .green, input: .tick, goal: 1, unit: "")!
        let rb = b.addCustomHabit(name: " read", icon: "star", color: .red, input: .tick, goal: 1, unit: "")!
        let only = b.addCustomHabit(name: "Yoga", icon: "star", color: .red, input: .tick, goal: 1, unit: "")!
        a.toggleTick(ra.id, day: "2026-12-28")
        b.toggleTick(rb.id, day: "2026-12-27")
        b.buddy.sharedHabits = [rb.id]
        let (x, y, _) = try await pair(a, b)
        for p in [x, y] {
            XCTAssertEqual(p.water("2026-12-30"), 250)
            XCTAssertEqual(p.water("2026-12-29"), 750)
            XCTAssertEqual(p.data.habit(.water)!.goal, 3000)
            XCTAssertEqual(p.data.habit(.steps)!.goal, 6000)
            XCTAssertEqual(p.data.habits.filter { $0.kind == .custom }.map(\.id).sorted { $0.uuidString < $1.uuidString },
                           [ra.id, only.id].sorted { $0.uuidString < $1.uuidString })
            XCTAssertEqual(Set(p.data.logs.filter { $0.habitID == ra.id }.map(\.day)), ["2026-12-28", "2026-12-27"])
        }
        XCTAssertEqual(y.data.buddy.sharedHabits, [ra.id])
        XCTAssertEqual(y.data.reminders.filter { $0.kind == .habit }.count, 2)
    }

    func testFirstLinkWithTheSameBackupOnBothDoublesNothing() async throws {
        var a = Demo.data(today: day)
        a.medicines.medicines.append(Medicine(name: "X", times: [TimeOfDay(8)], startDay: "2026-12-01", stock: 20))
        a.medicines.mark(a.medicines.medicines.last!.id, day: day, slot: TimeOfDay(8), as: .taken)
        let backup = try Backup.read(Backup.make(a))
        let before = SyncView(a, includePrivate: true)
        let (x, y, _) = try await pair(a, Backup.restore(backup, over: Defaults.newData()))
        XCTAssertEqual(x.view.items, before.items)
        XCTAssertEqual(y.view.items, before.items)
        XCTAssertEqual(y.data.logs.count, a.logs.count)
        XCTAssertEqual(y.data.medicines.medicines.last!.stock, 19)
        XCTAssertEqual(y.data.medicines.doses.count, a.medicines.doses.count)
    }

    func testSameHistoryFromACSVCountsOnce() async throws {
        var a = Defaults.newData()
        for _ in 0..<5 { a.logGlassOfWater(day: "2026-12-20", source: .app) }
        var b = Defaults.newData()
        _ = try CSVImport.merge(CSVExport.make(a), into: &b)
        let (x, y, _) = try await pair(a, b)
        XCTAssertEqual(x.water("2026-12-20"), 1250)
        XCTAssertEqual(y.water("2026-12-20"), 1250)
    }

    // MARK: Data that lost its link

    func testAFreshStartOrABrokenFileDeletesNothing() async throws {
        let (x, y, drive) = try await pair()
        for _ in 0..<4 { x.glass(day) }
        let h = x.data.addCustomHabit(name: "A", icon: "star", color: .green, input: .tick, goal: 1, unit: "")!
        try await both(x, y, drive)
        y.data = Defaults.newData()     // what the app loads when its file can't be read
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day), 1000)
        XCTAssertEqual(y.water(day), 1000)
        XCTAssertNotNil(y.data.habits.first { $0.id == h.id })
    }

    func testAnOlderAppVersionThatDropsTheLinkLosesNothing() async throws {
        let (x, y, drive) = try await pair()
        x.glass(day)
        try await both(x, y, drive)
        y.glass(day)
        y.data.syncLink = nil
        x.glass(day)
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day), 750)
    }

    func testRestoringABackupBringsBackAndKeepsNewer() async throws {
        let (x, y, drive) = try await pair()
        let h = x.data.addCustomHabit(name: "Old name", icon: "star", color: .green, input: .tick, goal: 1, unit: "")!
        x.data.toggleTick(h.id, day: "2026-12-20")
        x.glass("2026-12-20")
        try await both(x, y, drive)
        let backup = try Backup.read(Backup.make(x.data))
        XCTAssertNil(backup.syncLink)
        x.data.deleteHabit(h.id)
        y.glass(day)
        try await both(x, y, drive)
        XCTAssertNil(y.data.habits.first { $0.id == h.id })
        x.data = Backup.restore(backup, over: x.data)
        try await both(x, y, drive)
        for p in [x, y] {
            XCTAssertEqual(p.data.habits.first { $0.id == h.id }?.name, "Old name")
            XCTAssertEqual(p.data.logs.filter { $0.habitID == h.id }.count, 1)
            XCTAssertEqual(p.water("2026-12-20"), 250)
            XCTAssertEqual(p.water(day), 250)
        }
        // A day written again after the backup keeps the newer entries only.
        let w = x.data.habit(.water)!.id
        x.data.setTotal(w, day: "2026-12-20", value: 2000)
        try await both(x, y, drive)
        x.data = Backup.restore(backup, over: x.data)
        try await both(x, y, drive)
        XCTAssertEqual(y.water("2026-12-20"), 2000)
    }

    func testSignedOutAndInAgainKeepsDeletions() async throws {
        let (x, y, drive) = try await pair()
        x.glass(day); x.glass(day)
        try await both(x, y, drive)
        // y keeps its state while signed out, so what was removed meanwhile is still known.
        y.data.undoLast(y.data.habit(.water)!.id, day: day)
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day), 250)
    }

    // MARK: Medicines and Cycle

    func testDosesAndStock() async throws {
        let (x, y, drive) = try await pair(skew: 500)
        let slot = TimeOfDay(8), late = TimeOfDay(20, 30)
        x.data.medicines.medicines.append(Medicine(name: "Dolo", times: [slot, late], startDay: "2026-12-01", stock: 20))
        x.data.medicines.medicines[0].courseDays = 60
        let id = x.data.medicines.medicines[0].id
        try await both(x, y, drive)
        XCTAssertEqual(y.data.medicines.medicines[0].stock, 20)
        XCTAssertFalse(y.data.medicines.medicines[0].remind)
        XCTAssertTrue(x.data.medicines.medicines[0].remind)
        x.data.medicines.mark(id, day: day, slot: slot, as: .taken)      // the same dose on both phones
        y.data.medicines.mark(id, day: day, slot: slot, as: .taken)
        y.data.medicines.mark(id, day: day, slot: late, as: .taken)
        try await both(x, y, drive)
        for p in [x, y] {
            XCTAssertEqual(p.data.medicines.doses.count, 2)
            XCTAssertEqual(p.data.medicines.medicines[0].stock, 18)
        }
        x.data.medicines.undo(id, day: day, slot: slot)
        y.data.medicines.refill(id, adding: 10)
        try await both(x, y, drive)
        for p in [x, y] {
            XCTAssertNil(p.data.medicines.log(id, day: day, slot: slot))
            XCTAssertEqual(p.data.medicines.medicines[0].stock, 29)
        }
        x.data.medicines.mark(id, day: day, slot: slot, as: .skipped)
        x.data.medicines.medicines[0].courseDays = nil
        x.data.medicines.medicines[0].stock = nil
        try await both(x, y, drive)
        XCTAssertEqual(y.data.medicines.log(id, day: day, slot: slot)?.mark, .skipped)
        XCTAssertNil(y.data.medicines.medicines[0].stock)
        XCTAssertNil(y.data.medicines.medicines[0].courseDays)
        y.data.medicines.medicines.removeAll()
        y.data.medicines.doses.removeAll()
        x.data.medicines.mark(id, day: "2027-01-01", slot: slot, as: .taken)
        try await both(x, y, drive)
        XCTAssertTrue(x.data.medicines.medicines.isEmpty && x.data.medicines.doses.isEmpty)
    }

    func testCycleTravelsAndWhatHealthFilledInStays() async throws {
        var a = Defaults.newData()
        a.cycle.enabled = true
        a.cycle.requireFaceID = true
        a.cycle.syncHealth = true
        a.cycle.set(CycleDay(day: "2026-11-30", flow: .heavy, source: .health))
        a.cycle.healthTemperatures = ["2026-11-29": 36.61]
        a.cycle.startPeriod(on: "2026-12-28", through: day)
        a.cycle.set(CycleDay(day: "2026-12-10", symptoms: [.tired, .acne], note: "x", lhTest: .positive, temperature: 36.5))
        let (x, y, drive) = try await pair(a)
        XCTAssertTrue(y.data.cycle.enabled && y.data.cycle.requireFaceID)
        XCTAssertFalse(y.data.cycle.syncHealth)
        XCTAssertNil(y.data.cycle.entry("2026-11-30"))
        XCTAssertEqual(y.data.cycle.entry("2026-12-10"), a.cycle.entry("2026-12-10"))
        XCTAssertEqual(y.data.cycle.days.filter { $0.flow != nil }.count, 4)
        for f in drive.files.values { XCTAssertFalse(String(decoding: f.data, as: UTF8.self).contains("36.61")) }
        _ = y.data.cycle.removePeriod(containing: "2026-12-29")
        y.data.cycle.set(CycleDay(day: "2026-11-30", symptoms: [.cramps]))
        try await both(x, y, drive)
        XCTAssertEqual(x.data.cycle.days.filter { $0.flow != nil }.map(\.day), ["2026-11-30"])
        XCTAssertEqual(x.data.cycle.entry("2026-11-30")?.flow, .heavy)
        XCTAssertEqual(x.data.cycle.entry("2026-11-30")?.symptoms, [.cramps])
    }

    func testPrivateSwitch() async throws {
        let drive = FakeDrive()
        let x = Phone(device: "aaaaaaaaaaaa", isPrivate: false), y = Phone(device: "bbbbbbbbbbbb", isPrivate: false)
        x.data.medicines.medicines = [Medicine(name: "Secretol", times: [TimeOfDay(8)], startDay: "2026-12-01", stock: 9)]
        x.data.cycle.startPeriod(on: "2026-12-28", through: day)
        try await both(x, y, drive)
        XCTAssertFalse(drive.files.values.contains { String(decoding: $0.data, as: UTF8.self).contains("Secretol") || $0.name.contains("p-") })
        x.state.includePrivate = true
        try await both2(x, y, drive)
        XCTAssertTrue(y.data.medicines.medicines.isEmpty)
        // The same medicine typed in on the other phone, before its switch goes on.
        y.data.medicines.medicines = [Medicine(name: "secretol ", times: [TimeOfDay(8)], startDay: "2026-12-05"),
                                      Medicine(name: "Other", times: [TimeOfDay(9)], startDay: "2026-12-05")]
        y.data.medicines.mark(y.data.medicines.medicines[0].id, day: day, slot: TimeOfDay(8), as: .taken)
        y.state.includePrivate = true
        try await both(x, y, drive)
        XCTAssertEqual(Set(x.data.medicines.medicines.map(\.name)), ["Secretol", "Other"])
        XCTAssertEqual(x.data.medicines.doses.count, 1)
        XCTAssertEqual(y.data.cycle.days.count, 4)
        // Turning it off on one phone removes them from Drive and stops both; what's on the phones stays.
        try await SyncEngine.deleteCopy(drive, onlyPrivate: true)
        x.state.forgetPrivate()
        do { try await y.sync(drive); XCTFail() } catch SyncFailure.privateCopyDeleted {}
        y.state.forgetPrivate()
        try await both(x, y, drive)
        XCTAssertFalse(drive.files.values.contains { $0.name.contains("p-") || String(decoding: $0.data, as: UTF8.self).contains("ecretol") })
        XCTAssertEqual(y.data.medicines.medicines.count, 2)
        x.glass(day)
        try await both(x, y, drive)
        XCTAssertEqual(y.water(day), 250)
    }
    func both2(_ x: Phone, _ y: Phone, _ d: FakeDrive) async throws { try await x.sync(d); try await y.sync(d); try await x.sync(d) }

    // MARK: Drive's bad days

    func testDeletingTheCopyStopsTheOtherPhone() async throws {
        let (x, y, drive) = try await pair()
        y.glass(day)
        try await both(x, y, drive)
        try await SyncEngine.deleteCopy(drive)
        XCTAssertTrue(drive.files.isEmpty)
        do { try await y.sync(drive); XCTFail() } catch SyncFailure.copyDeleted {}
        XCTAssertTrue(drive.files.isEmpty)
        XCTAssertEqual(y.water(day), 250)
        // Both sign in again: nothing doubles.
        x.state = SyncState(account: "a", accountName: "", device: "cccccccccccc")
        y.state = SyncState(account: "a", accountName: "", device: "dddddddddddd")
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day), 250)
    }

    func testStoppingHalfWayLosesNothing() async throws {
        let (x, y, drive) = try await pair()
        x.glass(day); x.glass("2026-11-05"); x.glass("2026-10-05")
        x.data.addCustomHabit(name: "A", icon: "star", color: .green, input: .tick, goal: 1, unit: "")
        for n in 0..<4 {
            drive.failAfterWrites = n
            try? await x.sync(drive)
            drive.failAfterWrites = nil
            try await y.sync(drive)
            y.glass(day)
        }
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day), 250 * 5)
        XCTAssertEqual(y.water("2026-10-05"), 250)
        XCTAssertEqual(y.data.customHabitCount, 1)
    }

    func testDataSavedButTheRecordNot() async throws {
        let (x, y, drive) = try await pair()
        x.glass(day)
        try await x.sync(drive)
        // y joins, saves its data, and stops before saving the record.
        let old = y.state
        _ = SyncEngine.join(try await SyncEngine.fetch(y.state, drive), state: &y.state, data: &y.data)
        y.state = old
        y.data.undoLast(y.data.habit(.water)!.id, day: day)
        y.glass(day); y.glass(day)
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day) , 750)   // the undo of an entry the record never heard of can't be known; it isn't lost either
    }

    func testTwoPhonesWithTheSameName() async throws {
        let (x, _, drive) = try await pair()
        x.glass(day)
        try await x.sync(drive)
        let z = Phone(x.data, device: "aaaaaaaaaaaa")
        z.state = x.state
        z.glass(day); x.glass(day)
        for _ in 0..<3 { try await z.sync(drive); try await x.sync(drive) }
        XCTAssertNotEqual(z.state.device, x.state.device)
        XCTAssertEqual(x.water(day), 750)
        XCTAssertEqual(z.water(day), 750)
    }

    func testDamagedAndNewerFiles() async throws {
        let (x, y, drive) = try await pair()
        drive.files["bad"] = ("tinystride_main_eeeeeeeeeeee.json", Data("{\"format\":".utf8))
        drive.files["else"] = ("holiday.json", Data("{}".utf8))
        x.glass(day)
        try await both(x, y, drive)
        XCTAssertEqual(y.water(day), 250)
        drive.files["new"] = ("tinystride_main_ffffffffffff.json", Data("{\"format\":\"app.tinystride.sync\",\"version\":2,\"x\":[]}".utf8))
        do { try await y.sync(drive); XCTFail() } catch SyncFailure.newerVersion {}
        XCTAssertEqual(y.water(day), 250)
    }

    /// Kinds of things a later version might add come through this one untouched.
    func testUnknownKeysAreKept() async throws {
        let (x, y, drive) = try await pair()
        var r = SyncRecord()
        let id = UUID().uuidString
        r.items["q/2026-12-31/zz"] = SyncItem(n: 1, v: .object(["a": .list([.number(1.5), .null, .bool(true)])]))
        r.fields["h/water/sparkle"] = SyncField(t: SyncClock.stamp(5, 0, "ffffffffffff"), v: .string("yes"))
        r.items["h/\(id)"] = SyncItem()
        r.fields["h/\(id)/input"] = SyncField(t: SyncClock.stamp(5, 0, "ffffffffffff"), v: .string("mood"))
        r.fields["h/\(id)/name"] = SyncField(t: SyncClock.stamp(5, 0, "ffffffffffff"), v: .string("Mood"))
        r.fields["h/\(id)/goal"] = SyncField(t: SyncClock.stamp(5, 0, "ffffffffffff"), v: .number(1))
        r.items["l/2026-12-31/\(UUID().uuidString)"] = SyncItem(n: 1, v: .object(["h": .string(id), "v": .number(3), "t": .number(1), "s": .string("app")]))
        for (part, rec) in SyncFile.split(r, includePrivate: true) {
            _ = try await drive.create(name: SyncFile.name(part: part, device: "ffffffffffff"),
                                       SyncFile(device: "ffffffffffff", part: part, record: rec).encoded())
        }
        x.glass(day)
        try await both(x, y, drive)
        try await both(x, y, drive)
        for p in [x, y] {
            for (k, i) in r.items { XCTAssertEqual(p.state.record.items[k], i) }
            for (k, f) in r.fields { XCTAssertEqual(p.state.record.fields[k], f) }
            XCTAssertEqual(p.data.customHabitCount, 0)
        }
    }

    func testFilesOfAPhoneGoneForHalfAYearAreTidiedAway() async throws {
        let (x, y, drive) = try await pair()
        y.glass(day)
        try await both(x, y, drive)
        func devices() -> Set<String> { Set(drive.files.values.compactMap { SyncFile.parse(name: $0.name)?.device }) }
        func tidy(_ now: String) async throws {
            let incoming = try await SyncEngine.fetch(x.state, drive)
            try await SyncEngine.tidy(x.state, incoming, drive, now: DayKey.date(for: now)!)
        }
        for id in drive.files.keys { drive.days[id] = "2026-12-31" }
        try await tidy("2027-06-01")
        XCTAssertEqual(devices().count, 2)
        // One of its files changed since: left alone until it's joined.
        let mine = drive.files.first { $0.value.name.hasSuffix("bbbbbbbbbbbb.json") && $0.value.name.contains("_main_") }!
        x.state.seen[mine.key] = "older"
        try await tidy("2027-08-01")
        XCTAssertEqual(drive.files.values.filter { $0.name.contains("bbbbbbbbbbbb") }.count, 1)
        x.state.seen[mine.key] = syncHash(mine.value.data)
        try await tidy("2027-08-01")
        XCTAssertEqual(devices(), ["aaaaaaaaaaaa"])
        // A new phone still gets all of it, and the old one is told and can join again.
        let z = Phone(device: "cccccccccccc")
        try await z.sync(drive)
        XCTAssertEqual(z.water(day), 250)
        do { try await y.sync(drive); XCTFail() } catch { XCTAssertEqual(error as? SyncFailure, .copyDeleted) }
        y.state = SyncState(account: "a", accountName: "", device: "dddddddddddd")
        y.state.includePrivate = true
        try await both(x, y, drive)
        XCTAssertEqual(x.water(day), 250)
    }
}
