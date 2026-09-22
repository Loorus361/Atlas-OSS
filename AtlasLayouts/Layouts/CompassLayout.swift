import SwiftUI

struct CompassLayout: View {
    let session: DemoSession
    let navigate: (WorkspacePage) -> Void
    let openEvent: (DemoEvent) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                HStack(alignment: .bottom) {
                    SectionHeading(title: "Übersicht", eyebrow: "Dienstag, 22. September")
                    Spacer()
                    Menu {
                        Button("Fütterung") { session.sheet = .newFood }
                        Button("Gassirunde") { session.sheet = .newWalk }
                        Button("Tierarztrechnung") { session.sheet = .newVet }
                        Button("Einreichung") { session.sheet = .newInsurance }
                    } label: { Label("Eintrag", systemImage: "plus") }
                    .menuStyle(.borderlessButton).fixedSize()
                }
                HStack(spacing: 14) {
                    MetricTile(kind: .food, value: "\(session.foodEnergy) kcal", caption: "von 760 kcal im Tagesplan") { navigate(.category(.food)) }
                    MetricTile(kind: .walk, value: "\(session.walkMinutes) Min.", caption: "\(session.walkCount) Runden heute") { navigate(.category(.walk)) }
                    MetricTile(kind: .insurance, value: "168,00 €", caption: "eine Einreichung in Prüfung") { navigate(.category(.insurance)) }
                }
                HStack(alignment: .top, spacing: 18) {
                    Surface {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Einträge heute").font(.system(size: 16, weight: .semibold))
                                Spacer()
                                Text("\(session.events.count) Einträge").font(.system(size: 10)).foregroundStyle(Palette.muted)
                            }
                            ForEach(session.events) { event in
                                EventRow(event: event) { openEvent(event) }
                                if event.id != session.events.last?.id { Divider() }
                            }
                        }
                    }
                    VStack(spacing: 18) {
                        Surface {
                            VStack(alignment: .leading, spacing: 16) {
                                Text("Als Nächstes").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
                                Text("Abendportion").font(.system(size: 18, weight: .semibold))
                                FoodProgress(consumed: session.foodEnergy, target: session.targetEnergy)
                                ActionButton(title: "Fütterung eintragen", color: Palette.blue) { session.sheet = .newFood }
                            }
                        }
                        Surface { InsurancePreview { navigate(.category(.insurance)) } }
                    }.frame(width: 280)
                }
                HStack(spacing: 10) {
                    Image(systemName: "calendar").foregroundStyle(Palette.blue)
                    Text("Freitag, 25. September").fontWeight(.medium)
                    Text("· Physiotherapie, 16:00 Uhr").foregroundStyle(Palette.muted)
                    Spacer()
                    Button("Termin ansehen") { navigate(.category(.vet)) }.buttonStyle(.link)
                }.font(.system(size: 11)).padding(17).background(.white, in: .rect(cornerRadius: 10))
            }.padding(28)
        }.background(Palette.canvas)
    }
}
