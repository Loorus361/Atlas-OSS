import SwiftUI

struct RosieCategoryPage: View {
    let kind: DemoKind
    let session: DemoSession
    let openEvent: (DemoEvent) -> Void
    let navigate: (WorkspacePage) -> Void
    private var events: [DemoEvent] { session.events.filter { $0.kind == kind } }
    private var newEntry: DemoSheet {
        switch kind {
        case .food: .newFood
        case .walk: .newWalk
        case .vet: .newVet
        case .insurance: .newInsurance
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack {
                    SectionHeading(title: kind.rawValue, eyebrow: "Rosie · Dienstag, 22. September")
                    Spacer()
                    ActionButton(title: kind == .vet || kind == .insurance ? "Entwurf anlegen" : "Eintrag hinzufügen") {
                        session.sheet = newEntry
                    }
                }
                switch kind {
                case .food:
                    FoodPageSummary(consumed: session.foodEnergy, target: session.targetEnergy)
                case .walk:
                    WalkPageSummary(count: session.walkCount, minutes: session.walkMinutes)
                case .vet:
                    VetPageSummary { navigate(.category(.insurance)) }
                case .insurance:
                    InsurancePageSummary { navigate(.category(.vet)) }
                }
                if !events.isEmpty {
                    Text(kind == .food || kind == .walk ? "Einträge heute" : "Weitere Entwürfe")
                        .font(.system(size: 18, weight: .semibold))
                    WorkspaceEventList(events: events, openEvent: openEvent)
                }
            }
            .frame(maxWidth: 1050, alignment: .leading)
            .padding(30).frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

struct WorkspaceEventList: View {
    let events: [DemoEvent]
    let openEvent: (DemoEvent) -> Void
    var body: some View {
        Surface {
            VStack(spacing: 4) {
                ForEach(events) { event in
                    EventRow(event: event, roomy: true) { openEvent(event) }
                    if event.id != events.last?.id { Divider() }
                }
            }
        }
    }
}

struct WorkspaceEventDetail: View {
    let event: DemoEvent
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SectionHeading(title: event.title, eyebrow: "Rosie · \(event.kind.rawValue)")
                Surface {
                    VStack(alignment: .leading, spacing: 22) {
                        KindIcon(kind: event.kind, size: 48)
                        Text(event.subtitle).font(.system(size: 19, weight: .medium))
                        PageValue(label: "Zeit", value: event.time)
                        PageValue(label: "Datum im Beispiel", value: "22. September 2026")
                        PageValue(label: "Typ", value: event.kind.rawValue)
                    }
                }
            }
            .frame(maxWidth: 850, alignment: .leading).padding(30)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Palette.canvas)
        .navigationTitle(event.title)
    }
}

private struct FoodPageSummary: View {
    let consumed: Int
    let target: Int
    var body: some View {
        Surface {
            HStack(alignment: .top, spacing: 50) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Tagesmenge").font(.system(size: 18, weight: .semibold))
                    FoodProgress(consumed: consumed, target: target, color: Palette.blue)
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 14) {
                    Text("Beispielplan").font(.system(size: 18, weight: .semibold))
                    PageValue(label: "Frühstück", value: "280 kcal")
                    PageValue(label: "Mittagsportion", value: "210 kcal")
                    PageValue(label: "Abendportion", value: "270 kcal")
                }.frame(maxWidth: .infinity)
            }.padding(6)
        }
    }
}

private struct WalkPageSummary: View {
    let count: Int
    let minutes: Int
    var body: some View {
        Surface {
            HStack(spacing: 35) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Heute").font(.system(size: 18, weight: .semibold))
                    Text("\(minutes) Minuten").font(.system(size: 34, weight: .medium)).monospacedDigit()
                    Text("\(count) Gassirunden").foregroundStyle(Palette.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 10) {
                    DemoRoute(color: Palette.blue).frame(height: 150)
                    Text("Beispielrunde um 12:45 · 1,1 km · schematische Route")
                        .font(.system(size: 11)).foregroundStyle(Palette.muted)
                }.frame(maxWidth: .infinity)
            }
        }
    }
}

private struct VetPageSummary: View {
    let openInsurance: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Surface {
                HStack(spacing: 16) {
                    Image(systemName: "calendar").font(.title2).foregroundStyle(Palette.blue)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nächster Termin · Physiotherapie").font(.system(size: 16, weight: .semibold))
                        Text("Freitag, 25. September · 16:00 Uhr").foregroundStyle(Palette.muted)
                    }
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 22) {
                    SectionHeading(title: "Kontrolltermin", eyebrow: "18. September 2026")
                    Text("Bewegung besprochen. Beobachtungen für den nächsten Termin notieren.")
                        .foregroundStyle(Palette.muted)
                    Divider()
                    PageValue(label: "Untersuchung", value: "96,00 €")
                    PageValue(label: "Behandlung", value: "72,00 €")
                    Divider()
                    PageValue(label: "Rechnungsbetrag", value: "168,00 €")
                    Button("Verknüpfte Einreichung öffnen", action: openInsurance).buttonStyle(.link)
                }
            }
        }
    }
}

private struct InsurancePageSummary: View {
    let openInvoice: () -> Void
    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    SectionHeading(title: "Einreichung vom 19. September", eyebrow: "Kontrolltermin · Rosie")
                    Spacer()
                    Text("In Prüfung").font(.system(size: 12, weight: .medium))
                        .padding(10).background(Palette.blue.opacity(0.08), in: .capsule)
                }
                Divider()
                PageValue(label: "Rechnungsbetrag", value: "168,00 €")
                PageValue(label: "Eingereicht", value: "168,00 €")
                PageValue(label: "Bewilligt", value: "Noch keine Entscheidung")
                PageValue(label: "Zahlung eingegangen", value: "0,00 €")
                Divider()
                Text("Der eingereichte Betrag ist keine zugesagte Erstattung.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted)
                Button("Rechnung vom 18. September öffnen", action: openInvoice).buttonStyle(.link)
            }
        }
    }
}

private struct PageValue: View {
    let label: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Palette.muted)
            Spacer(minLength: 24)
            Text(value).fontWeight(.medium)
        }.font(.system(size: 14))
    }
}
