import SwiftUI

/// Kompakte Zeile in Rosie; Sichtbarkeit und Vordergrund begrenzen alle Zuhause-Abfragen.
struct DHomeWeatherRow: View {
    let weather: GassiWeather
    let home: WeatherCoordinate?
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PaperDivider()
            HStack {
                Button { expanded.toggle() } label: {
                    Label(weather.preview.snapshot.map { "Zuhause · " + $0.compactSummary } ?? weather.preview.message,
                          systemImage: weather.preview.snapshot?.systemImage ?? "cloud")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                Button("Wetter aktualisieren", systemImage: "arrow.clockwise") {
                    weather.preview.refresh(home: home, force: true)
                }
                .labelStyle(.iconOnly).disabled(weather.preview.isRefreshing || home == nil)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            if expanded {
                if let snapshot = weather.preview.snapshot {
                    GassiWeatherDetails(weather: snapshot).padding(.horizontal, 16)
                }
                if !weather.preview.message.isEmpty {
                    Text(weather.preview.message).font(.footnote).padding(.horizontal, 16)
                }
            }
        }
        .onAppear { visible = true; updateVisibility() }
        .onDisappear { visible = false; updateVisibility() }
        .onChange(of: scenePhase) { _, _ in updateVisibility() }
        .onChange(of: home) { _, _ in weather.preview.refresh(home: home) }
    }
    private func updateVisibility() {
        weather.preview.refresh(home: home)
        weather.preview.setCardVisible(visible && scenePhase == .active)
    }
}
