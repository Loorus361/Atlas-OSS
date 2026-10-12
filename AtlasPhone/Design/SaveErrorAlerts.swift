import SwiftUI

/// Einheitliche Meldung „Nicht gespeichert“ für Aktionen der Bereiche. Am Blatt bzw. an der Seite angebracht, damit sie
/// auch über einem geöffneten Blatt sichtbar ist.
private struct SaveErrorAlert: ViewModifier {
    @Binding var error: String?
    func body(content: Content) -> some View {
        content.alert("Nicht gespeichert", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
}

extension View {
    /// Fütterung und Medikamente.
    func feedingErrorAlert(_ error: Binding<String?>) -> some View { modifier(SaveErrorAlert(error: error)) }
    /// Pflege und Gewicht.
    func careAlert(_ error: Binding<String?>) -> some View { modifier(SaveErrorAlert(error: error)) }
    /// Bereich Privat.
    func privateAlert(_ error: Binding<String?>) -> some View { modifier(SaveErrorAlert(error: error)) }
}
