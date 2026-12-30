import XCTest
@testable import HabitCore

final class DashboardTests: XCTestCase {
    private let day = "2026-12-30" // Wednesday

    func testRingMatchesCardsAndGlanceEvenWithDoses() throws {
        var data = Demo.data(today: day)
        data.medicines.medicines.append(Medicine(name: "Sample", times: [TimeOfDay(9)], startDay: day))
        let id = try XCTUnwrap(data.medicines.medicines.first?.id)
        XCTAssertTrue(data.medicines.mark(id,
                                           day: day, slot: TimeOfDay(9), as: .taken))
        let progress = DashboardProgress(data, index: DayIndex(data), day: day)
        XCTAssertEqual(progress.done, 2)
        XCTAssertEqual(progress.planned, 6)   // demo habits after Ate well and Dev time left (Dec 30)
        XCTAssertEqual(progress.fraction, 2.0 / 6.0, accuracy: 0.0001)
        XCTAssertEqual(Glance(data, day: day).habitsDone, progress.done)
        XCTAssertEqual(Glance(data, day: day).habitsPlanned, progress.planned)
    }

    func testEmptyAndRestOnlyDayThenOptionalCompletion() throws {
        var data = Defaults.newData()
        data.habits = data.habits.filter { $0.kind == .exercise }
        data.habits[0].schedule = .on([2])
        let rest = DashboardProgress(data, index: DayIndex(data), day: day)
        XCTAssertEqual(rest.resting, 1)
        XCTAssertEqual(rest.planned, 0)
        XCTAssertEqual(rest.fraction, 0)
        let id = try XCTUnwrap(data.habit(.exercise)).id
        data.toggleTick(id, day: day)
        let done = DashboardProgress(data, index: DayIndex(data), day: day)
        XCTAssertEqual(done.resting, 0)
        XCTAssertEqual(done.fraction, 1)
        data.habits[0].enabled = false
        XCTAssertEqual(DashboardProgress(data, index: DayIndex(data), day: day).planned, 0)
    }

    func testWaterFillRespectsGoalAndGlassSize() {
        func fill(_ value: Double, _ goal: Double, _ size: Double) -> [Double]? {
            DashboardProgress.glasses(HabitDayStatus(value: value, goal: goal, done: value >= goal), glassML: size)
        }
        XCTAssertEqual(fill(1250, 2000, 250), [1, 1, 1, 1, 1, 0, 0, 0])
        XCTAssertEqual(fill(375, 750, 250), [1, 0.5, 0])
        XCTAssertEqual(fill(900, 750, 250), [1, 1, 1])
        XCTAssertNil(fill(0, 2000, 300))
        XCTAssertNil(fill(0, 3000, 250))
        XCTAssertNil(fill(0, 2000, 0))
    }

    func testActivityDistinguishesRestFromPreCreationAndImports() throws {
        var data = Defaults.newData()
        var habit = try XCTUnwrap(data.addCustomHabit(name: "Stretch", icon: "figure.cooldown", color: .mint, input: .tick, goal: 1, unit: ""))
        habit.created = try XCTUnwrap(DayKey.date(for: day))
        habit.schedule = .on([2])
        let yesterday = DayKey.adding(-1, to: day)
        let index = DayIndex(data)
        XCTAssertEqual(index.activity(habit, day: yesterday, today: day, weekStartsOn: 2), .beforeStart)
        XCTAssertEqual(index.activity(habit, day: day, today: day, weekStartsOn: 2), .rest)
        data.toggleTick(habit.id, day: yesterday)
        XCTAssertEqual(DayIndex(data).activity(habit, day: yesterday, today: day, weekStartsOn: 2), .done)
    }
}
