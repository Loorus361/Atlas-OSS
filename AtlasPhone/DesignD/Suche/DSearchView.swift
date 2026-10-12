#if ATLAS_BETA
import SwiftUI

/// Nachsehen (D6): ohne Suchbegriff zuerst die letzten Notizen und vorhandene Tags (schneller Weg zu den Notizen),
/// darunter die letzten Verlaufseinträge; mit Suchbegriff Treffer in Verlauf und Notizen (Text oder `#Tag`). Suchfeld unten anstelle der Leiste.
struct DSearchView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(GassiModel.self) private var gassi
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav
    @State private var query = ""
    @FocusState private var focused: Bool
    private static let previewCount = 3
    private static let resultLimit = 100

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let entries = DHistorySources.all(rosie: rosie, gassi: gassi, care: care, personal: personal, notes: notes)
            .filter { if case .note = $0.kind { false } else { true } }
            .sorted { $0.at > $1.at }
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
        section("Notizen") {
            PaperGroup {
                let recent = notes.notes.sorted { $0.updatedAt > $1.updatedAt }.prefix(Self.previewCount)
                if recent.isEmpty { emptyLine("Keine Notizen") }
                ForEach(recent) { note in
                    noteButton(note)
                    PaperDivider().padding(.leading, 16)
                }
                PaperLinkRow(title: "Alle Notizen", value: "\(notes.notes.count)") { nav.push(.notes(nil)) }
            }
        }
        let tags = DNoteTagSuggestions.existing(in: notes.notes, selected: []).prefix(12)
        if !tags.isEmpty {
            section("Tags") {
                // Vorschläge mit echter Funktion: vorhandene Tags, Tippen sucht danach.
                FlowChips(tags: tags.map { ($0.tag, $0.count ?? 0) }) { query = "#" + $0 }
            }
        }
        section("Verlauf") {
            PaperGroup {
                if entries.isEmpty {
                    emptyLine("Noch keine Einträge")
                }
                ForEach(entries.prefix(Self.previewCount)) { entry in
                    historyButton(entry, showsDay: entry.day != rosie.today)
                    PaperDivider().padding(.leading, 16)
                }
                PaperLinkRow(title: "Ganzer Verlauf") { nav.push(.history) }
            }
        }
    }

    // MARK: Treffer

    @ViewBuilder private func results(_ entries: [DHistoryEntry]) -> some View {
        let history = entries.filter { $0.matches(trimmed) }
        let foundNotes = notes.notes.filter { $0.matches(trimmed) }
        if history.isEmpty && foundNotes.isEmpty {
            Text("Keine Treffer für „\(trimmed)“").foregroundStyle(Paper.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !foundNotes.isEmpty {
            section("Notizen · \(foundNotes.count)") {
                PaperGroup {
                    ForEach(Array(foundNotes.enumerated()), id: \.element.id) { index, note in
                        if index > 0 { PaperDivider().padding(.leading, 16) }
                        noteButton(note)
                    }
                }
            }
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
            DHistoryRow(entry: entry, showsDay: showsDay, today: rosie.today).padding(.horizontal, 16).padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private func noteButton(_ note: LocalNote) -> some View {
        Button { nav.push(.note(note.id)) } label: {
            DNoteRow(note: note).padding(.horizontal, 16).padding(.vertical, 8)
        }
        .buttonStyle(.plain)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Paper.secondary).accessibilityHidden(true)
            TextField("Verlauf und Notizen durchsuchen", text: $query)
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

/// Tags als umbrechende Chips mit Anzahl.
private struct FlowChips: View {
    let tags: [(tag: String, count: Int)]
    let tap: (String) -> Void

    var body: some View {
        DFlowLayout(spacing: 8) {
            ForEach(tags, id: \.tag) { item in
                PaperChip(title: "#" + item.tag, detail: "\(item.count)") { tap(item.tag) }
                    .accessibilityLabel("Nach Tag \(item.tag) suchen, \(item.count) Notizen")
            }
        }
    }
}

/// Einfaches Fließlayout: Elemente nebeneinander, Umbruch bei Platzmangel.
struct DFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.init(width: width, height: nil))
            if x > 0 && x + size.width > width { y += rowHeight + spacing; x = 0; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, min(x - spacing, width))
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.init(width: bounds.width, height: nil))
            if x > bounds.minX && x + size.width > bounds.maxX { y += rowHeight + spacing; x = bounds.minX; rowHeight = 0 }
            subview.place(at: CGPoint(x: x, y: y), proposal: .init(width: min(size.width, bounds.width), height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
#endif
