import SwiftUI

/// Gespeicherte Wetterdaten auf beiden Geräten. Kein Netz und keine stillschweigende Ergänzung fehlender Werte.
struct GassiWeatherDetails: View {
    let weather: WeatherSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(weather.compactSummary.isEmpty ? "Wetter" : weather.compactSummary, systemImage: weather.systemImage)
                .font(.headline)
            Text("Niederschlag: \(weather.precipitationMm.map { String($0) + " mm" } ?? "–") · Wind: \(weather.windSpeedKmh.map { String($0) + " km/h" } ?? "–")")
            if let date = weather.observedAt { Text("Datenstand: \(date.formatted(date: .abbreviated, time: .shortened))") }
            Text("Abgerufen: \(weather.fetchedAt.formatted(date: .abbreviated, time: .shortened))")
            if let location = weather.location {
                Text("\(weather.locationSource == .home ? "Zuhause" : "Rundenort"): \(location.latitude.formatted(.number.precision(.fractionLength(3)))), \(location.longitude.formatted(.number.precision(.fractionLength(3))))")
            }
            if let seconds = weather.observationIntervalSeconds {
                Text("Niederschlagszeitraum: \((seconds / 60).formatted(.number.precision(.fractionLength(0...1)))) Minuten bis zum Datenstand")
            }
            Link("Wetterdaten: Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
        }
        .font(.caption).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
