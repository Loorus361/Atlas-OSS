import SwiftUI

struct DemoDetailSheet: View {
    let selection: DemoSheet
    let session: DemoSession
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var note = ""
    @State private var amount = 270

    private var defaultTitle: String {
        switch selection.kind {
        case .food: "Abendportion"
        case .walk: "Abendrunde"
        case .vet: "Tierarztrechnung (Entwurf)"
        case .insurance: "Einreichung (Entwurf)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                KindIcon(kind: selection.kind, size: 44)
                VStack(alignment: .leading, spacing: 5) {
                    Text(selection == .history ? "Heutiger Verlauf" : selection.isNew ? "\(selection.kind.rawValue) festhalten" : selection.kind.rawValue)
                        .font(.system(size: 24, weight: .semibold))
                    Text("Rosie · Beispieldaten").font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
                Spacer()
                Button("Schließen", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }
            Divider()
            if selection.isNew {
                entryForm
            } else if selection == .history {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(session.events) { event in
                            HStack(spacing: 12) {
                                KindIcon(kind: event.kind)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.title).font(.system(size: 13, weight: .medium))
                                    Text("\(event.time) · \(event.subtitle)").font(.system(size: 11)).foregroundStyle(Palette.muted)
                                }
                                Spacer()
                            }
                        }
                    }
                }
            } else {
                details
            }
            Spacer(minLength: 4)
            Text("Designprototyp · Keine echten Rosie-Daten. Eingaben bleiben nur für diese App-Sitzung erhalten.")
                .font(.system(size: 11)).foregroundStyle(Palette.muted).lineSpacing(4)
            HStack {
                Spacer()
                if selection.isNew {
                    Button("Abbrechen") { dismiss() }.buttonStyle(.bordered)
                    Button("Beispieleintrag hinzufügen") {
                        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        session.add(kind: selection.kind, title: cleaned.isEmpty ? defaultTitle : cleaned, note: note, amount: amount)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled((selection.kind == .food || selection.kind == .walk) && !(1...2000).contains(amount))
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Fertig") { dismiss() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(30).frame(width: 540, height: 540)
        .tint(selection.kind.color)
        .onAppear { if selection.kind == .walk { amount = 20 } }
    }

    private var entryForm: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Probiere den Eingabeablauf aus.").font(.system(size: 15, weight: .medium))
            LabeledContent("Bezeichnung") {
                TextField(defaultTitle, text: $title).textFieldStyle(.roundedBorder)
            }
            if selection.kind == .food || selection.kind == .walk {
                LabeledContent(selection.kind == .food ? "Energie (kcal)" : "Dauer (Minuten)") {
                    TextField("Menge", value: $amount, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 100)
                }
            } else {
                Text("Hier entsteht zunächst ein Beispielentwurf im Verlauf. Beträge und Verknüpfungen stimmen wir im nächsten Schritt ab.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted).lineSpacing(4)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("Notiz (optional)").font(.system(size: 12))
                TextField("Was möchtest du festhalten?", text: $note, axis: .vertical)
                    .lineLimit(3...5).textFieldStyle(.roundedBorder)
            }
        }
    }

    @ViewBuilder private var details: some View {
        switch selection.kind {
        case .food:
            VStack(alignment: .leading, spacing: 22) {
                FoodProgress(consumed: session.foodEnergy, target: session.targetEnergy)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(session.events) { event in
                            if event.kind == .food {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(event.title) · \(event.time)").font(.system(size: 13, weight: .medium))
                                    Text(event.subtitle).font(.system(size: 11)).foregroundStyle(Palette.muted)
                                }
                            }
                        }
                    }
                }.frame(maxHeight: 130)
                Text("Beispielplan: Für die Abendportion sind ursprünglich 270 kcal vorgesehen. Die Angaben dienen ausschließlich dem Layoutvergleich.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted).lineSpacing(5)
            }
        case .walk:
            VStack(alignment: .leading, spacing: 14) {
                detailLine("Heute", "\(session.walkCount) Runden · \(session.walkMinutes) Minuten")
                DemoRoute().frame(height: 120)
                Text("Letzte Beispielrunde · schematische Route").font(.system(size: 10)).foregroundStyle(Palette.muted)
                detailLine("Motivation", "Gut")
                detailLine("Lahmheit", "Nicht eingetragen")
                Text("Fehlende Beobachtungen bleiben als fehlend erkennbar.").font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
        case .vet:
            VStack(alignment: .leading, spacing: 20) {
                Text("Kontrolltermin · 18. September").font(.system(size: 17, weight: .semibold))
                Text("Bewegung besprochen. Beobachtungen für den nächsten Termin notieren.")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted).lineSpacing(5)
                detailLine("Untersuchung", "96,00 €")
                detailLine("Behandlung", "72,00 €")
                Divider()
                detailLine("Rechnungsbetrag", "168,00 €")
                Label("Mit einer Versicherungseinreichung verknüpft", systemImage: "link").font(.system(size: 11)).foregroundStyle(Palette.purple)
            }
        case .insurance:
            VStack(alignment: .leading, spacing: 20) {
                Text("Einreichung vom 19. September").font(.system(size: 17, weight: .semibold))
                detailLine("Status", "In Prüfung")
                detailLine("Rechnung vom 18. September", "168,00 €")
                detailLine("Eingereicht", "168,00 €")
                detailLine("Bewilligt", "Noch keine Entscheidung")
                detailLine("Zahlung eingegangen", "0,00 €")
                Text("Der eingereichte Betrag ist keine zugesagte Erstattung.").font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
        }
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Palette.muted)
            Spacer()
            Text(value).fontWeight(.medium)
        }.font(.system(size: 12))
    }
}
