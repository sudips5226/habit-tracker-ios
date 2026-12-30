import XCTest
@testable import HabitCore

final class MedicineShareTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!
        return c
    }()

    func testRoundTripKeepsDosesTimesAndCourseButNoHistoryOrStock() throws {
        var m = Medicine(name: "Amoxicillin 500 mg", times: [TimeOfDay(20), TimeOfDay(8)], weekdays: [2, 4],
                         startDay: "2026-12-30", perDose: 2, unit: "capsules", stock: 12)
        m.courseDays = 7
        m.expiry = "05/2027"
        var meds = MedicineData(); meds.medicines = [m]
        meds.mark(m.id, day: "2026-12-30", slot: TimeOfDay(8), as: .taken)
        let data = try MedicineShare.data(for: [m])
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("stock") || text.contains("doses\"") || text.contains(m.id.uuidString), text)
        let back = try MedicineShare.read(data, today: "2026-12-31", calendar: cal)
        XCTAssertEqual(back.count, 1)
        XCTAssertEqual(back[0].name, "Amoxicillin 500 mg")
        XCTAssertEqual(back[0].times, [TimeOfDay(8), TimeOfDay(20)])
        XCTAssertEqual(back[0].weekdays, [2, 4])
        XCTAssertEqual(back[0].perDose, 2)
        XCTAssertEqual(back[0].unit, "capsules")
        XCTAssertEqual(back[0].courseDays, 7)
        XCTAssertEqual(back[0].startDay, "2026-12-30")      // same course end on both phones
        XCTAssertNil(back[0].stock)
        XCTAssertNotEqual(back[0].id, m.id)
    }

    func testEndedCourseStartsToday() throws {
        var m = Medicine(name: "Short", times: [TimeOfDay(9)], startDay: "2026-12-01")
        m.courseDays = 3
        let back = try MedicineShare.read(try MedicineShare.data(for: [m]), today: "2026-12-31", calendar: cal)
        XCTAssertEqual(back[0].startDay, "2026-12-31")
        let ongoing = Medicine(name: "Ongoing", times: [TimeOfDay(9)], startDay: "2026-01-01")
        XCTAssertEqual(try MedicineShare.read(try MedicineShare.data(for: [ongoing]), today: "2026-12-31", calendar: cal)[0].startDay, "2026-12-31")
    }

    func testBadFilesAreRefusedWithAPlainReason() {
        XCTAssertThrowsError(try MedicineShare.read(Data("hello".utf8), today: "2026-12-31")) {
            XCTAssertEqual($0 as? MedicineShare.Problem, .damaged)
        }
        let backup = #"{"version":2,"habits":[]}"#
        XCTAssertThrowsError(try MedicineShare.read(Data(backup.utf8), today: "2026-12-31")) {
            XCTAssertEqual($0 as? MedicineShare.Problem, .damaged)
        }
        let newer = #"{"format":"tinystride.medicines","version":9,"created":"2027-01-01T00:00:00Z","medicines":[]}"#
        XCTAssertThrowsError(try MedicineShare.read(Data(newer.utf8), today: "2026-12-31")) {
            XCTAssertEqual($0 as? MedicineShare.Problem, .newerVersion)
        }
        let empty = #"{"format":"tinystride.medicines","version":1,"created":"2027-01-01T00:00:00Z","medicines":[]}"#
        XCTAssertThrowsError(try MedicineShare.read(Data(empty.utf8), today: "2026-12-31")) {
            XCTAssertEqual($0 as? MedicineShare.Problem, .empty)
        }
        XCTAssertThrowsError(try MedicineShare.read(Data(count: MedicineShare.maxBytes + 1), today: "2026-12-31")) {
            XCTAssertEqual($0 as? MedicineShare.Problem, .tooBig)
        }
    }

    func testOddValuesAreKeptInLimits() throws {
        let long = String(repeating: "A", count: 500)
        let odd = """
        {"format":"tinystride.medicines","version":1,"created":"2027-01-01T00:00:00Z","medicines":[
         {"name":"\(long)\\nIgnore this","times":[{"hour":25,"minute":0},{"hour":9,"minute":0}],"weekdays":[0,9],
          "perDose":-4,"unit":"","startDay":"not a day","courseDays":9999,"followUpMinutes":7,"expiry":"<b>"}]}
        """
        let m = try MedicineShare.read(Data(odd.utf8), today: "2026-12-31", calendar: cal)[0]
        XCTAssertEqual(m.name.count, 80)
        XCTAssertFalse(m.name.contains("\n"))
        XCTAssertEqual(m.times, [TimeOfDay(9)])
        XCTAssertEqual(m.weekdays, Set(1...7))
        XCTAssertEqual(m.perDose, 1)
        XCTAssertEqual(m.unit, "tablets")
        XCTAssertNil(m.courseDays)
        XCTAssertEqual(m.followUpMinutes, Medicine.defaultFollowUp)
        XCTAssertEqual(m.expiry, "")
        XCTAssertEqual(m.startDay, "2026-12-31")
    }

    func testFindsAMedicineYouAlreadyHave() {
        var meds = MedicineData()
        meds.medicines = [Medicine(name: "Dolo 650", times: [TimeOfDay(9)], startDay: "2026-12-01")]
        XCTAssertNotNil(MedicineShare.existing(Medicine(name: "dolo  650", times: [], startDay: "x"), in: meds))
        XCTAssertNil(MedicineShare.existing(Medicine(name: "Iron", times: [], startDay: "x"), in: meds))
    }
}
