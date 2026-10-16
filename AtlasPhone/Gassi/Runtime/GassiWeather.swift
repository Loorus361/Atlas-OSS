import Foundation
import Observation

@MainActor @Observable
final class GassiWeather {
    let engine: WeatherCaptureEngine
    let preview: WeatherHomePreview
    private let preferences: UserDefaults
    var consent: Bool { engine.consent }

    init(store: GassiStore, preferences: UserDefaults) {
        self.preferences = preferences
        let fetch: @MainActor (WeatherCoordinate, WeatherLocationSource) async throws -> WeatherSnapshot = { coordinate, source in
            var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            url.queryItems = [
                .init(name: "latitude", value: String(coordinate.latitude)),
                .init(name: "longitude", value: String(coordinate.longitude)),
                .init(name: "current", value: "temperature_2m,weather_code,precipitation,wind_speed_10m"),
                .init(name: "wind_speed_unit", value: "kmh"),
                .init(name: "temperature_unit", value: "celsius"),
                .init(name: "precipitation_unit", value: "mm"),
                .init(name: "timeformat", value: "unixtime"),
                .init(name: "timezone", value: "GMT")]
            guard let endpoint = url.url else { throw WeatherError.invalidResponse }
            try Task.checkCancellation()
            var request = URLRequest(url: endpoint)
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw WeatherError.invalidResponse
            }
            return try OpenMeteoWeatherParser.parse(data, coordinate: coordinate, locationSource: source, fetchedAt: Date())
        }
        engine = WeatherCaptureEngine(claim: { try store.claimWeatherStart($0) },
                                      active: { store.canCaptureWeather($0, recordRoute: $1) },
                                      attach: { try store.attachWeather($0, snapshot: $1) }, fetch: fetch)
        preview = WeatherHomePreview(fetch: fetch)
        setConsent(preferences.bool(forKey: "gassi.weather.consent"))
    }
    func setConsent(_ value: Bool) {
        preferences.set(value, forKey: "gassi.weather.consent")
        engine.consent = value
        preview.consent = value
        preview.coversHomePreview = value
    }
}

extension GassiHomePoint {
    var weatherCoordinate: WeatherCoordinate { .init(latitude: latitude, longitude: longitude) }
}
