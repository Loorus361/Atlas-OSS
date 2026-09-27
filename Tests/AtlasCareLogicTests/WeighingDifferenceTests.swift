import Foundation
import Testing
@testable import AtlasCareLogic

/// Wiegen auf dem Arm: Rosies Gewicht ist exakt die Differenz; Unsinn wird nicht als Gewicht übernommen.
struct WeighingDifferenceTests {
    private func kg(_ text: String) -> Decimal { Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))! }

    @Test func differenceIsExact() {
        #expect(WeighingDifference.rosie(withRosie: kg("96.3"), alone: kg("77.7")) == .weight(kg("18.6")))
        #expect(WeighingDifference.rosie(withRosie: kg("96.35"), alone: kg("77.7")) == .weight(kg("18.65")))
    }

    @Test func swappedOrEqualIsRejected() {
        #expect(WeighingDifference.rosie(withRosie: kg("77.7"), alone: kg("96.3")) == .notHeavier)
        #expect(WeighingDifference.rosie(withRosie: kg("77.7"), alone: kg("77.7")) == .notHeavier)
    }

    @Test func implausibleDifferenceIsRejected() {
        #expect(WeighingDifference.rosie(withRosie: kg("250"), alone: kg("80")) == .outOfRange)
        #expect(WeighingDifference.rosie(withRosie: kg("96.305"), alone: kg("77.7")) == .outOfRange)
    }
}
