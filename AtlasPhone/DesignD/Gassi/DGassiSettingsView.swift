import SwiftUI

/// Gassi-Aufzeichnung dieses iPhones in Papier (bisher im Rosie-Tab unter „Gassi“): „Route aufzeichnen“ und der
/// Startpunkt zu Hause (Issue #48). Beides gilt ab der nächsten Runde und wird nicht abgeglichen.
struct DGassiSettingsView: View {
    @Environment(GassiModel.self) private var gassi
    @State private var confirmingWeather = false

    var body: some View {
        @Bindable var gassi = gassi
        List {
            Section {
                Toggle("Route aufzeichnen", isOn: $gassi.recordRoute)
            } footer: {
                Text("Nur auf diesem iPhone. Gilt ab der nächsten Runde.")
            }
            .listRowBackground(Paper.card)

            if let weather = gassi.weather {
                Section {
                    Toggle("Wetter verwenden", isOn: Binding(get: { weather.consent }, set: {
                        if $0 { confirmingWeather = true } else { weather.setConsent(false) }
                    }))
                } footer: {
                    Text("Wetter beim Rundenstart und auf Heute. Eigene Freigabe, unabhängig von GPS; nur auf diesem iPhone.")
                }
                .listRowBackground(Paper.card)
            }
            if gassi.recordRoute || gassi.weather?.consent == true {
                Section {
                    LabeledContent("Startpunkt Zuhause") {
                        if gassi.isLocatingHome {
                            ProgressView()
                        } else {
                            Text(gassi.homePoint.map { "Festgelegt · ± \(Int($0.horizontalAccuracy.rounded())) m" } ?? "Nicht festgelegt")
                                .monospacedDigit()
                        }
                    }
                    Button("Aktuellen Standort als Startpunkt übernehmen", systemImage: "location") { gassi.captureHomePoint() }
                        .disabled(gassi.isLocatingHome)
                    if let message = gassi.homeMessage {
                        Text(message).font(.footnote).foregroundStyle(Paper.secondary)
                    }
                    if gassi.homePoint != nil, !gassi.isLocatingHome {
                        Button("Startpunkt entfernen", systemImage: "trash", role: .destructive) { gassi.removeHomePoint() }
                            .foregroundStyle(Paper.overdue)
                    }
                }
                .listRowBackground(Paper.card)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Paper.background)
        .foregroundStyle(Paper.ink)
        .tint(Paper.running)
        .navigationTitle("Gassi")
        .confirmationDialog("Wetter mit Open-Meteo verwenden?", isPresented: $confirmingWeather, titleVisibility: .visible) {
            Button("Wetter erlauben") { gassi.weather?.setConsent(true) }
        } message: {
            Text("Atlas sendet die benötigte Koordinate an Open-Meteo: einmal beim Rundenstart den verlässlich ermittelten Rundenort oder Zuhause und auf der sichtbaren Heute-Seite Zuhause. Keine Route wird übertragen. Die Freigabe ist hier jederzeit abschaltbar.")
        }
    }
}
