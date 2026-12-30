import XCTest
@testable import HabitCore

final class PackReaderTests: XCTestCase {
    func testStripWithBrandAndContainsLine() {
        let r = PackReader.read([
            .init("Rx", height: 0.03),
            .init("DOLO-650", height: 0.12),
            .init("Paracetamol Tablets IP", height: 0.05),
            .init("Each uncoated tablet contains:", height: 0.02),
            .init("Paracetamol IP 650 mg", height: 0.02),
            .init("15 Tablets", height: 0.03),
            .init("Micro Labs Limited", height: 0.02),
            .init("B.No. DOBS3456 Mfg. 05/2026 Exp. 04/2029", height: 0.02),
            .init("M.R.P. Rs. 33.00 per strip", height: 0.02),
        ])
        XCTAssertEqual(r.name, "Dolo-650")
        XCTAssertEqual(r.strength, "650 mg")
        XCTAssertEqual(r.unit, "tablets")
        XCTAssertEqual(r.packCount, 15)
        XCTAssertTrue(r.otherNames.contains("Paracetamol"), "\(r.otherNames)")
    }

    func testSyrupServingIsNotTheStrength() {
        let r = PackReader.read([
            .init("Calpol", height: 0.1),
            .init("Paracetamol Oral Suspension IP", height: 0.04),
            .init("Each 5 ml contains: Paracetamol IP 250 mg", height: 0.02),
            .init("60 ml", height: 0.03),
        ])
        XCTAssertEqual(r.name, "Calpol")
        XCTAssertEqual(r.strength, "250 mg")
        XCTAssertEqual(r.unit, "ml")
    }

    func testComboAndBoxOfStrips() {
        let r = PackReader.read([
            .init("AUGMENTIN 625 DUO", height: 0.09),
            .init("Each film coated tablet contains: Amoxycillin 500 mg Clavulanic Acid 125 mg", height: 0.02),
            .init("10 x 6 Tablets", height: 0.03),
        ])
        XCTAssertEqual(r.name, "Augmentin 625 Duo")
        XCTAssertEqual(r.strength, "500 mg + 125 mg")
        XCTAssertEqual(r.packCount, 6)
    }

    func testNothingUsefulGivesNoGuesses() {
        let r = PackReader.read([.init("Store below 25°C", height: 0.02), .init("Keep out of reach of children", height: 0.02)])
        XCTAssertTrue(r.isEmpty)
        XCTAssertNil(r.strength)
    }

    func testPricesAreNotStrengths() {
        let r = PackReader.read([.init("Vitamin D3", height: 0.1), .init("MRP Rs. 120 for 4 capsules", height: 0.02)])
        XCTAssertNil(r.strength)
        XCTAssertEqual(r.unit, "capsules")
        XCTAssertEqual(r.name, "Vitamin D3")
    }
}
