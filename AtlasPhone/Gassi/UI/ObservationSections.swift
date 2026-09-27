import SwiftUI

/// Beobachtungen einer Runde. Jede Änderung wird sofort gespeichert; nicht erfasst bleibt leer (nie 0 oder „OK“).
struct ObservationSections: View {
    @Environment(GassiModel.self) private var gassi
    let walk: GassiWalk
    @State private var notes = ""
    /// Zuletzt gespeicherter bzw. übernommener Notiztext; unterscheidet eigene Speicherungen von fremden Änderungen.
    @State private var savedNotes = ""
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        Section("Beobachtungen") {
            ScoreRow(title: "Lahmheit", value: binding(\.lameness))
            ScoreRow(title: "Motivation", value: binding(\.motivation))
        }
        Section("Stationen") {
            CheckpointRow(title: "Fahrstuhl", value: binding(\.elevator))
            CheckpointRow(title: "Flur", value: binding(\.hallway))
            CheckpointRow(title: "Hof", value: binding(\.courtyard))
        }
        Section {
            YesNoRow(title: "Futter vor Gassi", value: binding(\.foodBefore))
            YesNoRow(title: "mit Izzy", value: binding(\.withIzzy))
            YesNoRow(title: "mit anderem Hund", value: flagBinding(.withOtherDog))
        }
        Section("Notiz") {
            TextField("Notiz", text: $notes, axis: .vertical)
                .lineLimit(2...8)
                .onAppear { notes = walk.notes; savedNotes = walk.notes }
                // Erst nach einer kurzen Tipppause speichern, nicht bei jedem Buchstaben (sonst stockt die Tastatur).
                .onChange(of: notes) { _, text in
                    saveTask?.cancel()
                    guard text != savedNotes else { return }
                    saveTask = Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        if !Task.isCancelled { saveNotes(text) }
                    }
                }
                .onDisappear { saveTask?.cancel(); if notes != savedNotes { saveNotes(notes) } }
                // Fremde Änderung (Abgleich): ohne offenen Entwurf übernehmen. Mit Entwurf bleibt der Entwurf stehen und
                // wird gleich gespeichert (Last-Write-Wins wie im übrigen Abgleich); nichts Getipptes geht verloren.
                .onChange(of: walk.notes) { _, stored in
                    guard stored != savedNotes else { return }
                    let hasDraft = notes != savedNotes
                    savedNotes = stored
                    if !hasDraft { notes = stored }
                }
        }
    }

    /// Gilt erst nach erfolgreichem Schreiben als gespeichert; sonst versucht es das Schließen erneut.
    private func saveNotes(_ text: String) {
        if gassi.update(walk.id, { $0.notes = text }) { savedNotes = text }
    }

    private func binding<T: Equatable>(_ path: WritableKeyPath<GassiWalk, T>) -> Binding<T> {
        Binding(get: { walk[keyPath: path] }, set: { value in
            guard value != walk[keyPath: path] else { return }
            gassi.update(walk.id) { $0[keyPath: path] = value }
        })
    }

    /// Merkmal in `extra`: Tippen auf die Auswahl lässt es wieder offen (unbekannt).
    private func flagBinding(_ flag: GassiWalkFlag) -> Binding<Bool?> {
        Binding(get: { walk.flag(flag) }, set: { value in
            guard value != walk.flag(flag) else { return }
            gassi.update(walk.id) { try $0.setFlag(flag, to: value) }
        })
    }
}

/// Bewertung 1–7 in halben Schritten wie in Rosie Gassi; historische Zwischenwerte bleiben ungerundet stehen,
/// bis der Regler bewegt wird.
private struct ScoreRow: View {
    let title: String
    @Binding var value: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                if value != nil {
                    Text(GassiText.score(value)).monospacedDigit().foregroundStyle(.tint)
                    Button { value = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) offen lassen")
                } else {
                    Button("Bewerten") { value = 4 }.buttonStyle(.bordered).controlSize(.small)
                }
            }
            if let current = value {
                HStack(spacing: 8) {
                    step(current, by: -0.5, symbol: "minus", label: "\(title) verringern")
                    Slider(value: Binding(get: { current }, set: { value = ($0 * 2).rounded() / 2 }), in: 1...7, step: 0.5)
                        .accessibilityLabel(title)
                        .accessibilityValue(GassiText.score(current))
                    step(current, by: 0.5, symbol: "plus", label: "\(title) erhöhen")
                }
            }
        }
    }
}

extension ScoreRow {
    /// Halber Schritt; ein historischer Zwischenwert rastet dabei auf die nächste halbe Stufe ein.
    fileprivate func step(_ current: Double, by delta: Double, symbol: String, label: String) -> some View {
        let next = min(7, max(1, ((current + delta) * 2).rounded() / 2))
        return Button { value = next } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 32, height: 32).contentShape(.rect)
        }
        .buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.small)
        .disabled(next == current)
        .accessibilityLabel(label)
    }
}

/// Station mit OK / Zögerlich / Schlecht; erneutes Tippen auf die Auswahl lässt sie offen.
private struct CheckpointRow: View {
    let title: String
    @Binding var value: GassiCheckpoint?

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Choice(options: GassiCheckpoint.allCases, label: \.displayName, value: $value)
                .frame(maxWidth: 240)
        }
    }
}

private struct YesNoRow: View {
    let title: String
    @Binding var value: Bool?

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Choice(options: [true, false], label: { $0 ? "Ja" : "Nein" }, value: $value)
                .frame(maxWidth: 140)
        }
    }
}

/// Kompakte Auswahl ohne vorbelegten Wert. Tippen auf die gewählte Option hebt die Auswahl auf.
private struct Choice<Option: Hashable>: View {
    let options: [Option]
    let label: (Option) -> String
    @Binding var value: Option?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let selected = value == option
                Button { value = selected ? nil : option } label: {
                    Text(label(option))
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                        .background(selected ? Color(uiColor: .systemBackground) : .clear, in: .rect(cornerRadius: 7))
                        .shadow(color: .black.opacity(selected ? 0.08 : 0), radius: 1, y: 1)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 9))
        .sensoryFeedback(.selection, trigger: value)
    }
}
