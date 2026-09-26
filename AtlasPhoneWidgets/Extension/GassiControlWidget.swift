import AppIntents
import SwiftUI
import WidgetKit

struct GassiControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: GassiWidgetSnapshotStore.controlKind, provider: GassiControlProvider()) { snapshot in
            ControlWidgetToggle("Gassi", isOn: snapshot.walkID != nil,
                action: SetGassiControlIntent(walkID: snapshot.walkID, token: snapshot.actionToken)) { running in
                Label(running ? "Beenden" : "Starten", systemImage: "figure.walk")
            }
            .tint(.green)
            .disabled(!snapshot.isAvailable)
        }
        .displayName("Gassi")
        .description("Runde starten oder beenden und speichern.")
    }
}

struct GassiControlProvider: ControlValueProvider {
    var previewValue: GassiWidgetSnapshot { .unavailable }
    func currentValue() async throws -> GassiWidgetSnapshot { GassiWidgetSnapshotStore.read() }
}
