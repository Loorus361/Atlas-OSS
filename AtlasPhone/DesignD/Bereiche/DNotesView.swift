#if ATLAS_BETA
import SwiftUI

/// Notizen (D8): Notizen eines Bereichs, umschaltbar auf alle Bereiche, darunter Tags zum Eingrenzen. Notizen ohne
/// oder mit unbekanntem Bereich stehen unverändert unter „Alle Bereiche“ (nicht umgedeutet). Tippen öffnet die Notiz,
/// Wischen löscht (Papierkorb), langes Drücken ordnet einen Bereich zu. Neue Notiz über das Notizblatt (D7).
struct DNotesView: View {
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav
    /// Bereich, aus dem die Seite geöffnet wurde; `nil` = alle.
    let area: PaperArea?
    @State private var selected: PaperArea?
    @State private var tag: String?
    @State private var query = ""
    @State private var started = false

    var body: some View {
        let inArea = notes.notes.filter { selected == nil || PaperArea(note: $0) == selected }
        let tags = tagCounts(inArea)
        let shown = inArea.filter { note in (tag.map { note.tags.contains($0) } ?? true) && note.matches(query) }
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    searchField
                    ScrollView(.horizontal) { areaChips }.scrollIndicators(.hidden)
                    if !tags.isEmpty {
                        ScrollView(.horizontal) { tagChips(tags) }.scrollIndicators(.hidden)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            Section {
                if shown.isEmpty {
                    Text(notes.notes.isEmpty ? "Keine Notizen" : "Keine passenden Notizen")
                        .foregroundStyle(Paper.secondary).paperRow()
                }
                ForEach(shown) { note in
                    NavigationLink(value: DRoute.note(note.id)) { DNoteRow(note: note) }
                        .paperRow()
                        .swipeActions {
                            Button("Löschen", systemImage: "trash", role: .destructive) { notes.delete(note.id) }
                        }
                        .contextMenu { AreaMenu(note: note) }
                }
            }
            if !notes.trash.isEmpty {
                Section {
                    NavigationLink(value: DRoute.trash) {
                        LabeledContent("Zuletzt gelöscht", value: "\(notes.trash.count)")
                    }
                    .paperRow()
                }
            }
        }
        .paperList()
        .refreshable { await notes.sync.syncNow() }
        .navigationTitle("Notizen")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Neue Notiz", systemImage: "square.and.pencil") { nav.present(.note(selected ?? area)) }
            }
        }
        .onAppear {
            guard !started else { return }
            selected = area
            started = true
        }
        .onChange(of: selected) { tag = nil }
    }

    /// Suche innerhalb des gewählten Bereichs (Text oder `#Tag`, wie die bisherige Notizliste).
    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Paper.secondary).accessibilityHidden(true)
            TextField("Text oder #Tag suchen", text: $query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Paper.outline).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Suche leeren")
            }
        }
        .padding(.leading, 14).padding(.trailing, query.isEmpty ? 14 : 2)
        .frame(minHeight: 44)
        .background(Paper.card, in: .capsule)
        .padding(.horizontal, 20)
    }

    /// Bereich der Seite (bzw. alle Bereiche mit Notizen) und „Alle Bereiche“ mit Anzahl.
    private var areaChips: some View {
        let candidates = PaperArea.allCases.filter { candidate in
            candidate == area || candidate == selected || notes.notes.contains { PaperArea(note: $0) == candidate }
        }
        return HStack(spacing: 8) {
            ForEach(candidates) { candidate in
                PaperChip(title: candidate.title, detail: "\(notes.notes.filter { PaperArea(note: $0) == candidate }.count)",
                          selected: selected == candidate, selectedFill: candidate.color, selectedText: Paper.onInk) {
                    selected = candidate
                }
            }
            PaperChip(title: "Alle Bereiche", detail: "\(notes.notes.count)", selected: selected == nil) { selected = nil }
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bereich")
    }

    private func tagChips(_ tags: [(tag: String, count: Int)]) -> some View {
        HStack(spacing: 8) {
            PaperChip(title: "Alle", selected: tag == nil) { tag = nil }
            ForEach(tags, id: \.tag) { item in
                PaperChip(title: "#" + item.tag, detail: "\(item.count)", selected: tag == item.tag) {
                    tag = tag == item.tag ? nil : item.tag
                }
            }
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tags")
    }

    /// Tags der angezeigten Notizen, häufigste zuerst.
    private func tagCounts(_ list: [LocalNote]) -> [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for note in list { for tag in Set(note.tags) { counts[tag, default: 0] += 1 } }
        return counts.map { (tag: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag.localizedStandardCompare($1.tag) == .orderedAscending }
    }
}

/// Notiz als Zeile: Titel (bzw. Host eines Links), Tags, Bereich · Vorschau · Datum; Konflikt und Ausstehendes rechts.
struct DNoteRow: View {
    let note: LocalNote

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: note.url != nil ? "link" : "note.text")
                .foregroundStyle(PaperArea(note: note)?.color ?? Paper.secondary)
                .frame(width: 24).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Paper.ink).lineLimit(3)
                if !note.tags.isEmpty {
                    Text(NoteTags.display(note.tags)).font(.footnote).foregroundStyle(Paper.secondary)
                }
                Text(detail).font(.footnote).foregroundStyle(Paper.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if note.conflict != nil {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paper.overdue)
                    .accessibilityLabel("Konflikt")
            } else if note.pending {
                Image(systemName: "arrow.up.circle").foregroundStyle(Paper.outline).font(.footnote)
                    .accessibilityLabel("Noch nicht abgeglichen")
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private var title: String {
        if let url = note.url, let host = URL(string: url)?.host() { return host }
        return note.title.isEmpty ? "Neue Notiz" : note.title
    }

    private var detail: String {
        var parts: [String] = []
        if let area = note.knownArea { parts.append(area.title) }
        if let url = note.url { parts.append(url) } else if let preview = NoteText.preview(note.body) { parts.append(preview) }
        parts.append(NoteDateFormat.short(note.updatedAt))
        if let source = NoteDateFormat.source(note.updatedBy), source != "iPhone", !note.pending { parts.append(source) }
        return parts.joined(separator: " · ")
    }
}
#endif
