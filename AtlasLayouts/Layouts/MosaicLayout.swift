import SwiftUI

struct MosaicLayout: View {
    let session: DemoSession
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                AtlasBrand(color: Palette.purple)
                Spacer()
                CategoryLinks(session: session)
                Divider().frame(height: 20)
                Label("Rosie", systemImage: "dog.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.purple)
            }.padding(.horizontal, 32).padding(.vertical, 19)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    HStack(alignment: .bottom) {
                        SectionHeading(title: "Rosies kleine Welt.", eyebrow: "Dienstag, 22. September")
                        Spacer()
                        Text("Ein Überblick. Viele gute Momente.").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 18) {
                            walkingHero
                            Surface {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack {
                                        Text("Die letzten Momente").font(.system(size: 15, weight: .semibold))
                                        Spacer()
                                        Image(systemName: "clock").foregroundStyle(Palette.muted)
                                    }
                                    ForEach(session.events.prefix(3)) { event in
                                        EventRow(event: event) { session.sheet = .detail(event.kind) }
                                    }
                                }
                            }
                        }.frame(maxWidth: .infinity)
                        VStack(spacing: 18) {
                            Surface(color: Color(red: 0.99, green: 0.95, blue: 0.88)) {
                                VStack(alignment: .leading, spacing: 18) {
                                    HStack {
                                        Text("GUT VERSORGT").font(.system(size: 10, weight: .semibold)).tracking(1.3).foregroundStyle(Palette.orange)
                                        Spacer()
                                        KindIcon(kind: .food)
                                    }
                                    Text("Futter für heute").font(.system(size: 22, weight: .medium, design: .rounded))
                                    FoodProgress(consumed: session.foodEnergy, target: session.targetEnergy)
                                    Button("Nächste Mahlzeit eintragen →") { session.sheet = .newFood }
                                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.orange).buttonStyle(.plain)
                                }
                            }
                            Surface(color: Color(red: 0.95, green: 0.94, blue: 0.98)) {
                                InsurancePreview { session.sheet = .insurance }
                            }
                            Button { session.sheet = .vet } label: {
                                HStack(spacing: 15) {
                                    VStack(spacing: 2) {
                                        Text("FR").font(.system(size: 9, weight: .semibold))
                                        Text("25").font(.system(size: 25, weight: .medium, design: .rounded))
                                    }.foregroundStyle(Palette.blue).frame(width: 48, height: 55).background(Palette.blue.opacity(0.08), in: .rect(cornerRadius: 9))
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Physiotherapie").font(.system(size: 13, weight: .semibold))
                                        Text("Freitag um 16:00 Uhr").font(.system(size: 11)).foregroundStyle(Palette.muted)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.system(size: 12)).foregroundStyle(Palette.blue)
                                }.padding(17).background(.white, in: .rect(cornerRadius: 14))
                            }.buttonStyle(.plain)
                        }.frame(width: 325)
                    }
                }.padding(30)
            }.background(Color(red: 0.955, green: 0.952, blue: 0.974))
        }
    }

    private var walkingHero: some View {
        HStack(spacing: 25) {
            VStack(alignment: .leading, spacing: 18) {
                Label("DRAUSSEN UNTERWEGS", systemImage: "figure.walk")
                    .font(.system(size: 10, weight: .medium)).tracking(1.2).foregroundStyle(Color.white.opacity(0.75))
                Text("Jede Runde\nein kleiner Moment.")
                    .font(.system(size: 30, weight: .regular, design: .rounded))
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(session.walkMinutes)").font(.system(size: 38, weight: .light)).monospacedDigit()
                    Text("Minuten · \(session.walkCount) Runden").font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.8))
                }
                Button { session.sheet = .newWalk } label: {
                    Label("Gassi festhalten", systemImage: "plus").font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .background(Color.white.opacity(0.12), in: .rect(cornerRadius: 7))
                }.buttonStyle(.plain)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 11) {
                DemoRoute(color: Color(red: 0.77, green: 0.85, blue: 0.66)).frame(height: 148)
                Text("Beispielroute · 1,1 km").font(.system(size: 9)).foregroundStyle(Color.white.opacity(0.7))
            }.frame(width: 190)
        }
        .padding(28)
        .foregroundStyle(.white)
        .background(Color(red: 0.22, green: 0.28, blue: 0.28), in: .rect(cornerRadius: 17))
    }
}
