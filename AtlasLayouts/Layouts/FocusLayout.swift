import SwiftUI

struct FocusLayout: View {
    let session: DemoSession
    let navigate: (WorkspacePage) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SectionHeading(title: "Übersicht", eyebrow: "Rosie · Dienstag, 22. September")
                FeedingCard(day: session.feeding, feed: session.feed) { navigate(.category(.food)) }
                HStack(alignment: .top, spacing: 18) {
                    Surface {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Gassi heute", systemImage: "figure.walk").font(.system(size: 14, weight: .semibold))
                            Text("\(session.walkMinutes) Minuten").font(.system(size: 27, weight: .medium))
                            Text("\(session.walkCount) Runden").font(.system(size: 12)).foregroundStyle(Palette.muted)
                            Button("Verlauf öffnen") { navigate(.history) }.buttonStyle(.link).font(.system(size: 11))
                        }
                    }
                    if !session.insurance.open.isEmpty {
                        OpenCasesCard(records: session.insurance.open) { navigate(.category(.insurance)) }
                    }
                }
                if let appointment = session.appointments.next {
                    NextAppointmentCard(appointment: appointment) { navigate(.appointment(appointment.id)) }
                }
            }
            .frame(maxWidth: 1080, alignment: .leading)
            .padding(28).frame(maxWidth: .infinity, alignment: .topLeading)
        }.background(Palette.canvas)
    }
}
