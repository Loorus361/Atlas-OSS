import SwiftUI

// Korrekturen von Fütterung, Gabe und Vormerkung in Papier: Futtersorten und damalige Energiedichten bleiben erhalten,
// zurückgenommene Gaben bleiben als zurückgenommen gespeichert.

/// Erfasste Fütterung korrigieren (Uhrzeit, Futtertag, Mengen) oder entfernen.
struct DMealCorrectionSheet: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    let meal: MealEntry
    @State private var grams: [String] = []
    @State private var water = ""
    @State private var time = Date.now
    @State private var assignedDay = ""
    @State private var confirmRemove = false

    /// Zulässige Futtertage zur gewählten Uhrzeit: Kalendertag oder Vortag (Issue #61).
    private var dayOptions: [String] {
        let calendarDay = DayKey.string(time)
        return [FeedingDayBoundary.previous(calendarDay), calendarDay]
    }
    private var values: [Double]? {
        let parsed = grams.map(FeedingMath.grams)
        guard parsed.allSatisfy({ $0 != nil }), parsed.contains(where: { $0! > 0 }),
              water.isEmpty || FeedingMath.grams(water) != nil else { return nil }
        return parsed.map { $0! }
    }
    /// Wasserzeile, wenn die Fütterung Wasser hat oder der Plan ihres Futtertags Wasser vorsieht.
    private var showsWater: Bool {
        meal.waterGrams != nil || FeedingDayDerivation.plan(on: meal.day, from: rosie.content.plans)?.waterGrams != nil
    }
    private var waterAmount: Double? { FeedingMath.grams(water).flatMap { $0 > 0 ? $0 : nil } }
    private var removalHint: String {
        if meal.number == nil { return "Die zusätzliche Fütterung wird entfernt." }
        if rosie.duplicateMeals.contains(meal.id) { return "Der andere Eintrag für \(meal.name) bleibt erhalten." }
        return "\(meal.name) ist danach wieder offen."
    }
    private var dayRange: ClosedRange<Date> {
        let start = DayKey.calendar.startOfDay(for: meal.recordedAt)
        let end = DayKey.calendar.date(byAdding: DateComponents(day: 1, second: -1), to: start)!
        return start...min(end, .now)
    }

    var body: some View {
        PaperSheet(kicker: "Rosie · Fütterung korrigieren", title: meal.name, closeLabel: "Abbrechen") {
            PaperGroup {
                PaperFieldRow("Uhrzeit") {
                    DatePicker("Uhrzeit", selection: $time, in: dayRange, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .environment(\.timeZone, DayKey.calendar.timeZone)
                }
                PaperDivider().padding(.leading, 16)
                PaperFieldRow("Zählt für") {
                    Picker("Zählt für", selection: $assignedDay) {
                        ForEach(dayOptions, id: \.self) { Text(RosieText.dayTitle($0, today: rosie.today)).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.menu)
                }
            }
            if assignedDay != meal.day {
                PaperFootnote(meal.number.map { "Mahlzeit \($0) am bisherigen Tag ist danach wieder offen; am neuen Tag zählt die Fütterung als nächste offene Mahlzeit." }
                              ?? "Am neuen Tag zählt die Fütterung als nächste offene Mahlzeit, sonst als zusätzliche Fütterung.")
            } else if assignedDay != DayKey.string(time) {
                PaperFootnote("Gefüttert am \(DayKey.time(time, on: assignedDay)) Uhr, zählt für \(RosieText.feedingDay(assignedDay, today: rosie.today)).")
            }
            if rosie.duplicateMeals.contains(meal.id) {
                PaperFootnote("Möglicher Doppeleintrag", warning: true)
            }
            if grams.count == meal.portions.count {
                PaperGroup {
                    ForEach(meal.portions.indices, id: \.self) { index in
                        let food = meal.portions[index].food
                        if index > 0 { PaperDivider().padding(.leading, 16) }
                        DGramRow(name: food.name, kind: food.kind, kcalPer100g: food.kcalPer100g, locked: false,
                                 text: $grams[index], step: { delta in
                                     let current = FeedingMath.grams(grams[index]) ?? 0
                                     grams[index] = FeedingMath.text(min(2000, max(0, current + delta)))
                                 }, unlock: nil)
                    }
                }
            }
            if showsWater {
                PaperGroup {
                    DWaterRow(text: $water, note: "Ohne Kalorien", step: { delta in
                        water = FeedingMath.text(min(2000, max(0, (FeedingMath.grams(water) ?? 0) + delta)))
                    })
                }
            }
            if let values {
                PaperGroup {
                    PaperFieldRow("Diese Mahlzeit", labelColor: Paper.secondary) {
                        PaperValueText(text: RosieText.kcal(zip(meal.portions, values).reduce(0) {
                            $0 + $1.1 * $1.0.food.kcalPer100g / 100
                        }))
                    }
                }
            } else {
                PaperFootnote("Mengen von 0 bis 2.000 g, mindestens eine über 0", warning: true)
            }
            PaperDestructiveButton(title: "Fütterung entfernen") { confirmRemove = true }
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: values == nil) {
                if let values, rosie.correct(meal, day: assignedDay == meal.day ? nil : assignedDay, grams: values,
                                             water: waterAmount, at: time) { dismiss() }
            }
        }
        .confirmationDialog("Fütterung entfernen?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) { if rosie.remove(meal) { dismiss() } }
        } message: {
            Text(removalHint)
        }
        .onAppear {
            guard grams.isEmpty else { return }
            grams = meal.portions.map { FeedingMath.text($0.grams) }
            water = meal.waterGrams.map(FeedingMath.text) ?? ""
            time = meal.recordedAt
            assignedDay = meal.day
        }
    }
}

