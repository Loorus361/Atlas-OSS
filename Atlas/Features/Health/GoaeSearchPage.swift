import SwiftUI

/// GOÄ-Ziffern nachschlagen (docs/GESUNDHEIT.md): Suche nach Ziffer oder Stichwort im amtlichen Gebührenverzeichnis.
/// Der Katalog liegt in der App, die Suche braucht kein Netz.
extension GoaeCatalog {
    static let bundled = Result {
        guard let url = Bundle.main.url(forResource: "goae-katalog", withExtension: "json") else {
            throw HealthError.invalid("Der GOÄ-Katalog fehlt in der App.")
        }
        return try GoaeCatalog(json: Data(contentsOf: url))
    }
}

struct GoaeSearchPage: View {
    private static let shownLimit = 100

    @State private var query = ""
    @FocusState private var searching: Bool

    var body: some View {
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 14) {
                Label("GOÄ-Ziffern", systemImage: "magnifyingglass").font(.title2.weight(.semibold))
                switch GoaeCatalog.bundled {
                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.orange)
                case .success(let catalog):
                    TextField("Suche", text: $query, prompt: Text("Ziffer oder Stichwort, z. B. 3 oder Blutentnahme"))
                        .textFieldStyle(.roundedBorder).focused($searching).labelsHidden()
                    results(catalog)
                }
            }
        }
        .onAppear { searching = true }
    }

    @ViewBuilder private func results(_ catalog: GoaeCatalog) -> some View {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let found = catalog.search(trimmed)
        if trimmed.isEmpty {
            Text("Amtlicher Text aus dem Gebührenverzeichnis der GOÄ (\(catalog.count) Ziffern). Beträge sind daraus berechnet; Analogziffern stehen nicht im amtlichen Text.")
                .foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        } else if found.isEmpty {
            Text("Nichts gefunden. Analogziffern stehen nicht im amtlichen Text.").foregroundStyle(Palette.muted)
        } else {
            ForEach(found.prefix(Self.shownLimit)) { entry in
                GoaeEntryRow(entry: entry, opensAtOnce: entry.code.caseInsensitiveCompare(trimmed) == .orderedSame)
                Divider()
            }
            if found.count > Self.shownLimit {
                Text("\(found.count - Self.shownLimit) weitere Treffer. Bitte Suche genauer fassen.").font(.callout).foregroundStyle(Palette.muted)
            }
        }
    }
}

private struct GoaeEntryRow: View {
    let entry: GoaeEntry
    let opensAtOnce: Bool
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                Text(["Abschnitt \(entry.section): \(entry.sectionTitle)", entry.subsection].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                fees
                ForEach(entry.notes, id: \.self) { note in
                    Text(note).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
            .padding(.leading, 8).padding(.vertical, 6)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(entry.code).monospacedDigit().fontWeight(.semibold).frame(width: 48, alignment: .leading)
                Text(entry.text).lineLimit(expanded ? nil : 2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Spacer(minLength: 0)
            }
        }
        .onChange(of: opensAtOnce, initial: true) { _, opens in if opens { expanded = true } }
    }

    @ViewBuilder private var fees: some View {
        if entry.points == nil {
            Text("Keine eigene Punktzahl: Der Betrag richtet sich nach der Leistung, zu der dieser Zuschlag gehört.")
                .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        } else {
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 2) {
                GridRow {
                    if let points = entry.points { value("Punkte", String(points)) }
                    fee("Einfacher Satz", factor: 1)
                    if entry.rate != .single {
                        fee("Ohne Begründung bis \(HealthText.factorInput(entry.rate.regularFactor))-fach", factor: entry.rate.regularFactor)
                        fee("Höchstens \(HealthText.factorInput(entry.rate.maximumFactor))-fach", factor: entry.rate.maximumFactor)
                    }
                }
            }
            if entry.rate == .single {
                Text("Darf nur mit dem einfachen Satz abgerechnet werden.").font(.callout).foregroundStyle(Palette.muted)
            }
        }
    }

    private func fee(_ label: String, factor: Decimal) -> some View {
        value(label, HealthText.money(entry.fee(factor: factor)))
    }
    private func value(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption).foregroundStyle(Palette.muted)
            Text(text).monospacedDigit()
        }
    }
}
