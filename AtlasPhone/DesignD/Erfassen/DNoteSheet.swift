#if ATLAS_BETA
import SwiftUI

/// Notiz oder Link schreiben (D7): ruhige Schreibfläche, darüber der Tastatur „Sichern“ und die Bereichswahl, darüber
/// die Tag-Vorschläge. Neue Notizen haben immer einen Bereich (Entscheidung 10): vorbelegt aus dem Kontext, sonst der
/// zuletzt gewählte, sonst der erste Bereich aus Heute. Tags vorerst wie bisher als eigene Liste (`NotesModel.setTags`);
/// `#Tag` im Text folgt mit Scheibe 6 und füllt dann dieselbe Vorschlagsleiste.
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
    @State private var tags: [String] = []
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
            TextEditor(text: $text)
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
        .onAppear { focused = true }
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
            let suggestions = DNoteTagSuggestions.existing(in: notes.notes, selected: tags)
            if !suggestions.isEmpty {
                PaperDivider()
                DTagSuggestionBar(suggestions: suggestions, area: chosenArea) { toggle($0) }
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
            ForEach(PaperArea.allCases) { candidate in
                PaperChip(title: candidate.title, selected: candidate == chosenArea, selectedFill: candidate.color,
                          selectedText: Paper.onInk) { area = candidate }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bereich")
    }

    private func toggle(_ tag: String) {
        if let index = tags.firstIndex(of: tag) { tags.remove(at: index) } else { tags.append(tag) }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        let target = chosenArea
        let cleanTags = NoteTags.normalized(tags)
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

/// Vorschläge für Tags einer Notiz. Bis Scheibe 6: vorhandene Tags mit Anzahl, gewählte zuerst, dann nach Häufigkeit.
/// Scheibe 6 ergänzt das Filtern nach dem gerade getippten `#Tag` und den neuen Tag als letzten Vorschlag (`isNew`).
enum DNoteTagSuggestions {
    struct Suggestion: Identifiable, Equatable {
        let tag: String
        /// Anzahl der Notizen mit diesem Tag; `nil` für einen neuen Tag.
        let count: Int?
        var selected = false
        var isNew: Bool { count == nil }
        var id: String { tag }
    }

    static func existing(in notes: [LocalNote], selected: [String]) -> [Suggestion] {
        var counts: [String: Int] = [:]
        for note in notes { for tag in Set(note.tags) { counts[tag, default: 0] += 1 } }
        let chosen = selected.map { Suggestion(tag: $0, count: counts[$0] ?? 0, selected: true) }
        let others = counts.filter { !selected.contains($0.key) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { Suggestion(tag: $0.key, count: $0.value) }
        return chosen + others
    }
}

/// Waagrechte Leiste mit Tag-Chips (D7): gewählt in Bereichsfarbe, sonst neutral; Tippen setzt bzw. entfernt den Tag.
struct DTagSuggestionBar: View {
    let suggestions: [DNoteTagSuggestions.Suggestion]
    let area: PaperArea
    let tap: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(suggestions) { suggestion in
                    PaperChip(title: "#" + suggestion.tag, detail: suggestion.count.map(String.init),
                              selected: suggestion.selected, selectedFill: area.color, selectedText: Paper.onInk) {
                        tap(suggestion.tag)
                    }
                    .accessibilityLabel(suggestion.selected ? "Tag \(suggestion.tag) entfernen" : "Tag \(suggestion.tag) setzen")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .accessibilityLabel("Tag-Vorschläge")
    }
}
#endif
