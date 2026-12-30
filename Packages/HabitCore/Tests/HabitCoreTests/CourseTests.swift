import XCTest
@testable import HabitCore

final class CourseTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }()

    func at(_ day: String, _ hour: Int) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: DayKey.date(for: day, calendar: cal)!)!
    }

    func testSevenDayCourseCountsCalendarDaysFromTheStart() {
        var m = Medicine(name: "Amoxicillin 500 mg", times: [TimeOfDay(8), TimeOfDay(20)], startDay: "2026-12-30")
        m.courseDays = 7
        XCTAssertEqual(m.lastDay(calendar: cal), "2027-01-05")
        XCTAssertEqual(m.courseText(on: "2026-12-30", calendar: cal), "Day 1 of 7")
        XCTAssertEqual(m.courseText(on: "2027-01-01", calendar: cal), "Day 3 of 7")
        XCTAssertTrue(m.isPlanned(on: "2027-01-05", calendar: cal))
        XCTAssertFalse(m.isPlanned(on: "2027-01-06", calendar: cal))
        XCTAssertFalse(m.isFinished(today: "2027-01-05", calendar: cal))
        XCTAssertTrue(m.isFinished(today: "2027-01-06", calendar: cal))
    }

    func testNoDosesOrRemindersAfterTheLastDay() {
        var data = MedicineData()
        var m = Medicine(name: "Amoxicillin", times: [TimeOfDay(8)], startDay: "2026-12-30")
        m.courseDays = 2
        data.medicines = [m]
        XCTAssertEqual(data.doses(on: "2026-12-31", now: at("2026-12-31", 7), calendar: cal).count, 1)
        XCTAssertEqual(data.doses(on: "2027-01-01", now: at("2027-01-01", 7), calendar: cal).count, 0)
        let notes = data.plannedNotifications(now: at("2026-12-31", 9), daysAhead: 3, calendar: cal)
        XCTAssertTrue(notes.isEmpty, "\(notes.map(\.date))")
        XCTAssertEqual(data.finished(today: "2027-01-01", calendar: cal).map(\.name), ["Amoxicillin"])
        XCTAssertTrue(data.current(today: "2027-01-01", calendar: cal).isEmpty)
    }

    func testWeekdaysStillApplyInsideTheCourse() {
        var m = Medicine(name: "Weekly", times: [TimeOfDay(9)], weekdays: [2], startDay: "2026-12-28") // Mondays
        m.courseDays = 14
        var data = MedicineData(); data.medicines = [m]
        XCTAssertEqual(data.dosesLeftInCourse(m, today: "2026-12-28", calendar: cal), 2)   // Dec 28, Jan 4
    }

    func testMissedDoseAddsNoDay() {
        var data = MedicineData()
        var m = Medicine(name: "Course", times: [TimeOfDay(8)], startDay: "2026-12-30")
        m.courseDays = 3
        data.medicines = [m]
        // Nothing marked on day 1: the course still ends on day 3.
        XCTAssertEqual(data.medicines[0].lastDay(calendar: cal), "2027-01-01")
        XCTAssertEqual(data.doses(on: "2026-12-30", now: at("2026-12-31", 9), calendar: cal).first?.state, .notMarked)
    }

    func testStockWarningStaysQuietWhenThePackFinishesTheCourse() {
        var data = MedicineData()
        var m = Medicine(name: "Course", times: [TimeOfDay(8), TimeOfDay(20)], startDay: "2026-12-30", stock: 4)
        m.courseDays = 2
        m.warnDaysLeft = 5
        data.medicines = [m]
        XCTAssertFalse(data.isRunningLow(data.medicines[0], today: "2026-12-30", calendar: cal))   // needs 4, has 4
        data.medicines[0].stock = 3
        XCTAssertTrue(data.isRunningLow(data.medicines[0], today: "2026-12-30", calendar: cal))
        // Ongoing medicines keep the old rule.
        data.medicines[0].courseDays = nil
        data.medicines[0].stock = 4
        XCTAssertTrue(data.isRunningLow(data.medicines[0], today: "2026-12-30", calendar: cal))
    }

    func testOldMedicinesStayOngoing() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Dolo","times":[],"startDay":"2026-12-01"}"#
        let m = try JSONDecoder().decode(Medicine.self, from: Data(old.utf8))
        XCTAssertNil(m.courseDays)
        XCTAssertNil(m.lastDay(calendar: cal))
        var c = m; c.courseDays = 5
        XCTAssertEqual(try JSONDecoder().decode(Medicine.self, from: JSONEncoder().encode(c)).courseDays, 5)
    }
}