/// Gegebene Gabe korrigieren (Uhrzeit, Menge) oder zurücknehmen. Die Einheit gehört zum Medikament.
struct DDoseCorrectionSheet: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    let dose: MedicationAdministration
    @State private var amount = ""
    @State private var time = Date.now
    @State private var loaded = false
    @State private var confirmVoid = false

    private var valid: Bool { !amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var dayRange: ClosedRange<Date> {
        let start = DayKey.calendar.startOfDay(for: dose.givenAt)
        let end = DayKey.calendar.date(byAdding: DateComponents(day: 1, second: -1), to: start)!
        return start...min(end, .now)
    }

    var body: some View {
        PaperSheet(kicker: "Rosie · Medikament korrigieren", title: dose.name, closeLabel: "Abbrechen") {
            PaperGroup {
                PaperFieldRow("Tag") { PaperValueText(text: RosieText.dayTitle(dose.day, today: rosie.today)) }
                PaperDivider().padding(.leading, 16)
                PaperFieldRow("Einnahme") { PaperValueText(text: dose.slot?.rawValue ?? "Einzelgabe") }
                PaperDivider().padding(.leading, 16)
                PaperFieldRow("Uhrzeit") {
                    DatePicker("Uhrzeit", selection: $time, in: dayRange, displayedComponents: .hourAndMinute).labelsHidden()
                }
            }
            if rosie.duplicateDoses.contains(dose.id) {
                PaperFootnote("Möglicher Doppeleintrag", warning: true)
            }
            PaperGroup {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    TextField("Menge", text: $amount, prompt: Text("z. B. 1/2"))
                        .font(.title2.weight(.semibold)).monospacedDigit()
                    Text(MedicationUnit(text: dose.unit)?.phrase(plural: (MedicationUnit.quantity(amount) ?? 0) > 1) ?? dose.unit)
                        .foregroundStyle(Paper.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(minHeight: 56)
            }
            PaperDestructiveButton(title: "Gabe zurücknehmen") { confirmVoid = true }
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: !valid) {
                if rosie.correct(dose, amount: amount, at: time) { dismiss() }
            }
        }
        .confirmationDialog("Gabe zurücknehmen?", isPresented: $confirmVoid, titleVisibility: .visible) {
            Button("Zurücknehmen", role: .destructive) { if rosie.void(dose) { dismiss() } }
        } message: {
            Text(dose.slot.map { "\(dose.name) (\($0.rawValue)) ist danach wieder offen." } ?? "Die Einzelgabe wird zurückgenommen.")
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true; amount = dose.amount; time = dose.givenAt
        }
    }
}

