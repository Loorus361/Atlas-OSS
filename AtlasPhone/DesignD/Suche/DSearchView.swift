import SwiftUI

struct DSearchView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(GassiModel.self) private var gassi
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    // Nur Änderungen der Quellen bauen den Verlauf neu auf. Die Eingabe lebt in der Unteransicht.
    var body: some View {
        let entries = DHistorySources.all(rosie: rosie, gassi: gassi, care: care, personal: personal)
            .sorted { $0.at > $1.at }
        DSearchResults(entries: entries, today: rosie.today)
    }
}

private struct DSearchResults: View {
    let entries: [DHistoryEntry]
    let today: String
    @Environment(DNavigation.self) private var nav
    @State private var query = ""
    @FocusState private var focused: Bool
    private static let previewCount = 3
    private static let resultLimit = 100

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Nachsehen").font(.largeTitle.weight(.bold)).foregroundStyle(Paper.ink)
                    .accessibilityAddTraits(.isHeader)
                if trimmed.isEmpty {
                    overview(entries)
                } else {
                    results(entries)
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Paper.background)
        .navigationTitle("Nachsehen")
        .toolbarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        .safeAreaInset(edge: .bottom, spacing: 0) { searchField }
        .tint(Paper.ink)
        .dHidesBottomBar()
    }

    // MARK: Ohne Suchbegriff

    @ViewBuilder private func overview(_ entries: [DHistoryEntry]) -> some View {
        section("Verlauf") {
            PaperGroup {
                if entries.isEmpty {
                    emptyLine("Noch keine Einträge")
                }
                ForEach(entries.prefix(Self.previewCount)) { entry in
                    historyButton(entry, showsDay: entry.day != today)
                    PaperDivider().padding(.leading, 16)
                }
                PaperLinkRow(title: "Ganzer Verlauf") { nav.push(.history) }
            }
        }
    }

    // MARK: Treffer

    @ViewBuilder private func results(_ entries: [DHistoryEntry]) -> some View {
        let history = entries.filter { $0.matches(trimmed) }
        if history.isEmpty {
            Text("Keine Treffer für „\(trimmed)“").foregroundStyle(Paper.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !history.isEmpty {
            section("Verlauf · \(history.count)") {
                PaperGroup {
                    ForEach(Array(history.prefix(Self.resultLimit).enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { PaperDivider().padding(.leading, 16) }
                        historyButton(entry, showsDay: true)
                    }
                }
                if history.count > Self.resultLimit {
                    PaperFootnote("Die neuesten \(Self.resultLimit) Treffer. Genauer suchen, um ältere zu finden.")
                }
            }
        }
    }

    // MARK: Bausteine

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(Paper.ink).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func emptyLine(_ text: String) -> some View {
        VStack(spacing: 0) {
            Text(text).foregroundStyle(Paper.secondary)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, 16)
            PaperDivider().padding(.leading, 16)
        }
    }

    private func historyButton(_ entry: DHistoryEntry, showsDay: Bool) -> some View {
        Button { DHistoryOpen.open(entry, nav: nav) } label: {
            DHistoryRow(entry: entry, showsDay: showsDay, today: today).padding(.horizontal, 16).padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Paper.secondary).accessibilityHidden(true)
            TextField("Verlauf durchsuchen", text: $query)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Paper.outline).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Suche leeren")
            }
        }
        .padding(.leading, 16).padding(.trailing, query.isEmpty ? 16 : 4)
        .frame(minHeight: 52)
        .background(Paper.card, in: .capsule)
        .overlay(Capsule().strokeBorder(Paper.line))
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Paper.background.opacity(0.96))
    }
}
