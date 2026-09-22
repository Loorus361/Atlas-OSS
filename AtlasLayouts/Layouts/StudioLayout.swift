import SwiftUI
import Charts

private struct ActivitySample: Identifiable {
    let day: Int
    let minutes: Int
    var id: Int { day }
    static let week = [
        ActivitySample(day: 16, minutes: 42), ActivitySample(day: 17, minutes: 68),
        ActivitySample(day: 18, minutes: 35), ActivitySample(day: 19, minutes: 58),
        ActivitySample(day: 20, minutes: 61), ActivitySample(day: 21, minutes: 47)
    ]
}

struct StudioLayout: View {
    let session: DemoSession
    @State private var selection: UUID?
    private var selectedEvent: DemoEvent? {
        session.events.first { $0.id == selection }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 26) {
                AtlasBrand(color: Palette.green)
                Divider().frame(height: 22)
                Text("Rosie").font(.system(size: 13, weight: .semibold))
                Text("Aktivität & Verlauf").font(.system(size: 12)).foregroundStyle(Palette.muted)
                Spacer()
                CategoryLinks(session: session)
            }.padding(.horizontal, 25).padding(.vertical, 17)
            Divider()
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack {
                            SectionHeading(title: "Den Alltag verstehen.", eyebrow: "16.–22. September 2026")
                            Spacer()
                            Text("Diese Woche").font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(.white, in: .rect(cornerRadius: 6))
                        }
                        activityChart
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("Einträge von heute").font(.system(size: 15, weight: .semibold))
                                Spacer()
                                Text("Zeile wählen für Details →").font(.system(size: 10)).foregroundStyle(Palette.muted)
                            }
                            Table(session.events, selection: $selection) {
                                TableColumn("Zeit", value: \.time).width(50)
                                TableColumn("Bereich") { event in
                                    Label(event.kind.rawValue, systemImage: event.kind.symbol).foregroundStyle(event.kind.color)
                                }.width(80)
                                TableColumn("Eintrag", value: \.title)
                                TableColumn("Beobachtung", value: \.subtitle)
                            }
                            .tableStyle(.inset)
                            .frame(height: 225)
                            .background(.white, in: .rect(cornerRadius: 9))
                        }
                    }.padding(27)
                }.background(Palette.canvas)
                Divider()
                inspector
            }
        }
    }

    private var activityChart: some View {
        Surface {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Zeit draußen").font(.system(size: 13, weight: .semibold))
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text("\(session.walkMinutes)").font(.system(size: 35, weight: .medium)).monospacedDigit()
                            Text("Minuten heute").font(.system(size: 12)).foregroundStyle(Palette.muted)
                        }
                    }
                    Spacer()
                    Label("Beispielwoche", systemImage: "circle.fill").font(.system(size: 10)).foregroundStyle(Palette.green)
                }
                Chart {
                    ForEach(ActivitySample.week) { sample in
                        BarMark(x: .value("September", String(sample.day)), y: .value("Minuten", sample.minutes))
                            .foregroundStyle(Palette.green.opacity(0.25))
                            .cornerRadius(4)
                    }
                    BarMark(x: .value("September", "22"), y: .value("Minuten", session.walkMinutes))
                        .foregroundStyle(Palette.green)
                        .cornerRadius(4)
                }
                .chartYScale(domain: 0...max(80, session.walkMinutes))
                .chartYAxis { AxisMarks(position: .leading, values: .stride(by: 20)) }
                .frame(height: 155)
                .accessibilityLabel("Gassidauer vom 16. bis 22. September, synthetische Beispieldaten")
                Text("Jede Runde bleibt einzeln nachvollziehbar. Wähle unten einen Eintrag, um seine Details anzusehen.")
                    .font(.system(size: 10)).foregroundStyle(Palette.muted).lineSpacing(3)
            }
        }
    }

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                Text("DETAILS").font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(Palette.muted)
                if let event = selectedEvent {
                    KindIcon(kind: event.kind, size: 45)
                    Text(event.title).font(.system(size: 21, weight: .semibold))
                    Text(event.subtitle).font(.system(size: 12)).foregroundStyle(Palette.muted)
                    Text("Dienstag, 22. September · \(event.time)").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    Button("Bereich öffnen") { session.sheet = .detail(event.kind) }.buttonStyle(.bordered)
                } else {
                    RosieIdentity(color: Palette.green)
                    Text("Heute im Überblick").font(.system(size: 17, weight: .semibold))
                    FoodProgress(consumed: session.foodEnergy, target: session.targetEnergy, color: Palette.green)
                }
                Divider()
                Text("Letzte Gassirunde").font(.system(size: 12, weight: .semibold))
                DemoRoute().frame(height: 115)
                Text("Schematische Beispielroute · 1,1 km").font(.system(size: 9)).foregroundStyle(Palette.muted)
                Divider()
                InsurancePreview { session.sheet = .insurance }
            }.padding(24)
        }.frame(width: 285).background(.white)
    }
}
