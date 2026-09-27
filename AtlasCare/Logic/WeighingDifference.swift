import Foundation

/// Wiegen auf dem Arm: Carlos wiegt sich allein und mit Rosie; Rosies Gewicht ist die Differenz.
/// Nur Rechenhilfe beim Eintragen – gespeichert wird allein das Ergebnis als gewöhnlicher Gewichtseintrag.
enum WeighingDifference {
    enum Outcome: Equatable {
        case weight(Decimal)
        /// Mit Rosie ist nicht schwerer als allein (vertauscht oder vertippt).
        case notHeavier
        /// Differenz außerhalb von `CareValidation.weight`.
        case outOfRange
    }

    static func rosie(withRosie: Decimal, alone: Decimal) -> Outcome {
        let difference = withRosie - alone
        guard difference > 0 else { return .notHeavier }
        return (try? CareValidation.weight(difference)) != nil ? .weight(difference) : .outOfRange
    }
}
