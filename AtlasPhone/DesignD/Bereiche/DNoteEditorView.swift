#if ATLAS_BETA
import SwiftUI

/// Notiz bearbeiten in Papier, Regeln wie `NoteEditorView`: erste Zeile ist der Titel, jeder Tastendruck wird sofort
/// lokal gespeichert, eine geleerte Notiz wird beim Verlassen gelöscht. Tags stehen als `#Tag` im Text; beim Schreiben
/// zeigt die Leiste über der Tastatur Vorschläge wie D7. Neu getippte Tags kommen kurz nach dem Tippen, beim Antippen
/// eines Vorschlags und beim Verlassen ins Tag-Feld (`NoteTextTags.Sync`); Öffnen allein ändert keine Tags. Oben
/// Konfliktleiste (öffnet D16) und Tags, die nur im Tag-Feld stehen (entfernbar); im Menü Bereich, Teilen und Löschen.
struct DNoteEditorView: View {
    @Environment(NotesModel.self) private var model
    @Environment(DNavigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var text = ""
    @State private var loaded = false
    @State private var selection: TextSelection?
    @State private var tagSync: NoteTextTags.Sync?
    @State private var tagCounts: [NoteTextTags.TagCount] = []
    @State private var tagError: String?
    @FocusState private var focused: Bool

    private var note: LocalNote? { model.note(id) }

    var body: some View {
        TextEditor(text: $text, selection: $selection)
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
                    if let note { DNoteFieldTags(note: note, text: text, error: $tagError) }
                }
                .padding(.top, 8).padding(.bottom, 8)
                .background(Paper.card)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if focused { suggestionBar } }
            // Beim Schreiben läge die Leiste über der Tastatur und den Tag-Vorschlägen.
            .dHidesBottomBar()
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
                tagSync = NoteTextTags.Sync(text: text, field: note?.tags ?? [])
                tagCounts = NoteTextTags.counts(in: model.notes)
                loaded = true
                if text.isEmpty { focused = true }
            }
            .onChange(of: text) { _, new in if loaded { model.edit(id, text: new) } }
            .task(id: text) {
                // Tags erst nach einer kurzen Pause übernehmen, damit nicht jeder Zwischenstand (`#t`, `#ti`) kurz ins
                // Tag-Feld gelangt; `Sync` entfernt überholte eigene Zwischenstände ohnehin wieder.
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                commitTags()
            }
            .onChange(of: note?.body) {
                // Änderung von außen (Abgleich, Konfliktauflösung) anzeigen; eigene Eingaben sind bereits gespeichert.
                // Tags aus dem neuen Text gelten als vorhanden, nicht als neu getippt. Der alte Abgleichsstand wird
                // verworfen, damit ein nachlaufender Abgleich die übernommene Fassung nicht ändert.
                if let stored = model.externalBody(id, shown: text) {
                    text = stored
                    tagSync = NoteTextTags.Sync(text: stored, field: model.note(id)?.tags ?? [])
                }
            }
            .onDisappear {
                commitTags()
                model.deleteIfEmpty(id)
            }
    }

    @ViewBuilder private var suggestionBar: some View {
        let bar = DNoteTagSuggestions.bar(text: text, selection: selection, counts: tagCounts)
        if !bar.items.isEmpty {
            VStack(spacing: 0) {
                PaperDivider()
                DTagSuggestionBar(suggestions: bar.items, typing: bar.typing != nil,
                                  area: note.flatMap { PaperArea(note: $0) } ?? .rosie) { tag in
                    DNoteTagSuggestions.apply(tag, typing: bar.typing, text: &text, selection: &selection)
                    commitTags()
                }
            }
            .background(Paper.quiet.opacity(0.96))
        }
    }

    /// Übernimmt neu getippte Tags ins Tag-Feld. Schlägt das Speichern fehl (z. B. mehr als 50 Tags), bleibt der alte
    /// Abgleichsstand, damit der nächste Versuch dieselben Tags erneut übernimmt.
    private func commitTags() {
        guard loaded, var sync = tagSync, let note = model.note(id), !note.isDeleted else { return }
        guard let tags = sync.update(text: text, field: note.tags) else { tagSync = sync; return }
        if model.setTags(id, tags) {
            tagSync = sync
            tagError = nil
            tagCounts = NoteTextTags.counts(in: model.notes)
        } else {
            tagError = model.loadError ?? "Tags konnten nicht gespeichert werden."
        }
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

/// Tags, die nur im Tag-Feld stehen (nicht als `#Tag` im Text, z. B. vom Mac oder aus älteren Fassungen): bleiben
/// erhalten und lassen sich hier einzeln entfernen. Tags im Text werden im Text geändert.
struct DNoteFieldTags: View {
    @Environment(NotesModel.self) private var model
    let note: LocalNote
    let text: String
    @Binding var error: String?

    var body: some View {
        let inText = Set(NoteTextTags.tags(in: text).map { $0.lowercased() })
        let fieldOnly = note.tags.filter { !inText.contains($0.lowercased()) }
        if !fieldOnly.isEmpty || error != nil {
            VStack(alignment: .leading, spacing: 6) {
                if !fieldOnly.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(fieldOnly, id: \.self) { tag in
                                Button { remove(tag) } label: {
                                    HStack(spacing: 6) {
                                        Text("#" + tag).font(.subheadline)
                                        Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(Paper.secondary)
                                    }
                                    .foregroundStyle(Paper.ink)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(Paper.surface, in: .capsule)
                                    .contentShape(.capsule)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Tag \(tag) entfernen")
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .scrollIndicators(.hidden)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Paper.overdue).padding(.horizontal, 16)
                }
            }
        }
    }

    private func remove(_ tag: String) {
        let saved = model.setTags(note.id, note.tags.filter { $0 != tag })
        error = saved ? nil : (model.loadError ?? "Tags konnten nicht gespeichert werden.")
    }
}
#endif