/// Vorgemerkte Automatengabe ansehen, ändern oder entfernen.
struct DScheduledFeedingSheet: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    let value: ScheduledFeeding
    @State private var time: Date
    @State private var grams: [String: String]
    @State private var water: String
    @State private var confirmCancel = false
    @State private var error: String?

    // Ein bewusster Entwurf für genau diese Präsentation; neu öffnen lädt den aktuellen Speicherstand.
    init(value: ScheduledFeeding) {
        self.value = value
        _time = State(initialValue: value.scheduledAt)
        _grams = State(initialValue: Dictionary(uniqueKeysWithValues: value.portions.map { ($0.food.id, FeedingMath.text($0.grams)) }))
        _water = State(initialValue: value.waterGrams.map(FeedingMath.text) ?? "")
    }

    private var amounts: [Double]? {
        let values = value.portions.map { FeedingMath.grams(grams[$0.food.id] ?? "") }
        guard values.allSatisfy({ $0 != nil }), values.contains(where: { ($0 ?? 0) > 0 }),
              water.isEmpty || FeedingMath.grams(water) != nil else { return nil }
        return values.compactMap { $0 }
    }
    private var showsWater: Bool {
        value.waterGrams != nil || FeedingDayDerivation.plan(on: value.day, from: rosie.content.plans)?.waterGrams != nil
    }
    private var recorded: Bool {
        rosie.content.meals.contains { value.number != nil && $0.day == value.day && $0.number == value.number }
    }

    var body: some View {
        PaperSheet(kicker: "Rosie · Vorgemerkte Fütterung", title: value.entry.name, closeLabel: "Abbrechen") {
            PaperGroup {
                PaperFieldRow("Tag") { PaperValueText(text: RosieText.dayTitle(value.day, today: rosie.today)) }
                PaperDivider().padding(.leading, 16)
                PaperFieldRow("Uhrzeit") {
                    FeedingTimePicker(time: $time, scheduled: true, dayKey: value.day).labelsHidden()
                }
            }
            if recorded {
                PaperFootnote("Mahlzeit bereits erfasst – Vormerkung prüfen", warning: true)
            }
            PaperGroup {
                ForEach(Array(value.portions.enumerated()), id: \.element.food.id) { index, portion in
                    if index > 0 { PaperDivider().padding(.leading, 16) }
                    DGramRow(name: portion.food.name, kind: portion.food.kind, kcalPer100g: portion.food.kcalPer100g, locked: false,
                             text: Binding(get: { grams[portion.food.id] ?? "" }, set: { grams[portion.food.id] = $0 }),
                             step: { delta in
                                 let current = FeedingMath.grams(grams[portion.food.id] ?? "") ?? 0
                                 grams[portion.food.id] = FeedingMath.text(min(2000, max(0, current + delta)))
                             }, unlock: nil)
                }
            }
            if showsWater {
                PaperGroup {
                    DWaterRow(text: $water, note: "Ohne Kalorien", step: { delta in
                        water = FeedingMath.text(min(2000, max(0, (FeedingMath.grams(water) ?? 0) + delta)))
                    })
                }
            }
            PaperDestructiveButton(title: "Vormerkung entfernen") { confirmCancel = true }
            PaperFootnote("Keine Verbindung zum Futterautomaten. Fällt die Ausgabe aus, die Vormerkung entfernen oder die eingetragene Fütterung im Verlauf korrigieren.")
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: amounts == nil || time <= .now || value.scheduledAt <= .now) {
                guard let amounts else { return }
                let waterAmount = FeedingMath.grams(water).flatMap { $0 > 0 ? $0 : nil }
                if rosie.update(value, grams: amounts, water: waterAmount, at: time) { dismiss() } else { error = rosie.error; rosie.error = nil }
            }
        }
        .confirmationDialog("Vormerkung entfernen?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                if rosie.cancel(value) { dismiss() } else { error = rosie.error; rosie.error = nil }
            }
        } message: {
            Text("Diese Fütterung wird nicht automatisch eingetragen.")
        }
        .feedingErrorAlert($error)
    }
}
