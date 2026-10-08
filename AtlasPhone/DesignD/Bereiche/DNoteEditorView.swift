#if ATLAS_BETA
import SwiftUI

/// Notiz bearbeiten in Papier, Regeln wie `NoteEditorView`: erste Zeile ist der Titel, jeder Tastendruck wird sofort
/// lokal gespeichert, eine geleerte Notiz wird beim Verlassen gelöscht. Oben Konfliktleiste (öffnet D16) und Tags
/// (setzen, entfernen, vorhandene als Vorschläge); im Menü Bereich, Teilen und Löschen.
struct DNoteEditorView: View {
    @Environment(NotesModel.self) private var model
    @Environment(DNavigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var text = ""
    @State private var loaded = false
    @FocusState private var focused: Bool

    private var note: LocalNote? { model.note(id) }

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .foregroundStyle(Paper.ink)
            .focused($focused)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .background(Paper.card)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 8) {
                    if let conflict = note?.conflict { conflictBar(conflict) }
                    if note != nil { DNoteTagsEditor(id: id) }
                }
                .padding(.top, 8).padding(.bottom, 8)
                .background(Paper.card)
            }
            .tint(Paper.ink)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if let note {
                        Text([note.knownArea?.title, NoteDateFormat.short(note.updatedAt)].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Paper.secondary)
                    }
                }
                if let url = note?.url.flatMap(URL.init(string:)) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: url) { Image(systemName: "safari") }.accessibilityLabel("Link öffnen")
                    }
                }
                if focused {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fertig", systemImage: "checkmark") { focused = false }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let note {
                            AreaMenu(note: note)
                            ShareLink(item: note.sharedText)
                        }
                        Button("Löschen", systemImage: "trash", role: .destructive) {
                            model.delete(id)
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "ellipsis").accessibilityLabel("Mehr")
                    }
                }
            }
            .onAppear {
                guard !loaded else { return }
                text = note?.body ?? ""
                loaded = true
                if text.isEmpty { focused = true }
            }
            .onChange(of: text) { _, new in if loaded { model.edit(id, text: new) } }
            .onChange(of: note?.body) {
                // Änderung von außen (Abgleich, Konfliktauflösung) anzeigen; eigene Eingaben sind bereits gespeichert.
                if let stored = model.externalBody(id, shown: text) { text = stored }
            }
            .onDisappear { model.deleteIfEmpty(id) }
    }

    private func conflictBar(_ conflict: ServerNote) -> some View {
        Button { nav.present(.conflict(id)) } label: {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paper.overdue)
                VStack(alignment: .leading, spacing: 1) {
                    Text(NoteDateFormat.conflictTitle(conflict)).font(.subheadline.weight(.semibold)).foregroundStyle(Paper.ink)
                    Text("Fassungen vergleichen").font(.footnote).foregroundStyle(Paper.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Paper.arrow)
            }
            .padding(12)
            .frame(minHeight: 44)
            .background(Paper.quiet, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Paper.overdue.opacity(0.4)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }
}

/// Tags einer Notiz in Papier: gesetzte Tags (Tippen entfernt), vorhandene Tags anderer Notizen als Vorschläge
/// (Tippen setzt), Feld für einen neuen Tag. Jede Änderung einzeln über `NotesModel.setTags` wie `NoteTagsEditor`.
struct DNoteTagsEditor: View {
    @Environment(NotesModel.self) private var model
    let id: UUID
    @State private var draft = ""
    @State private var error: String?
    /// Vorschläge nur beim Öffnen und bei Änderung der eigenen Tags neu bestimmen, nicht bei jedem Tastendruck
    /// (jede Eingabe aktualisiert `model.notes`).
    @State private var suggestions: [DNoteTagSuggestions.Suggestion] = []
    private static let suggestionLimit = 20

    private var tags: [String] { model.note(id)?.tags ?? [] }
    private var area: PaperArea? { model.note(id).flatMap { PaperArea(note: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !suggestions.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { suggestion in
                            PaperChip(title: "#" + suggestion.tag, detail: suggestion.selected ? nil : suggestion.count.map(String.init),
                                      selected: suggestion.selected, selectedFill: area?.color ?? Paper.ink, selectedText: Paper.onInk) {
                                toggle(suggestion.tag)
                            }
                            .accessibilityLabel(suggestion.selected ? "Tag \(suggestion.tag) entfernen" : "Tag \(suggestion.tag) setzen")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
            }
            HStack(spacing: 8) {
                TextField("Tag hinzufügen", text: $draft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(add)
                    .frame(minHeight: 44)
                Button("Hinzufügen", systemImage: "plus", action: add)
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 16)
            if let error {
                Text(error).font(.footnote).foregroundStyle(Paper.overdue).padding(.horizontal, 16)
            }
        }
        .font(.callout)
        .onChange(of: tags, initial: true) { _, current in
            let all = DNoteTagSuggestions.existing(in: model.notes, selected: current)
            // Gesetzte Tags immer zeigen, weitere nur die häufigsten.
            suggestions = all.filter(\.selected) + all.filter { !$0.selected }.prefix(Self.suggestionLimit)
        }
    }

    private func toggle(_ tag: String) {
        change(tags.contains(tag) ? tags.filter { $0 != tag } : tags + [tag])
    }

    private func add() {
        let tag = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { return }
        if change(tags + [tag]) { draft = "" }
    }

    @discardableResult private func change(_ tags: [String]) -> Bool {
        let saved = model.setTags(id, tags)
        error = saved ? nil : (model.loadError ?? "Tags konnten nicht gespeichert werden.")
        return saved
    }
}
#endif
