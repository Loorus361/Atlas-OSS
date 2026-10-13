import Foundation

extension GassiWalk {
    /// RosieGassi exportiert Foundation-Datumswerte (Sekunden seit 2001) unverändert in extra.weather.
    public var weather: WeatherSnapshot? {
        guard let object = try? gassiDecode([String: GassiJSONValue].self, extra),
              let raw = object["weather"], case .object = raw,
              let encoded = try? gassiJSON(raw),
              let snapshot = try? gassiDecode(WeatherSnapshot.self, encoded),
              (try? snapshot.validate()) != nil else { return nil }
        return snapshot
    }

    mutating func attachWeather(_ snapshot: WeatherSnapshot) throws {
        try snapshot.validate()
        guard isRunning else { throw GassiWalkError.completed }
        var object = try gassiDecode([String: GassiJSONValue].self, extra)
        // Auch unbekannte historische Wetterobjekte niemals überschreiben.
        guard object["weather"] == nil || object["weather"] == .null else { return }
        object["weather"] = try gassiDecode(GassiJSONValue.self, gassiJSON(snapshot))
        extra = try gassiJSON(object)
    }
}
