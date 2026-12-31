import XCTest
@testable import HabitCore

/// Long random stories with two and three phones, checked against a plain list of what happened.
final class SyncStoryTests: XCTestCase {
    func play(_ seed: Int, phones count: Int, rough: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let drive = FakeDrive()
        let phones = try (0..<count).map { try ScenarioPhone(root.appendingPathComponent("\($0)"), $0) }
        let story = SyncScenario.make(seed: seed, lines: 160, phones: count, rough: rough)
        var glasses: Set<UUID> = [], undone: Set<UUID> = []
        func waters(_ p: ScenarioPhone) -> Set<UUID> { Set(p.data.logs.filter { $0.habitID == p.data.habit(.water)!.id && $0.value > 0 }.map(\.id)) }
        for (n, line) in story.enumerated() {
            let (i, what, details) = SyncScenario.parse(line)
            let p = phones[i], before = waters(p)
            try await p.act(what, details, step: n, drive: drive)
            let after = waters(p)
            if !["sync", "restore", "lose"].contains(what) {
                glasses.formUnion(after.subtracting(before))
                undone.formUnion(before.subtracting(after))
            }
            // Everything survives the file format.
            p.data = try HabitFileStore.makeDecoder().decode(AppData.self, from: HabitFileStore.makeEncoder().encode(p.data))
            p.state = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(p.state))
        }
        let first = phones[0].summary()
        for p in phones {
            let mine = p.summary()
            XCTAssertTrue(mine == first, "seed \(seed), phone \(p.number): \(Set(mine).symmetricDifference(first).sorted())")
            // Never undone: there. Undone: gone, unless a backup brought it back.
            XCTAssertTrue(glasses.subtracting(undone).isSubset(of: waters(p)), "seed \(seed): lost an entry")
            if !rough { XCTAssertEqual(waters(p), glasses.subtracting(undone), "seed \(seed)") }
        }
        // And then it's quiet.
        drive.failAfterWrites = 0
        for p in phones { try await p.act("sync", [], step: story.count + 5, drive: drive) }
    }

    func testTwoPhones() async throws { for s in 0..<60 { try await play(s, phones: 2, rough: false) } }
    func testThreePhones() async throws { for s in 100..<150 { try await play(s, phones: 3, rough: false) } }
    func testTwoPhonesRough() async throws { for s in 200..<260 { try await play(s, phones: 2, rough: true) } }
    func testThreePhonesRough() async throws { for s in 300..<350 { try await play(s, phones: 3, rough: true) } }
}
