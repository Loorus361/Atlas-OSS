import SwiftUI

/// Uhrzeiten beziehen sich wie alle Fütterungstage auf Berlin, auch auf Reisen. Reicht der erlaubte Bereich
/// über Mitternacht (Futtertag bis 04:00 am Folgetag, Issue #61), ist auch das Datum wählbar.
struct FeedingTimePicker: View {
    @Binding var time: Date
    let scheduled: Bool
    let dayKey: String

    var body: some View {
        if let range = Self.range(dayKey: dayKey, scheduled: scheduled) {
            let multiDay = DayKey.string(range.lowerBound) != DayKey.string(range.upperBound)
            DatePicker(multiDay ? "Zeitpunkt" : "Uhrzeit", selection: $time, in: range,
                       displayedComponents: multiDay ? [.date, .hourAndMinute] : .hourAndMinute)
                .environment(\.timeZone, DayKey.calendar.timeZone)
        }
    }

    /// Vormerken: ab jetzt bis zum Ende des automatischen Futtertags. Erfassen: vom Beginn des Futtertags
    /// bis zum Ende des Folgetags, höchstens bis jetzt.
    static func range(dayKey: String, scheduled: Bool, now: Date = .now) -> ClosedRange<Date>? {
        if scheduled {
            guard let end = FeedingDayBoundary.automaticEnd(of: dayKey) else { return nil }
            return now...max(now, end)
        }
        guard let range = FeedingDayBoundary.range(of: dayKey) else { return nil }
        // Älter als gestern: echter Nachtrag, Uhrzeit nur an jenem Datum (Carlos, 03.10.2026).
        let end = FeedingDayBoundary.allows(day: dayKey, for: now) ? range.upperBound
            : DayKey.calendar.date(byAdding: DateComponents(day: 1, second: -1), to: range.lowerBound)!
        return range.lowerBound...max(range.lowerBound, min(end, now))
    }
}

struct ScheduledFeedingSection: View {
    @Environment(RosieModel.self) private var rosie

    var body: some View {
        if !rosie.content.scheduledFeedings.isEmpty {
            Section("Vorgemerkt") {
                ForEach(rosie.content.scheduledFeedings) { ScheduledFeedingRow(value: $0) }
            }
        }
    }
}

private struct ScheduledFeedingRow: View {
    @Environment(RosieModel.self) private var rosie
    let value: ScheduledFeeding
    @State private var editing: ScheduledFeeding?

    var body: some View {
        Button { editing = value } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock").foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(value.entry.name) · \(DayKey.time(value.scheduledAt)) Uhr")
                        .foregroundStyle(.primary)
                    Text(RosieText.portions(value.portions))
                        .font(.caption).foregroundStyle(.secondary)
                    if value.day != rosie.feedingDay {
                        Text(RosieText.dayTitle(value.day, today: rosie.today))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if rosie.content.meals.contains(where: { value.number != nil && $0.day == value.day && $0.number == value.number }) {
                        Text("Mahlzeit bereits erfasst – Vormerkung prüfen")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sheet(item: $editing) { ScheduledFeedingSheet(value: $0) }
    }
}

struct ScheduledFeedingSheet: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    let value: ScheduledFeeding
    @State private var time: Date
    @State private var grams: [String: String]
    @State private var confirmCancel = false
    @State private var error: String?

    // Ein bewusster Entwurf für genau diese Präsentation; neu öffnen lädt den aktuellen Speicherstand.
    init(value: ScheduledFeeding) {
        self.value = value
        _time = State(initialValue: value.scheduledAt)
        _grams = State(initialValue: Dictionary(uniqueKeysWithValues: value.portions.map { ($0.food.id, FeedingMath.text($0.grams)) }))
    }

    private var amounts: [Double]? {
        let values = value.portions.map { FeedingMath.grams(grams[$0.food.id] ?? "") }
        guard values.allSatisfy({ $0 != nil }), values.contains(where: { ($0 ?? 0) > 0 }) else { return nil }
        return values.compactMap { $0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Mahlzeit", value: value.entry.name)
                    LabeledContent("Tag", value: RosieText.dayTitle(value.day, today: rosie.today))
                    FeedingTimePicker(time: $time, scheduled: true, dayKey: value.day)
                }
                Section("Menge") {
                    ForEach(value.portions, id: \.food.id) { portion in
                        GramRow(name: portion.food.name, kind: portion.food.kind, locked: false,
                                text: Binding(get: { grams[portion.food.id] ?? "" }, set: { grams[portion.food.id] = $0 }),
                                step: { delta in
                                    let current = FeedingMath.grams(grams[portion.food.id] ?? "") ?? 0
                                    grams[portion.food.id] = FeedingMath.text(min(2000, max(0, current + delta)))
                                }, unlock: nil)
                    }
                }
                Section {
                    Button("Vormerkung entfernen", role: .destructive) { confirmCancel = true }
                } footer: {
                    Text("Keine Verbindung zum Futterautomaten. Fällt die Ausgabe aus, die Vormerkung entfernen oder die eingetragene Fütterung im Verlauf korrigieren.")
                }
            }
            .navigationTitle("Vorgemerkte Fütterung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", systemImage: "checkmark") {
                        if let amounts {
                            if rosie.update(value, grams: amounts, at: time) { dismiss() }
                            else { error = rosie.error; rosie.error = nil }
                        }
                    }
                    .disabled(amounts == nil || time <= .now || value.scheduledAt <= .now)
                }
            }
            .confirmationDialog("Vormerkung entfernen?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Entfernen", role: .destructive) {
                    if rosie.cancel(value) { dismiss() } else { error = rosie.error; rosie.error = nil }
                }
            } message: {
                Text("Diese Fütterung wird nicht automatisch eingetragen.")
            }
        }
        .feedingErrorAlert($error)
    }
}

/// Speichermeldungen müssen auch über einem geöffneten Fütterungsblatt sichtbar sein.
private struct FeedingErrorAlert: ViewModifier {
    @Binding var error: String?
    func body(content: Content) -> some View {
        content.alert("Nicht gespeichert", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
}

extension View {
    func feedingErrorAlert(_ error: Binding<String?>) -> some View { modifier(FeedingErrorAlert(error: error)) }
}
