#if ATLAS_BETA
import SwiftUI

// Weiche zwischen Entwurf D und der bisherigen Tab-Oberfläche, nur in Atlas Beta (#79). Bei der Abnahme von D
// entfallen die bisherige Oberfläche und dieser Schalter, bevor etwas nach `main` geht.

enum AtlasDesign: String {
    case neu, bisher
    static let storageKey = "atlas.design"
}

/// Oberste Ansicht der Beta: wählt die Oberfläche, sofort wirksam ohne Neustart. Der Zustand laufender Abläufe
/// (z. B. einer Gassirunde) liegt in den Modellen, ein Wechsel verliert also nichts.
struct AtlasDesignRoot: View {
    @AppStorage(AtlasDesign.storageKey) private var design = AtlasDesign.neu

    var body: some View {
        switch design {
        case .neu: DRootView()
        case .bisher: RootView()
        }
    }
}

/// Schalter „Gestaltung: Neu / Bisher“ für die Einstellungen beider Oberflächen.
struct DesignSwitchRow: View {
    @AppStorage(AtlasDesign.storageKey) private var design = AtlasDesign.neu

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text("Gestaltung")
                Spacer(minLength: 12)
                picker.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Gestaltung")
                picker
            }
        }
    }

    private var picker: some View {
        Picker("Gestaltung", selection: $design) {
            Text("Neu").tag(AtlasDesign.neu)
            Text("Bisher").tag(AtlasDesign.bisher)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}
#endif
