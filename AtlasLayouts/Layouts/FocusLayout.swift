import SwiftUI

struct FocusLayout: View {
    let session: DemoSession
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 29) {
                AtlasBrand(color: Palette.green, compact: true)
                Divider()
                Image(systemName: "house.fill").foregroundStyle(Palette.green)
                    .frame(width: 44, height: 38).background(Palette.green.opacity(0.08), in: .rect(cornerRadius: 10))
                    .accessibilityLabel("Übersicht, ausgewählt")
                ForEach(DemoKind.allCases) { kind in
                    Button { session.sheet = .detail(kind) } label: {
                        Image(systemName: kind.symbol).font(.system(size: 19)).frame(width: 44, height: 30)
                    }.buttonStyle(.plain).help(kind.rawValue).accessibilityLabel(kind.rawValue)
                }
                Spacer()
                Image(systemName: "dog.fill").font(.system(size: 21)).foregroundStyle(Palette.green)
            }.padding(.vertical, 27).padding(.horizontal, 18).frame(width: 80).background(.white)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    HStack {
                        SectionHeading(title: "Hallo Carlos.", eyebrow: "Rosie · Dienstag, 22. September")
                        Spacer()
                        Text("Alles an seinem Platz.").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                    HStack(spacing: 35) {
                        VStack(alignment: .leading, spacing: 19) {
                            Text("DER NÄCHSTE KLEINE SCHRITT").font(.system(size: 10, weight: .semibold)).tracking(1.7).foregroundStyle(Palette.green)
                            Text("Zeit für die\nAbendportion.")
                                .font(.system(size: 44, weight: .regular, design: .rounded)).lineSpacing(2)
                            Text("Der Tag ist schon gut gefüllt.\nHier hältst du die nächste Mahlzeit fest.")
                                .font(.system(size: 14)).foregroundStyle(Palette.muted).lineSpacing(6)
                            HStack(spacing: 15) {
                                ActionButton(title: "Fütterung eintragen", color: Palette.green) { session.sheet = .newFood }
                                Button("Plan ansehen") { session.sheet = .food }.buttonStyle(.link).font(.system(size: 12))
                            }.padding(.top, 8)
                        }
                        Spacer(minLength: 10)
                        foodRing
                    }
                    .padding(36)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0.92, green: 0.95, blue: 0.90), in: .rect(cornerRadius: 23))
                    HStack(alignment: .top, spacing: 25) {
                        VStack(alignment: .leading, spacing: 15) {
                            Text("Schon erledigt").font(.system(size: 16, weight: .semibold))
                            ForEach(session.events.prefix(3)) { event in
                                EventRow(event: event) { session.sheet = .detail(event.kind) }
                            }
                            Button("Alle \(session.events.count) Einträge ansehen") { session.sheet = .history }.buttonStyle(.link).font(.system(size: 11))
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Divider()
                        VStack(alignment: .leading, spacing: 15) {
                            Text("Im Hinterkopf").font(.system(size: 16, weight: .semibold))
                            InsurancePreview { session.sheet = .insurance }
                        }.frame(width: 260)
                    }.padding(.horizontal, 8)
                }.padding(38)
            }.background(Color(red: 0.98, green: 0.985, blue: 0.975))
        }
    }

    private var foodRing: some View {
        ZStack {
            Circle().stroke(Palette.green.opacity(0.12), lineWidth: 11)
            Circle().trim(from: 0, to: min(1, Double(session.foodEnergy) / Double(session.targetEnergy)))
                .stroke(Palette.green, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 8) {
                Image(systemName: "fork.knife").font(.system(size: 22)).foregroundStyle(Palette.green)
                Text("\(session.foodEnergy)").font(.system(size: 45, weight: .light, design: .rounded)).monospacedDigit()
                Text("von 760 kcal").font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
        }.frame(width: 210, height: 210)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Futter: \(session.foodEnergy) von 760 Kilokalorien im Beispielplan")
    }
}
