import SwiftUI

/// Notiz oder Link schreiben (D7): ruhige Schreibfläche, darüber der Tastatur „Sichern“ und die Bereichswahl, darüber
/// die Tag-Vorschläge. Neue Notizen haben immer einen Bereich (Entscheidung 10): vorbelegt aus dem Kontext, sonst der
/// zuletzt gewählte, sonst der erste Bereich aus Heute. Tags stehen als `#Tag` im Text (`NoteTextTags`): Beim Tippen
/// eines `#…` zeigt die Leiste passende vorhandene Tags mit Anzahl, den neuen Tag zuletzt; Antippen vervollständigt im
/// Text. Beim Sichern kommen die Tags aus dem Text ins Tag-Feld (`NotesModel.setTags`).
///
/// Die Leisten hängen als `safeAreaInset` unten statt als Tastatur-Werkzeugleiste: Sie stehen so über der Tastatur,
/// bleiben aber auch ohne Tastatur erreichbar, und zwei Zeilen passen nicht in die einzeilige Tastaturleiste.
struct DNoteSheet: View {
    static let lastAreaKey = "d.note.lastArea"

    @Environment(NotesModel.self) private var notes
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DNoteSheet.lastAreaKey) private var lastArea = ""
    @AppStorage(DAreaOrder.storageKey) private var orderRaw = DAreaOrder.defaultValue
    let context: PaperArea?
    @State private var text = ""
    @State private var area: PaperArea?
    @State private var selection: TextSelection?
    /// Vorhandene Tags mit Anzahl, einmal beim Öffnen bestimmt (nicht je Tastendruck).
    @State private var tagCounts: [NoteTextTags.TagCount] = []
    @State private var opened = Date.now
    /// Bereits angelegte Notiz, falls nur das Setzen der Tags fehlschlug: Erneutes Sichern legt keine zweite an.
    @State private var createdID: UUID?
    @State private var error: String?
    @FocusState private var focused: Bool

    init(area: PaperArea?) { context = area }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var chosenArea: PaperArea { area ?? context ?? PaperArea(rawValue: lastArea) ?? DAreaOrder.decode(orderRaw)[0] }

    var body: some View {
        VStack(spacing: 0) {
            header
            TextEditor(text: $text, selection: $selection)
                .font(.body)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Notiz oder Link").foregroundStyle(Paper.secondary)
                            .padding(.horizontal, 25).padding(.top, 8)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Notiz")
        }
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .background(Paper.card)
        .safeAreaInset(edge: .bottom, spacing: 0) { bars }
        .presentationBackground(Paper.card)
        .presentationDragIndicator(.visible)
        .presentationDetents([.large])
        .onAppear {
            focused = true
            tagCounts = NoteTextTags.counts(in: notes.notes)
        }
        .alert("Nicht gesichert", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            PaperCloseButton(label: "Verwerfen", fill: Paper.background) { dismiss() }
            Text("Heute · \(opened.formatted(date: .omitted, time: .shortened))")
                .font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary).monospacedDigit()
                .frame(maxWidth: .infinity)
            // Platzhalter in Knopfbreite, damit die Zeitangabe mittig steht.
            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
    }

    // MARK: Leisten über der Tastatur

    private var bars: some View {
        VStack(spacing: 0) {
            let bar = DNoteTagSuggestions.bar(text: text, selection: selection, counts: tagCounts)
            if !bar.items.isEmpty {
                PaperDivider()
                DTagSuggestionBar(suggestions: bar.items, typing: bar.typing != nil, area: chosenArea) { tag in
                    DNoteTagSuggestions.apply(tag, typing: bar.typing, text: &text, selection: &selection)
                }
            }
            PaperDivider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    saveButton
                    Spacer(minLength: 8)
                    areaChips
                }
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal) { areaChips }.scrollIndicators(.hidden)
                    saveButton
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .background(Paper.quiet.opacity(0.96))
    }

    private var saveButton: some View {
        Button(action: save) {
            Text("Sichern").font(.body.weight(.semibold)).foregroundStyle(Paper.onInk)
                .padding(.horizontal, 20).frame(minHeight: 44)
                .background(Paper.ink.opacity(trimmed.isEmpty ? 0.35 : 1), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(trimmed.isEmpty)
    }

    private var areaChips: some View {
        HStack(spacing: 6) {
            // Nur Bereiche, die Notizen kennen (Gesundheit noch nicht, #82).
            ForEach(PaperArea.allCases.filter { $0.noteArea != nil }) { candidate in
                PaperChip(title: candidate.title, selected: candidate == chosenArea, selectedFill: candidate.color,
                          selectedText: Paper.onInk) { area = candidate }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bereich")
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        let target = chosenArea
        let cleanTags = NoteTextTags.tags(in: trimmed)
        do { try NoteTags.validate(cleanTags) } catch { self.error = error.localizedDescription; return }
        let id: UUID
        if let createdID {
            id = createdID
            notes.edit(id, text: trimmed)
            notes.setArea(id, target.noteArea)
        } else {
            guard let created = notes.create(trimmed, area: target.noteArea) else {
                error = "Die Notiz konnte nicht gespeichert werden."
                return
            }
            id = created
            createdID = created
        }
        lastArea = target.rawValue
        if !cleanTags.isEmpty, !notes.setTags(id, cleanTags) {
            error = "Die Notiz ist gespeichert, die Tags nicht: \(notes.loadError ?? "unbekannter Fehler")"
            return
        }
        dismiss()
    }
}

/// Vorschläge für Tags einer Notiz (D7). Beim Tippen eines `#…`: passende vorhandene Tags, häufigste zuerst, der neue
/// Tag zuletzt; sonst die häufigsten vorhandenen Tags, die noch nicht im Text stehen (Antippen fügt sie ein).
@MainActor
enum DNoteTagSuggestions {
    struct Suggestion: Identifiable, Equatable {
        let tag: String
        /// Anzahl der Notizen mit diesem Tag; `nil` für einen neuen Tag.
        let count: Int?
        var selected = false
        var isNew: Bool { count == nil }
        var id: String { tag }
    }

    private static let limit = 20

    /// Vorhandene Tags mit Anzahl, gewählte zuerst, dann nach Häufigkeit (Suche D6).
    static func existing(in notes: [LocalNote], selected: [String]) -> [Suggestion] {
        let counts = NoteTextTags.counts(in: notes)
        let keys = Set(selected.map { $0.lowercased() })
        let chosen = selected.map { tag in
            Suggestion(tag: tag, count: counts.first { $0.tag.lowercased() == tag.lowercased() }?.count ?? 0, selected: true)
        }
        return chosen + counts.filter { !keys.contains($0.tag.lowercased()) }.map { Suggestion(tag: $0.tag, count: $0.count) }
    }

    /// Schreibmarke als Zeichenposition; `nil` ohne Schreibmarke oder bei markiertem Text.
    static func cursor(_ selection: TextSelection?, in text: String) -> Int? {
        guard let selection, case .selection(let range) = selection.indices, range.isEmpty,
              range.lowerBound >= text.startIndex, range.lowerBound <= text.endIndex else { return nil }
        return text.distance(from: text.startIndex, to: range.lowerBound)
    }

    /// Nur Tags, die sich als `#Tag` schreiben lassen; andere Feld-Tags (z. B. „Tier Arzt“, „2026“ vom Mac) würden als
    /// Text einen anderen oder keinen Tag ergeben und erscheinen hier nicht.
    static func bar(text: String, selection: TextSelection?, counts allCounts: [NoteTextTags.TagCount])
        -> (typing: NoteTextTags.Typing?, items: [Suggestion]) {
        let counts = allCounts.filter { NoteTextTags.isValid($0.tag) }
        if let cursor = cursor(selection, in: text), let typing = NoteTextTags.typing(in: text, cursor: cursor) {
            let found = NoteTextTags.suggestions(for: typing.prefix, in: counts, limit: limit)
            let items = found.existing.map { Suggestion(tag: $0.tag, count: $0.count) }
                + (found.new.map { [Suggestion(tag: $0, count: nil)] } ?? [])
            return (typing, items)
        }
        let used = Set(NoteTextTags.tags(in: text).map { $0.lowercased() })
        let items = counts.filter { !used.contains($0.tag.lowercased()) }.prefix(limit)
            .map { Suggestion(tag: $0.tag, count: $0.count) }
        return (nil, Array(items))
    }

    /// Vervollständigt den getippten Tag bzw. fügt den Tag an der Schreibmarke (sonst am Ende) ein.
    static func apply(_ tag: String, typing: NoteTextTags.Typing?, text: inout String, selection: inout TextSelection?) {
        let result = if let typing {
            NoteTextTags.complete(text, typing: typing, with: tag)
        } else {
            NoteTextTags.insert(tag, into: text, at: cursor(selection, in: text) ?? text.count)
        }
        text = result.text
        selection = TextSelection(insertionPoint: text.index(text.startIndex, offsetBy: min(result.cursor, text.count)))
    }
}

/// Waagrechte Leiste mit Tag-Vorschlägen über der Tastatur (D7). Beim Tippen: bester Treffer in Bereichsfarbe, weitere
/// im hellen Bereichston, der neue Tag neutral mit Plus; sonst neutrale Chips mit Anzahl.
struct DTagSuggestionBar: View {
    let suggestions: [DNoteTagSuggestions.Suggestion]
    let typing: Bool
    let area: PaperArea
    let tap: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                    chip(suggestion, primary: typing && index == 0 && !suggestion.isNew)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .accessibilityLabel("Tag-Vorschläge")
    }

    private func chip(_ suggestion: DNoteTagSuggestions.Suggestion, primary: Bool) -> some View {
        let fill: Color = primary ? area.color : (typing && !suggestion.isNew ? area.light : Paper.surface)
        let ink: Color = primary ? Paper.onInk : (typing && !suggestion.isNew ? area.dark : Paper.ink)
        return Button { tap(suggestion.tag) } label: {
            HStack(spacing: 6) {
                if suggestion.isNew { Image(systemName: "plus").font(.caption.weight(.bold)) }
                Text("#" + suggestion.tag).font(.subheadline.weight(typing && !suggestion.isNew ? .semibold : .regular))
                if let count = suggestion.count { Text("\(count)").font(.subheadline).monospacedDigit().opacity(0.8) }
            }
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(fill, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(suggestion.isNew ? "Neuer Tag \(suggestion.tag)"
            : "Tag \(suggestion.tag), \(suggestion.count ?? 0) Notizen")
    }
}
