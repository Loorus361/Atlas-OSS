import Foundation

/// Anzeige von Gewichten für Mac und iPhone: deutsche Zahlen, höchstens die gespeicherten zwei Nachkommastellen.
enum WeightText {
    private static let locale = Locale(identifier: "de_DE")
    static func number(_ kg: Decimal) -> String {
        kg.formatted(.number.locale(locale).precision(.fractionLength(0...2)))
    }
    /// „18,6 kg“
    static func kg(_ kg: Decimal) -> String { "\(number(kg)) kg" }
    /// „+0,4 kg“, „−0,2 kg“, „±0 kg“
    static func change(_ kg: Decimal) -> String {
        if kg == 0 { return "±0 kg" }
        return (kg > 0 ? "+" : "−") + number(abs(kg)) + " kg"
    }
    /// „0,6 kg über Ziel“, „0,2 kg unter Ziel“, „am Ziel“
    static func toTarget(_ difference: Decimal) -> String {
        if difference == 0 { return "am Ziel" }
        return "\(number(abs(difference))) kg \(difference > 0 ? "über" : "unter") Ziel"
    }
    /// Eingabe „18,6“ oder „18.6“; nil bei unlesbarem Text. Wertebereich prüft `CareValidation.weight`.
    static func parse(_ text: String) -> Decimal? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, cleaned.allSatisfy({ $0.isNumber || $0 == "." }),
              cleaned.filter({ $0 == "." }).count <= 1 else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }
    /// Für Diagramme; die Speicherung bleibt dezimal.
    static func double(_ kg: Decimal) -> Double { NSDecimalNumber(decimal: kg).doubleValue }
}
