import SwiftUI

/// Einheitliche Meldung „Nicht gespeichert“ für Aktionen der Bereiche. Am Blatt bzw. an der Seite angebracht, damit sie
/// auch über einem geöffneten Blatt sichtbar ist.
extension View {
    func saveErrorAlert(_ error: Binding<String?>) -> some View {
        alert("Nicht gespeichert", item: error) { _ in
            Button("OK") {}
        } message: { Text($0) }
    }
}
