import XCTest
@testable import HabitCore

final class MedicineUnitTests: XCTestCase {
    func testAmountsReadRight() {
        XCTAssertEqual(MedicineUnit.amount(1, "tablets"), "1 tablet")
        XCTAssertEqual(MedicineUnit.amount(2, "tablets"), "2 tablets")
        XCTAssertEqual(MedicineUnit.amount(0.5, "tablets"), "0.5 tablets")
        XCTAssertEqual(MedicineUnit.amount(0.25, "capsules"), "0.25 capsules")
        XCTAssertEqual(MedicineUnit.amount(5, "ml"), "5 ml")
        XCTAssertEqual(MedicineUnit.amount(1, "ml"), "1 ml")
        XCTAssertEqual(MedicineUnit.amount(1, "each"), "1 each")
        XCTAssertEqual(MedicineUnit.amount(1, "puffs"), "1 puff")
        XCTAssertEqual(MedicineUnit.amount(2, "scoops"), "2 scoops")     // typed under Other, as typed
    }

    func testPackAndOldUnitsFindTheirEntry() {
        XCTAssertEqual(MedicineUnit.choice(for: "Tabs"), "tablets")
        XCTAssertEqual(MedicineUnit.choice(for: "capsule"), "capsules")
        XCTAssertEqual(MedicineUnit.choice(for: "ea"), "each")
        XCTAssertEqual(MedicineUnit.choice(for: "mL"), "ml")
        XCTAssertNil(MedicineUnit.choice(for: "scoops"))
        for unit in MedicineUnit.choices { XCTAssertEqual(MedicineUnit.choice(for: unit), unit) }
    }

    func testOldStrengthJoinsTheNameOnce() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Dolo","strength":"650 mg","times":[],"startDay":"2026-12-01","unit":"Tabs"}"#
        let m = try JSONDecoder().decode(Medicine.self, from: Data(old.utf8))
        XCTAssertEqual(m.name, "Dolo 650 mg")
        XCTAssertEqual(m.unit, "Tabs")                       // a typed unit is kept as it was
        let twice = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Dolo 650mg","strength":"650 mg","times":[],"startDay":"2026-12-01"}"#
        XCTAssertEqual(try JSONDecoder().decode(Medicine.self, from: Data(twice.utf8)).name, "Dolo 650mg")
        // Saved again, it holds no strength and reads back the same.
        let again = try JSONDecoder().decode(Medicine.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(again.name, "Dolo 650 mg")
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(m), as: UTF8.self).contains("strength"))
    }

    func testHiddenNameHidesTheStrengthToo() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Dolo","strength":"650 mg","times":[],"startDay":"2026-12-01","hideName":true}"#
        let m = try JSONDecoder().decode(Medicine.self, from: Data(old.utf8))
        XCTAssertEqual(m.publicName, "Medicine")
    }
}
