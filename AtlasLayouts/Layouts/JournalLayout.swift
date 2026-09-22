import SwiftUI

struct JournalLayout: View {
    let session: DemoSession
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                AtlasBrand(color: Palette.orange)
                Text("/ Rosies Tagebuch").font(.system(size: 13)).foregroundStyle(Palette.muted).padding(.leading, 12)
                Spacer()
                CategoryLinks(session: session)
            }.padding(.horizontal, 36).padding(.vertical, 20)
            Divider()
            ScrollView {
                HStack(alignment: .top, spacing: 45) {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("SEPTEMBER 2026").font(.system(size: 10, weight: .semibold)).tracking(2).foregroundStyle(Palette.orange)
                        Text("Ein Tag\nmit Rosie.").font(.system(size: 49, weight: .regular, design: .serif)).lineSpacing(2)
                        Text("Die kleinen Dinge ergeben\ndas ganze Bild.").font(.system(size: 13)).foregroundStyle(Palette.muted).lineSpacing(5)
                        Rectangle().fill(Palette.orange.opacity(0.35)).frame(width: 45, height: 2).padding(.vertical, 7)
                        Text("Dienstag, 22.").font(.system(size: 17, weight: .medium, design: .serif))
                        Text("Heute").font(.system(size: 11)).foregroundStyle(Palette.muted)
                        ActionButton(title: "Etwas festhalten", color: Palette.orange) { session.sheet = .newFood }
                    }.frame(width: 225, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("HEUTE").font(.system(size: 10, weight: .semibold)).tracking(1.5)
                            Spacer()
                            Text("\(session.events.count) Momente").font(.system(size: 11)).foregroundStyle(Palette.muted)
                        }.padding(.bottom, 18)
                        ForEach(session.events) { event in
                            EventRow(event: event, roomy: true) { session.sheet = .detail(event.kind) }
                            Divider()
                        }
                        Text("FREITAG, 18. SEPTEMBER").font(.system(size: 10, weight: .semibold)).tracking(1.3)
                            .foregroundStyle(Palette.muted).padding(.top, 32).padding(.bottom, 12)
                        Button { session.sheet = .vet } label: {
                            HStack(alignment: .top, spacing: 16) {
                                KindIcon(kind: .vet, size: 44)
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Kontrolltermin in der Praxis").font(.system(size: 15, weight: .medium))
                                    Text("Bewegung besprochen. Beobachtungen für den nächsten Termin notieren.")
                                        .font(.system(size: 12)).foregroundStyle(Palette.muted).lineSpacing(4)
                                    Label("Rechnung mit Einreichung verknüpft", systemImage: "link")
                                        .font(.system(size: 10)).foregroundStyle(Palette.orange)
                                }
                            }.padding(.vertical, 14).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 28) {
                        RosieIdentity(color: Palette.orange)
                        Divider()
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Futter heute").font(.system(size: 12, weight: .semibold))
                            FoodProgress(consumed: session.foodEnergy, target: session.targetEnergy)
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Draußen gewesen").font(.system(size: 12, weight: .semibold))
                            Text("\(session.walkMinutes) Minuten").font(.system(size: 25, weight: .regular, design: .serif))
                            Text("\(session.walkCount) Runden · 2,8 km im Beispiel").font(.system(size: 11)).foregroundStyle(Palette.muted)
                        }
                        Divider()
                        InsurancePreview { session.sheet = .insurance }
                    }.frame(width: 232).padding(22).background(Color.white.opacity(0.7), in: .rect(cornerRadius: 5))
                }.padding(36)
            }
        }.background(Palette.paper)
    }
}
