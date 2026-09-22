import SwiftUI

struct CompassLayout: View {
    let session: DemoSession
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    HStack(alignment: .bottom) {
                        SectionHeading(title: "Ein guter Tag für Rosie.", eyebrow: "Dienstag, 22. September")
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
                        MetricTile(kind: .food, value: "\(session.foodEnergy) kcal", caption: "von 760 kcal im Tagesplan") { session.sheet = .food }
                        MetricTile(kind: .walk, value: "\(session.walkMinutes) Min.", caption: "\(session.walkCount) Runden heute") { session.sheet = .walk }
                        MetricTile(kind: .insurance, value: "168,00 €", caption: "eine Einreichung in Prüfung") { session.sheet = .insurance }
                    }
                    HStack(alignment: .top, spacing: 18) {
                        Surface {
                            VStack(alignment: .leading, spacing: 16) {
                                HStack {
                                    Text("Heute passiert").font(.system(size: 16, weight: .semibold))
                                    Spacer()
                                    Text("\(session.events.count) Einträge").font(.system(size: 10)).foregroundStyle(Palette.muted)
                                }
                                ForEach(session.events) { event in
                                    EventRow(event: event) { session.sheet = .detail(event.kind) }
                                    if event.id != session.events.last?.id { Divider() }
                                }
                            }
                        }
                        VStack(spacing: 18) {
                            Surface {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("Als Nächstes").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
                                    Text("Die Abendportion").font(.system(size: 18, weight: .semibold))
                                    FoodProgress(consumed: session.foodEnergy, target: session.targetEnergy)
                                    ActionButton(title: "Fütterung eintragen", color: Palette.blue) { session.sheet = .newFood }
                                }
                            }
                            Surface { InsurancePreview { session.sheet = .insurance } }
                        }.frame(width: 280)
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "calendar").foregroundStyle(Palette.blue)
                        Text("Freitag, 25. September").fontWeight(.medium)
                        Text("· Physiotherapie, 16:00 Uhr").foregroundStyle(Palette.muted)
                        Spacer()
                        Button("Termin ansehen") { session.sheet = .vet }.buttonStyle(.link)
                    }.font(.system(size: 11)).padding(17).background(.white, in: .rect(cornerRadius: 10))
                }.padding(28)
            }.background(Palette.canvas)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 28) {
            AtlasBrand().padding(.top, 10)
            RosieIdentity()
            VStack(alignment: .leading, spacing: 7) {
                Text("ROSIES WELT").font(.system(size: 9, weight: .semibold)).tracking(1.2).foregroundStyle(Palette.muted).padding(.bottom, 7)
                Label("Übersicht", systemImage: "square.grid.2x2.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.blue)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(11)
                    .background(Palette.blue.opacity(0.10), in: .rect(cornerRadius: 7))
                ForEach(DemoKind.allCases) { kind in
                    Button { session.sheet = .detail(kind) } label: {
                        Label(kind.rawValue, systemImage: kind.symbol).font(.system(size: 12))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(11)
                    }.buttonStyle(.plain)
                }
            }
            Spacer()
            Label("Nur Beispieldaten", systemImage: "sparkle").font(.system(size: 10)).foregroundStyle(Palette.muted)
        }
        .padding(20).frame(width: 216).background(Color(red: 0.94, green: 0.95, blue: 0.96))
    }
}
