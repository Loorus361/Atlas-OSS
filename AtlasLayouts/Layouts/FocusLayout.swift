import SwiftUI

struct FocusLayout: View {
    let session: DemoSession
    let navigate: (WorkspacePage) -> Void
    let openEvent: (DemoEvent) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack {
                    SectionHeading(title: "Übersicht", eyebrow: "Bereich Rosie · Dienstag, 22. September")
                    Spacer()

                }
                HStack(spacing: 35) {
                    VStack(alignment: .leading, spacing: 19) {
                        Text("FÜTTERUNG").font(.system(size: 10, weight: .semibold)).tracking(1.7).foregroundStyle(Palette.blue)
                        Text("Abendportion")
                            .font(.system(size: 44, weight: .regular, design: .rounded)).lineSpacing(2)
                        Text("Im Beispielplan: 270 kcal")
                            .font(.system(size: 14)).foregroundStyle(Palette.muted).lineSpacing(6)
                        HStack(spacing: 15) {
                            ActionButton(title: "Fütterung eintragen", color: Palette.blue) { session.sheet = .newFood }
                            Button("Plan ansehen") { navigate(.category(.food)) }.buttonStyle(.link).font(.system(size: 12))
                        }.padding(.top, 8)
                    }
                    Spacer(minLength: 10)
                    foodRing
                }
                .padding(36)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white, in: .rect(cornerRadius: 23))
                HStack(alignment: .top, spacing: 25) {
                    VStack(alignment: .leading, spacing: 15) {
                        Text("Letzte Einträge").font(.system(size: 16, weight: .semibold))
                        ForEach(session.events.prefix(3)) { event in
                            EventRow(event: event) { openEvent(event) }
                        }
                        Button("Alle \(session.events.count) Einträge ansehen") { navigate(.history) }.buttonStyle(.link).font(.system(size: 11))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                    VStack(alignment: .leading, spacing: 15) {
                        Text("Einreichungen").font(.system(size: 16, weight: .semibold))
                        InsurancePreview { navigate(.category(.insurance)) }
                    }.frame(width: 260)
                }.padding(.horizontal, 8)
            }.padding(38)
        }.background(Palette.canvas)
    }

    private var foodRing: some View {
        ZStack {
            Circle().stroke(Palette.blue.opacity(0.12), lineWidth: 11)
            Circle().trim(from: 0, to: min(1, Double(session.foodEnergy) / Double(session.targetEnergy)))
                .stroke(Palette.blue, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 8) {
                Image(systemName: "fork.knife").font(.system(size: 22)).foregroundStyle(Palette.blue)
                Text("\(session.foodEnergy)").font(.system(size: 45, weight: .light, design: .rounded)).monospacedDigit()
                Text("von 760 kcal").font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
        }.frame(width: 210, height: 210)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Futter: \(session.foodEnergy) von 760 Kilokalorien im Beispielplan")
    }
}
