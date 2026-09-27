import Foundation

/// Ja/Nein-Merkmale einer Runde ohne eigene Serverspalte. Sie liegen als Schlüssel im JSON-Objekt `extra`, das der
/// Server unverändert speichert und beim Vergleich „gleicher Inhalt“ mitprüft. Ein neues Merkmal = ein neuer Fall.
public enum GassiWalkFlag: String, CaseIterable, Sendable {
    case withOtherDog = "with_other_dog"
}

extension GassiWalk {
    /// `nil` = unbekannt: Schlüssel fehlt (ältere Runden), ist `null` oder hat keinen Ja/Nein-Wert.
    public func flag(_ flag: GassiWalkFlag) -> Bool? {
        guard case .bool(let value)? = (try? gassiDecode([String: GassiJSONValue].self, extra))?[flag.rawValue]
        else { return nil }
        return value
    }

    /// Setzt oder entfernt (`nil`) nur diesen Schlüssel; alle übrigen Schlüssel in `extra` bleiben erhalten.
    /// Ein vorhandener Wert anderer Art stammt nicht von dieser Version und wird nicht überschrieben.
    public mutating func setFlag(_ flag: GassiWalkFlag, to value: Bool?) throws {
        var object: [String: GassiJSONValue]
        do { object = try gassiDecode([String: GassiJSONValue].self, extra) } catch { throw GassiWalkError.invalidExtra }
        switch object[flag.rawValue] {
        case nil, .bool?, .null?: break
        default: throw GassiWalkError.newerFormat
        }
        guard self.flag(flag) != value else { return }
        if let value { object[flag.rawValue] = .bool(value) } else { object.removeValue(forKey: flag.rawValue) }
        extra = try gassiJSON(object)
    }
}
