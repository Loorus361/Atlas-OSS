import SwiftUI

// Bereich Privat am Mac (docs/PRIVAT.md): Seiten „Einnahmen“ und „Gewicht“. Eigener Speicher, getrennt von Rosie.

struct PrivateWorkspaceContent: View {
    let page: PersonalPage
    var body: some View {
        Group {
            switch page {
            case .intakes: PageScroll { IntakesPage() }
            case .weight: PageScroll { PrivateWeightPage() }
            }
        }
        .id(page)
    }
}

extension View {
    /// Einheitliche Fehlermeldung für Aktionen im Bereich Privat.
    func privateAlert(_ error: Binding<String?>) -> some View {
        alert("Nicht gespeichert", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("OK") { error.wrappedValue = nil }
        } message: { Text(error.wrappedValue ?? "") }
    }
}

/// Speicher nicht lesbar oder einzelne Einträge übersprungen: sichtbar statt scheinbar leer.
struct PrivateLoadError: View {
    let text: String
    var body: some View {
        Label("Private Daten nicht vollständig lesbar: \(text)", systemImage: "exclamationmark.triangle.fill")
            .font(.callout).foregroundStyle(Palette.orange).fixedSize(horizontal: false, vertical: true)
    }
}
