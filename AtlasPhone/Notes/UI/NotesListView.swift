import SwiftUI

/// Alle Notizen und Links, bereichsübergreifend; Eingabefeld unten für schnelle Erfassung.
struct NotesListView: View {
    @Environment(NotesModel.self) private var model
    @State private var draft = ""
    @State private var query = ""
    /// Gewählter Bereich; leer = alle Notizen. Bleibt auf diesem Gerät gemerkt.
    @AppStorage("notes.areaFilter") private var filterRaw = ""
    @State private var path: [UUID] = []
    @FocusState private var draftFocused: Bool

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if model.notes.isEmpty {
                    ContentUnavailableView("Keine Notizen", systemImage: "note.text")
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        if shown.isEmpty {
                            Text("Keine passenden Notizen").foregroundStyle(.secondary)
                        }
                        ForEach(shown) { note in
                            NavigationLink(value: note.id) { NoteRowView(note: note) }
                                .swipeActions {
                                    Button("Löschen", systemImage: "trash", role: .destructive) { model.delete(note.id) }
                                }
                                .contextMenu { AreaMenu(note: note) }
                        }
                    } header: {
                        AreaFilterMenu(selection: $filterRaw)
                    }
                }
                if !model.trash.isEmpty {
                    Section {
                        NavigationLink { TrashView() } label: {
                            LabeledContent {
                                Text("\(model.trash.count)")
                            } label: {
                                Label("Zuletzt gelöscht", systemImage: "trash").foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .refreshable { await model.sync.syncNow() }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Notizen")
            .searchable(text: $query, prompt: "Text oder #Tag suchen")
            .navigationDestination(for: UUID.self) { NoteEditorView(id: $0, newArea: filter) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SyncStatusButton() }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Neue Notiz", systemImage: "square.and.pencil") { path.append(UUID()) }
                }
            }
            .safeAreaBar(edge: .bottom) { quickEntry }
        }
    }

    private var filter: NoteArea? { NoteArea(rawValue: filterRaw) }

    /// Neueste zuerst (Reihenfolge aus dem Speicher), auf Wunsch nur ein Bereich.
    private var shown: [LocalNote] {
        return model.notes.filter { (filter == nil || $0.knownArea == filter) && $0.matches(query) }
    }

    private var quickEntry: some View {
        HStack(spacing: 10) {
            TextField("Notiz oder Link", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($draftFocused)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .glassEffect(.regular.interactive(), in: .capsule)
            Button(action: submit) {
                Image(systemName: "arrow.up").font(.body.weight(.semibold)).frame(width: 30, height: 30)
            }
            .buttonStyle(.glassProminent).buttonBorderShape(.circle)
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Sichern")
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.create(text, area: filter)
        draft = ""
    }
}

struct NoteRowView: View {
    let note: LocalNote
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: note.url != nil ? "link" : "note.text")
                .foregroundStyle(.orange).frame(width: 22).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(2)
                if !note.tags.isEmpty { Text(NoteTags.display(note.tags)).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if note.conflict != nil {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    .accessibilityLabel("Konflikt")
            } else if note.pending {
                Image(systemName: "arrow.up.circle").foregroundStyle(.tertiary).font(.footnote)
                    .accessibilityLabel("Noch nicht abgeglichen")
            }
        }
    }

    private var title: String {
        if let url = note.url, let host = URL(string: url)?.host() { return host }
        let t = note.title
        return t.isEmpty ? "Neue Notiz" : t
    }

    private var detail: String {
        var parts: [String] = []
        if let area = note.knownArea { parts.append(area.title) }
        if let url = note.url { parts.append(url) } else if let p = NoteText.preview(note.body) { parts.append(p) }
        parts.append(NoteDateFormat.short(note.updatedAt))
        if let source = NoteDateFormat.source(note.updatedBy), source != "iPhone", !note.pending { parts.append(source) }
        return parts.joined(separator: " · ")
    }
}

/// Abschnittskopf der Liste: zeigt den gewählten Bereich, Tippen wechselt ihn.
struct AreaFilterMenu: View {
    @Binding var selection: String

    var body: some View {
        Menu {
            Picker("Bereich", selection: $selection) {
                Label("Alle", systemImage: "tray.full").tag("")
                ForEach(NoteArea.allCases) { area in
                    Label(area.title, systemImage: area.symbol).tag(area.rawValue)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(NoteArea(rawValue: selection)?.title ?? "Alle")
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
        }
        .accessibilityLabel("Bereich: \(NoteArea(rawValue: selection)?.title ?? "Alle")")
    }
}

/// Bereich zuordnen; ohne Auswahl bleibt die Notiz bereichsübergreifend.
struct AreaMenu: View {
    @Environment(NotesModel.self) private var model
    let note: LocalNote
    var body: some View {
        Picker(selection: Binding(get: { note.knownArea }, set: { model.setArea(note.id, $0) })) {
            Text("Kein Bereich").tag(NoteArea?.none)
            ForEach(NoteArea.allCases) { area in
                Label(area.title, systemImage: area.symbol).tag(Optional(area))
            }
        } label: {
            Label("Bereich", systemImage: "square.grid.2x2")
        }
        .pickerStyle(.menu)
    }
}
