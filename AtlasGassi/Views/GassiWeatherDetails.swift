import SwiftUI

/// Gespeicherte Wetterdaten auf beiden Geräten. Kein Netz und keine stillschweigende Ergänzung fehlender Werte.
struct GassiWeatherDetails: View {
    let weather: WeatherSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(weather.compactSummary.isEmpty ? "Wetter" : weather.compactSummary, systemImage: weather.systemImage)
                .font(.subheadline.weight(.semibold))
            if !weather.detailLine.isEmpty { Text(weather.detailLine) }
            Link("Wetterdaten: Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
        }
        .font(.caption).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
