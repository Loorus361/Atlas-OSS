#if ATLAS_BETA
import SwiftUI

/// Gegenüberstellung und Zusammenführen einer Notiz im selben Papier-Blatt.
struct DConflictView: View {
    let noteID: UUID
    @Environment(NotesModel.self) private var notes
    @Environment(\.dismiss) private var dismiss
    @State private var merging = false
    @State private var mergedText = ""
    @State private var resolutionError: String?

    var body: some View {
        Group {
            if let note = notes.note(noteID), let other = note.conflict {
                PaperSheet(kicker: note.knownArea.map { "\($0.title) · Notiz" } ?? "Notiz",
                           title: merging ? "Zusammenführen" : "Zwei Fassungen") {
                    if merging {
                        Button {
                            merging = false
                        } label: {
                            Label("Zurück", systemImage: "chevron.left")
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        TextEditor(text: $mergedText)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 280)
                            .padding(12)
                            .background(Paper.card, in: .rect(cornerRadius: 22))
                            .accessibilityLabel("Zusammengeführter Notiztext")
                    } else {
                        DConflictVersionCard(
                            heading: "iPhone · \(NoteDateFormat.short(note.updatedAt))",
                            text: note.isDeleted ? nil : note.body,
                            tags: note.tags,
                            actionTitle: "Diese behalten"
                        ) { finish(.keepMine) }
                        DConflictVersionCard(
                            heading: "\(NoteDateFormat.source(other.updatedBy) ?? "Anderes Gerät") · \(NoteDateFormat.short(other.updatedAt))",
                            text: other.deletedAt != nil ? nil : other.body,
                            tags: other.tags,
                            actionTitle: other.deletedAt != nil ? "Löschung übernehmen" : "Diese übernehmen"
                        ) { finish(.takeTheirs) }
                        if !note.isDeleted && other.deletedAt == nil {
                            PaperGroup {
                                DConflictAction(title: "Beide als eigene Notizen behalten") {
                                    finish(.keepBoth(newID: UUID()))
                                }
                                PaperDivider().padding(.leading, 16)
                                DConflictAction(title: "Zusammenführen …") {
                                    mergedText = note.body + "\n\n" + other.body
                                    merging = true
                                }
                            }
                        }
                    }
                    if let resolutionError { PaperFootnote(resolutionError, warning: true) }
                } bottom: {
                    if merging {
                        PaperPrimaryButton(title: "Sichern") { finish(.merged(mergedText)) }
                    }
                }
            } else {
                PaperSheet(kicker: "Notiz", title: "Kein Konflikt") {
                    PaperFootnote("Für diese Notiz liegt kein offener Konflikt vor.")
                } bottom: {
                    EmptyView()
                }
            }
        }
        .presentationDetents([.large])
        .tint(Paper.ink)
    }

    private func finish(_ resolution: NoteMerge.Resolution) {
        if notes.resolve(noteID, resolution) {
            dismiss()
        } else {
            resolutionError = notes.loadError ?? "Konflikt konnte nicht aufgelöst werden."
        }
    }
}

/// Vollständiger Inhalt einer Fassung mit Tags und eigener Übernahmehandlung.
private struct DConflictVersionCard: View {
    let heading: String
    let text: String?
    let tags: [String]
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        PaperGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text(heading).font(.headline).monospacedDigit()
                    .accessibilityAddTraits(.isHeader)
                if let text {
                    Text(text.isEmpty ? " " : text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Label("Gelöscht", systemImage: "trash").foregroundStyle(Paper.secondary)
                }
                Text(tags.isEmpty ? "Keine Tags" : NoteTags.display(tags))
                    .font(.caption).foregroundStyle(Paper.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            PaperDivider().padding(.leading, 16)
            DConflictAction(title: actionTitle, destructive: text == nil, action: action)
        }
    }
}

/// Umbrechender Knopf mit ausreichend großer Tippfläche innerhalb einer Karte.
private struct DConflictAction: View {
    let title: String
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.body.weight(.semibold))
                .foregroundStyle(destructive ? Paper.overdue : Paper.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 4)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
#endif
