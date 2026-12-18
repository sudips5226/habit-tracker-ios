import XCTest
@testable import HabitCore

final class CycleCorrectionTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func flowDays(_ c: CycleData) -> [String] {
        c.days.filter { $0.flow != nil }.map(\.day)
    }

    func testUndoStartRestoresExactly() {
        var c = CycleData()
        c.startPeriod(on: "2026-12-01", through: "2026-12-10", calendar: cal)
        // A symptom logged on today before the wrong tap must survive the undo.
        c.set(CycleDay(day: "2026-12-18", symptoms: [.cramps], note: "tired"))
        let before = c
        let change = c.startPeriod(on: "2026-12-18", through: "2026-12-18", calendar: cal)
        XCTAssertEqual(change.days, ["2026-12-18"])
        XCTAssertEqual(c.entry("2026-12-18")?.flow, .medium)
        c.undo(change)
        XCTAssertEqual(c, before)
        XCTAssertNil(c.entry("2026-12-18")?.flow)
        XCTAssertEqual(c.entry("2026-12-18")?.note, "tired")
    }

    func testUndoBackdatedStartClearsTheWholeWeek() {
        var c = CycleData()
        c.typicalPeriodLength = 5
        let before = c
        let change = c.startPeriod(on: "2026-12-10", through: "2026-12-18", calendar: cal)
        XCTAssertEqual(flowDays(c).count, 5)
        c.undo(change)
        XCTAssertEqual(c, before)
    }

    func testStartDoesNotTouchDaysAlreadyLogged() {
        var c = CycleData()
        c.set(CycleDay(day: "2026-12-11", flow: .heavy))
        let change = c.startPeriod(on: "2026-12-10", through: "2026-12-18", calendar: cal)
        XCTAssertFalse(change.days.contains("2026-12-11"))
        c.undo(change)
        XCTAssertEqual(flowDays(c), ["2026-12-11"])
        XCTAssertEqual(c.entry("2026-12-11")?.flow, .heavy)
    }

    func testRemovePeriodKeepsOtherLogsAndOtherPeriods() {
        var c = CycleData()
        c.startPeriod(on: "2026-12-01", through: "2026-12-18", calendar: cal)
        c.startPeriod(on: "2026-12-18", through: "2026-12-18", calendar: cal)
        var e = c.entry("2026-12-18")!
        e.symptoms = [.headache]
        e.temperature = 36.6
        c.set(e)
        let before = c
        let change = c.removePeriod(containing: "2026-12-18", calendar: cal)
        XCTAssertNotNil(change)
        XCTAssertEqual(flowDays(c), ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05"])
        XCTAssertEqual(c.entry("2026-12-18")?.symptoms, [.headache])
        XCTAssertEqual(c.entry("2026-12-18")?.temperature, 36.6)
        c.undo(change!)
        XCTAssertEqual(c, before)
    }

    func testRemovePeriodFromAnyDayInIt() {
        var c = CycleData()
        c.startPeriod(on: "2026-12-01", through: "2026-12-18", calendar: cal)
        XCTAssertNil(c.removePeriod(containing: "2026-12-10", calendar: cal))
        XCTAssertNotNil(c.removePeriod(containing: "2026-12-03", calendar: cal))
        XCTAssertTrue(flowDays(c).isEmpty)
        XCTAssertTrue(c.days.isEmpty)
    }

    func testRemovedHealthDaysStayHidden() {
        var c = CycleData()
        for d in ["2026-12-01", "2026-12-02", "2026-12-03"] {
            c.set(CycleDay(day: d, flow: .medium, source: .health), fromHealth: true)
        }
        XCTAssertTrue(c.hiddenHealthDays.isEmpty)
        let change = c.removePeriod(containing: "2026-12-02", calendar: cal)!
        XCTAssertEqual(c.hiddenHealthDays, ["2026-12-01", "2026-12-02", "2026-12-03"])
        c.undo(change)
        XCTAssertTrue(c.hiddenHealthDays.isEmpty)
        XCTAssertEqual(c.entry("2026-12-02")?.source, .health)
        // Clearing one Health day by hand hides it; logging flow on it again shows it.
        var e = c.entry("2026-12-03")!
        e.flow = nil
        c.set(e)
        XCTAssertTrue(c.hiddenHealthDays.contains("2026-12-03"))
        c.set(CycleDay(day: "2026-12-03", flow: .light))
        XCTAssertFalse(c.hiddenHealthDays.contains("2026-12-03"))
    }

    func testHiddenDaysSurviveSaveAndLoad() throws {
        var c = CycleData()
        c.hiddenHealthDays = ["2026-12-05"]
        let back = try JSONDecoder().decode(CycleData.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.hiddenHealthDays, ["2026-12-05"])
    }
}
