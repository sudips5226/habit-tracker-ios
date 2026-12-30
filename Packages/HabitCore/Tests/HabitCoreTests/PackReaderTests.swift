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

    func testExpiryIsNeverTheMadeOnDate() {
        XCTAssertEqual(PackReader.expiry(in: ["B.No. DOBS3456 Mfg. 05/2026 Exp. 04/2029"]), "04/2029")
        XCTAssertEqual(PackReader.expiry(in: ["MFG.DT. NOV.2025", "EXP.DT. OCT.2027"]), "10/2027")
        XCTAssertEqual(PackReader.expiry(in: ["Use before", "03/28"]), "03/2028")
        XCTAssertEqual(PackReader.expiry(in: ["Expiry date: 31-12-2027"]), "12/2027")
        XCTAssertNil(PackReader.expiry(in: ["Mfd: 05/2026"]))
        XCTAssertNil(PackReader.expiry(in: ["05/2026  04/2029"]))   // no word, no guess
    }

    func testOldMedicineDecodesWithoutExpiry() throws {
        let json = #"{"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301","name":"Iron","startDay":"2026-12-28","times":[{"hour":9,"minute":0}]}"#
        let m = try JSONDecoder().decode(Medicine.self, from: Data(json.utf8))
        XCTAssertEqual(m.expiry, "")
    }

    // Patterns seen when reading made-up pack pictures with tilt, glare and blur.
    func testNoisyReadingPatterns() {
        // A form line is never the name; the ingredient line after "contains" is a choice.
        var r = PackReader.read([
            .init("Gastro-resistant Tablets Ip", height: 0.07),
            .init("Each enteric Coated tablet contains: Pantoprazole Sodium jp", height: 0.05),
            .init("eq. to Pantoprazole 40mg", height: 0.05),
            .init("15 Tablets", height: 0.04),
        ], year: 2026)
        XCTAssertNotEqual(r.name, "Gastro-resistant")
        XCTAssertEqual(r.strength, "40 mg")
        XCTAssertEqual(r.packCount, 15)
        // Ingredients that wrap onto the next line, and a bottle size that isn't a strength.
        r = PackReader.read([
            .init("Shelcal 500", height: 0.1),
            .init("Each film coated tablet contains: Calcium Carbonate 1250 mg", height: 0.03),
            .init("Vitamin D3 250 IU", height: 0.03),
        ], year: 2026)
        XCTAssertEqual(r.strength, "1250 mg + 250 IU")
        r = PackReader.read([
            .init("Calpol", height: 0.1),
            .init("Each 5 ml contains: Paracetamol IP 250 mg", height: 0.03),
            .init("60 ml", height: 0.03),
        ], year: 2026)
        XCTAssertEqual(r.strength, "250 mg")
        // A misread year far in the past is dropped rather than shown.
        r = PackReader.read([.init("Telma 40", height: 0.1), .init("MFG 09/26 EXP 08/22", height: 0.03)], year: 2026)
        XCTAssertNil(r.expiry)
    }
}
