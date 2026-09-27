import XCTest
@testable import AtlasGassiLogic

/// Streckenanzeige: Meter unter 1.000 m, darüber Kilometer mit zwei Nachkommastellen (Issue #45).
final class GassiTextTests: XCTestCase {
    func testDistanceSwitchesToKilometersAfterRounding() {
        XCTAssertEqual(GassiText.distance(nil), "–")
        XCTAssertEqual(GassiText.distance(-5), "–")
        XCTAssertEqual(GassiText.distance(0), "0 m")
        XCTAssertEqual(GassiText.distance(740.4), "740 m")
        XCTAssertEqual(GassiText.distance(999.4), "999 m")
        XCTAssertEqual(GassiText.distance(999.6), "1,00 km")
        XCTAssertEqual(GassiText.distance(1_236), "1,24 km")
        XCTAssertEqual(GassiText.distance(12_346), "12,35 km")
    }
}
