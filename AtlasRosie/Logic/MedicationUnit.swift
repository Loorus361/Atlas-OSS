import Foundation

/// Einheit einer Medikamentengabe aus fester Auswahl, damit keine Schreibvarianten entstehen.
/// Gespeichert wird weiterhin Text in der Einzahl (z. B. „gestrichener Messlöffel“); am Server ändert sich nichts.
/// Ältere Freitexte, die keiner Auswahl entsprechen, bleiben unverändert gespeichert und lesbar.
struct MedicationUnit: Hashable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case tablet = "Tablette", capsule = "Kapsel", teaspoon = "Teelöffel", tablespoon = "Esslöffel",
             measuringSpoon = "Messlöffel", drop = "Tropfen", milliliter = "ml", gram = "g", milligram = "mg", piece = "Stück", sachet = "Beutel"
        var id: Self { self }
        var isSpoon: Bool { [.teaspoon, .tablespoon, .measuringSpoon].contains(self) }
        var plural: String {
            switch self {
            case .tablet: "Tabletten"
            case .capsule: "Kapseln"
            default: rawValue
            }
        }
    }

    /// Füllung, nur bei Löffeln.
    enum Fill: String, CaseIterable, Identifiable, Sendable {
        case unspecified = "ohne Angabe", level = "gestrichen", heaped = "gehäuft"
        var id: Self { self }
        func adjective(plural: Bool) -> String? {
            switch self {
            case .unspecified: nil
            case .level: plural ? "gestrichene" : "gestrichener"
            case .heaped: plural ? "gehäufte" : "gehäufter"
            }
        }
    }

    static func tabletStrength(_ text: String) -> String? {
        guard text.hasPrefix("Tablette à "), text.hasSuffix(" mg") else { return nil }
        let value = String(text.dropFirst("Tablette à ".count).dropLast(3))
        return validStrength(value) ? value : nil
    }

    static func validStrength(_ value: String) -> Bool {
        guard value.wholeMatch(of: /[0-9]+([.,][0-9]+)?/) != nil,
              let number = Double(value.replacingOccurrences(of: ",", with: ".")) else { return false }
        return number.isFinite && number > 0
    }

    var kind: Kind
    var fill: Fill = .unspecified

    init(kind: Kind, fill: Fill = .unspecified) {
        self.kind = kind
        self.fill = kind.isSpoon ? fill : .unspecified
    }

    /// Erkennt nur gespeicherte Texte dieser Auswahl; Freitext älterer Einträge ergibt `nil`.
    init?(text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for kind in Kind.allCases {
            for fill in kind.isSpoon ? Fill.allCases : [.unspecified] where Self(kind: kind, fill: fill).text == text {
                self.init(kind: kind, fill: fill)
                return
            }
        }
        return nil
    }

    /// Gespeicherter Text (Einzahl).
    var text: String { phrase(plural: false) }

    func phrase(plural: Bool) -> String {
        [fill.adjective(plural: plural), plural ? kind.plural : kind.rawValue].compactMap { $0 }.joined(separator: " ")
    }

    /// „1/2 Tablette“, „2 Tabletten“, „3 gestrichene Messlöffel“. Freitext älterer Einträge unverändert.
    static func display(amount: String, unit: String) -> String {
        "\(amount) \(unitPhrase(for: amount, unit: unit))"
    }

    static func unitPhrase(for amount: String, unit: String) -> String {
        let plural = (quantity(amount) ?? 0) > 1
        if let strength = tabletStrength(unit) {
            return MedicationUnit(kind: .tablet).phrase(plural: plural) + " à " + strength + " mg"
        }
        return MedicationUnit(text: unit)?.phrase(plural: plural) ?? unit
    }

    /// Menge als Zahl: „2“, „1,5“, „1/2“, „1 1/3“, „½“. Nicht lesbar → `nil` (Anzeige dann in der Einzahl).
    static func quantity(_ amount: String) -> Double? {
        let fractions: [Character: Double] = ["½": 1.0 / 2, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "¼": 1.0 / 4, "¾": 3.0 / 4, "⅙": 1.0 / 6]
        var total = 0.0
        let parts = amount.replacingOccurrences(of: ",", with: ".").split(separator: " ")
        guard !parts.isEmpty else { return nil }
        for part in parts {
            if part.count == 1, let value = fractions[part.first!] {
                total += value
            } else if let slash = part.firstIndex(of: "/"), let top = Double(part[..<slash]),
                      let bottom = Double(part[part.index(after: slash)...]), bottom > 0 {
                total += top / bottom
            } else if let value = Double(part) {
                total += value
            } else {
                return nil
            }
        }
        return total
    }
}
