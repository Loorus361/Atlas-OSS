#if ATLAS_BETA
import SwiftUI

/// Richtzeiten der Mahlzeiten (Entscheidung 6): je Mahlzeitnummer eine Uhrzeit, ab der die Mahlzeit in Heute oben
/// steht; davor unter „Später“ mit „ab hh:mm“. Ohne Richtzeit wie bisher. Vorläufig nur auf diesem iPhone gespeichert,
/// weil der Futterplan auf dem Server dafür kein Feld hat (sonst gehörte das Einrichten an den Mac).
struct DMealTimesView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    /// Bearbeitungsstand: Mahlzeitnummer → Minute; fehlender Schlüssel = keine Richtzeit.
    @State private var draft: [Int: Int] = [:]
    @State private var loaded = false

    /// Mahlzeiten des laufenden Plans, dazu weitere Nummern mit gespeicherter Richtzeit (z. B. aus einem früheren Plan
    /// mit mehr Mahlzeiten), damit sie sichtbar und entfernbar bleiben.
    private var numbers: [Int] {
        let planned = rosie.feedingPlan.map { Array(1...$0.mealCount) } ?? []
        return Array(Set(planned).union(draft.keys).union(rosie.mealTargetTimes.minutes.keys)).sorted()
    }

    var body: some View {
        DRoutinePage(kicker: "Rosie · Futterplan", title: "Richtzeiten") {
            if rosie.feedingPlan == nil {
                PaperFootnote("Kein Futterplan. Den Plan am Mac einrichten.")
            }
            if !numbers.isEmpty {
                PaperGroup {
                    ForEach(Array(numbers.enumerated()), id: \.element) { index, number in
                        if index > 0 { PaperDivider().padding(.leading, 16) }
                        row(number)
                    }
                }
            }
            PaperFootnote("Ab der Richtzeit steht die Mahlzeit in Heute oben, vorher unter „Später“. Uhrzeiten vor 4 Uhr "
                + "gelten für die Nacht nach dem Futtertag.")
            PaperFootnote("Nur auf diesem iPhone gespeichert, wird nicht abgeglichen.")
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: rosie.store == nil || draft == rosie.mealTargetTimes.minutes) { save() }
        }
        // Uhrzeiten gelten in Berlin wie der Futtertag, auch bei anderer Gerätezeitzone.
        .environment(\.timeZone, DayKey.calendar.timeZone)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = rosie.mealTargetTimes.minutes
        }
    }

    @ViewBuilder private func row(_ number: Int) -> some View {
        let planned = rosie.feedingPlan.map { number <= $0.mealCount } ?? false
        PaperFieldRow("Mahlzeit \(number)", labelColor: planned ? Paper.ink : Paper.secondary) {
            if draft[number] != nil {
                HStack(spacing: 6) {
                    DatePicker("Richtzeit Mahlzeit \(number)", selection: binding(number), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Button { draft[number] = nil } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Paper.outline)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Richtzeit Mahlzeit \(number) entfernen")
                }
            } else {
                Button("Festlegen") { draft[number] = Self.suggestion(for: number, in: draft) }
                    .font(.body.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityLabel("Richtzeit für Mahlzeit \(number) festlegen")
            }
        }
    }

    /// Vorschlag beim Festlegen: eine Stunde nach der vorigen Richtzeit, sonst 08:00. Gespeichert wird erst mit „Sichern“.
    private static func suggestion(for number: Int, in draft: [Int: Int]) -> Int {
        guard let previous = draft.filter({ $0.key < number }).max(by: { $0.key < $1.key })?.value else { return 8 * 60 }
        return min(previous + 60, MealTargetTimes.minutesPerDay - 1)
    }

    private func binding(_ number: Int) -> Binding<Date> {
        Binding {
            let calendar = DayKey.calendar
            let minute = draft[number] ?? 0
            return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = DayKey.calendar.dateComponents([.hour, .minute], from: date)
            draft[number] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }

    private func save() {
        let stored = rosie.mealTargetTimes.minutes
        var changes: [Int: Int?] = [:]
        for number in Set(stored.keys).union(draft.keys) where stored[number] != draft[number] {
            changes[number] = .some(draft[number])
        }
        if rosie.setMealTargetTimes(changes) { dismiss() }
    }
}
#endif
