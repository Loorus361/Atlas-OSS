#if ATLAS_BETA
import SwiftUI

/// Gassi-Aufzeichnung dieses iPhones in Papier (bisher im Rosie-Tab unter „Gassi“): „Route aufzeichnen“ und der
/// Startpunkt zu Hause (Issue #48). Beides gilt ab der nächsten Runde und wird nicht abgeglichen.
struct DGassiSettingsView: View {
    @Environment(GassiModel.self) private var gassi

    var body: some View {
        @Bindable var gassi = gassi
        List {
            Section {
                Toggle("Route aufzeichnen", isOn: $gassi.recordRoute)
            } footer: {
                Text("Nur auf diesem iPhone. Gilt ab der nächsten Runde.")
            }
            .listRowBackground(Paper.card)

            if gassi.recordRoute {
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
    }
}
#endif
