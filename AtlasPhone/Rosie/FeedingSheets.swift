import SwiftUI

/// Fütterung eintragen: nächste offene Mahlzeit mit Mengenvorschlag aus dem Futterplan (Regeln wie am Mac).
/// Eine manuell geänderte Menge bleibt fest, die übrigen passen sich an. Der Futtertag ist wählbar
/// (Issue #61): vorgeschlagen bis 04:00 der Vortag, jederzeit heute, gestern oder ein früheres Datum.
struct FeedingSheet: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    @State private var day: FeedingDay?
    @State private var dayKey = ""
    @State private var time = Date.now
    @State private var scheduled = false
    @State private var olderDate = Date.now.addingTimeInterval(-2 * 86_400)
    @State private var error: String?

    private enum DayChoice: Hashable { case today, yesterday, older }
    private var yesterday: String { FeedingDayBoundary.previous(rosie.today) }
    private var dayChoice: Binding<DayChoice> {
        Binding(get: { dayKey == rosie.today ? .today : dayKey == yesterday ? .yesterday : .older },
                set: { choice in
                    switch choice {
                    case .today: select(rosie.today)
                    case .yesterday: select(yesterday)
                    case .older: select(DayKey.string(olderDate))
                    }
                })
    }
    /// Spätester Tag der Datumsauswahl: vorgestern (heute und gestern haben eigene Knöpfe).
    private var olderLimit: Date {
        DayKey.date(FeedingDayBoundary.previous(yesterday)) ?? .now
    }

    var body: some View {
        NavigationStack {
            Group {
                if let day, let meal = day.nextMeal {
                    form(day, meal: meal)
                } else {
                    ContentUnavailableView("Kein Futterplan", systemImage: "fork.knife",
                                           description: Text("Futterplan am Mac einrichten"))
                }
            }
            .navigationTitle("Fütterung eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let day {
                Button {
                    let saved = scheduled ? rosie.schedule(day, planned: dayKey, at: time)
                        : rosie.feed(day, planned: dayKey, at: min(time, .now))
                    if saved { dismiss() } else { error = rosie.error; rosie.error = nil }
                } label: {
                    Text(scheduled ? "Vormerken" : "Eintragen").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .disabled(!day.canFeed || (scheduled && time <= .now))
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .presentationDetents([.large])
        .onChange(of: scheduled) { _, later in
            if later, let end = FeedingDayBoundary.automaticEnd(of: dayKey) {
                time = min(Date.now.addingTimeInterval(3600), end)
            } else { time = Self.defaultTime(for: dayKey) }
        }
        .onChange(of: olderDate) { _, date in
            if !dayKey.isEmpty, dayChoice.wrappedValue == .older, DayKey.string(date) != dayKey { select(DayKey.string(date)) }
        }
        .feedingErrorAlert($error)
        .onAppear {
            guard day == nil else { return }
            rosie.refreshDay()
            select(rosie.initialFeedingDay())
        }
    }

    /// Wechselt den Futtertag: Vorschlag, offene Mahlzeit und Entwurf gehören zu genau diesem Tag.
    private func select(_ key: String) {
        guard rosie.canRecord(for: key) else { return }
        if key < yesterday, let date = DayKey.date(key) { olderDate = date }
        dayKey = key
        if key != rosie.feedingDay { scheduled = false }
        day = rosie.preparedFeeding(for: key)
        time = Self.defaultTime(for: key)
    }

    /// Jetzt, wenn das zum Futtertag passt (auch nach Mitternacht für gestern); sonst ein echter Nachtrag zur
    /// aktuellen Uhrzeit an jenem Datum. Nie künstlich zurückdatiert.
    private static func defaultTime(for key: String, now: Date = .now) -> Date {
        if FeedingDayBoundary.allows(day: key, for: now) { return now }
        guard let date = DayKey.date(key) else { return now }
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: now)
        return DayKey.calendar.date(bySettingHour: parts.hour!, minute: parts.minute!, second: 0, of: date) ?? date
    }

    private func form(_ day: FeedingDay, meal: PlannedMeal) -> some View {
        Form {
            Section {
                Picker("Zählt für", selection: dayChoice) {
                    Text("Heute").tag(DayChoice.today)
                    Text("Gestern").tag(DayChoice.yesterday)
                    Text("Datum").tag(DayChoice.older)
                }
                .pickerStyle(.segmented)
                if dayChoice.wrappedValue == .older {
                    DatePicker("Datum", selection: $olderDate, in: ...olderLimit, displayedComponents: .date)
                        .environment(\.timeZone, DayKey.calendar.timeZone)
                }
                LabeledContent("Mahlzeit", value: meal.name)
                if dayKey == rosie.feedingDay {
                    Picker("Eintragen", selection: $scheduled) {
                        Text("Jetzt").tag(false)
                        Text("Automatisch um …").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                FeedingTimePicker(time: $time, scheduled: scheduled, dayKey: dayKey)
            } header: {
                Text("Für \(RosieText.feedingDay(dayKey, today: rosie.today))")
            } footer: {
                if scheduled {
                    Text("Ab dieser Uhrzeit beim nächsten Öffnen automatisch eingetragen. Die Vormerkung bleibt auf diesem iPhone.")
                } else if DayKey.string(time) != dayKey {
                    Text("Gefüttert am \(DayKey.time(time, on: dayKey)) Uhr, zählt für \(RosieText.feedingDay(dayKey, today: rosie.today)).")
                }
            }
            Section {
                ForEach(day.foods) { food in
                    GramRow(name: food.name, kind: food.kind, locked: day.foods.count > 1 && day.locked.contains(food.id),
                            text: Binding(get: { day.drafts[food.id] ?? "" }, set: { day.edit(foodID: food.id, text: $0) }),
                            step: { day.adjust(foodID: food.id, by: $0) }, unlock: { day.unlock(foodID: food.id) })
                }
            } header: {
                Text("Menge")
            }
            Section {
                if day.canFeed {
                    LabeledContent("Diese Mahlzeit", value: RosieText.kcal(day.draftKcal))
                    LabeledContent(scheduled || rosie.content.scheduledFeedings.contains { $0.day == dayKey } ? "Mit Vormerkungen" : "Danach am Futtertag", value: "\(RosieText.number((day.consumed + day.draftKcal).rounded())) / \(RosieText.kcal(day.targetKcal))")
                } else {
                    Text(day.draftKcal == 0 ? "Keine weitere Menge empfohlen" : "Mengen von 0 bis 2.000 g")
                        .foregroundStyle(.orange)
                }
            }
            .monospacedDigit()
            Section {
                Button("Mengen zurücksetzen") { day.resetSuggestions() }
                    .disabled(day.locked.isEmpty)
            }
        }
    }
}

/// Erfasste Fütterung korrigieren oder entfernen. Futtersorten und damalige Energiedichten bleiben erhalten.
struct MealCorrectionSheet: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    let meal: MealEntry
    @State private var grams: [String] = []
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
        guard parsed.allSatisfy({ $0 != nil }), parsed.contains(where: { $0! > 0 }) else { return nil }
        return parsed.map { $0! }
    }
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
        NavigationStack {
            Form {
                Section {
                    DatePicker("Uhrzeit", selection: $time, in: dayRange, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, DayKey.calendar.timeZone)
                    Picker("Zählt für", selection: $assignedDay) {
                        ForEach(dayOptions, id: \.self) { Text(RosieText.dayTitle($0, today: rosie.today)).tag($0) }
                    }
                } footer: {
                    if assignedDay != meal.day {
                        Text(meal.number.map { "Mahlzeit \($0) am bisherigen Tag ist danach wieder offen; am neuen Tag zählt die Fütterung als nächste offene Mahlzeit." }
                             ?? "Am neuen Tag zählt die Fütterung als nächste offene Mahlzeit, sonst als zusätzliche Fütterung.")
                    } else if assignedDay != DayKey.string(time) {
                        Text("Gefüttert am \(DayKey.time(time, on: assignedDay)) Uhr, zählt für \(RosieText.feedingDay(assignedDay, today: rosie.today)).")
                    }
                }
                if grams.count == meal.portions.count {
                    Section("Menge") {
                        ForEach(meal.portions.indices, id: \.self) { index in
                            let food = meal.portions[index].food
                            GramRow(name: food.name, kind: food.kind, locked: false, text: $grams[index],
                                    step: { delta in
                                        let current = FeedingMath.grams(grams[index]) ?? 0
                                        grams[index] = FeedingMath.text(min(2000, max(0, current + delta)))
                                    }, unlock: nil)
                        }
                    }
                }
                Section {
                    if let values {
                        LabeledContent("Diese Mahlzeit", value: RosieText.kcal(zip(meal.portions, values).reduce(0) {
                            $0 + $1.1 * $1.0.food.kcalPer100g / 100
                        }))
                    } else {
                        Text("Mengen von 0 bis 2.000 g, mindestens eine über 0").foregroundStyle(.orange)
                    }
                }
                .monospacedDigit()
                Section {
                    Button("Fütterung entfernen", role: .destructive) { confirmRemove = true }
                        .confirmationDialog("Fütterung entfernen?", isPresented: $confirmRemove, titleVisibility: .visible) {
                            Button("Entfernen", role: .destructive) { if rosie.remove(meal) { dismiss() } }
                        } message: {
                            Text(removalHint)
                        }
                }
            }
            .navigationTitle(meal.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", systemImage: "checkmark") {
                        if let values, rosie.correct(meal, day: assignedDay == meal.day ? nil : assignedDay, grams: values, at: time) { dismiss() }
                    }
                    .disabled(values == nil)
                }
            }
        }
        .onAppear {
            guard grams.isEmpty else { return }
            grams = meal.portions.map { FeedingMath.text($0.grams) }
            time = meal.recordedAt
            assignedDay = meal.day
        }
    }
}

/// Gegebene Medikamente korrigieren (Uhrzeit, Menge) oder zurücknehmen. Die Einheit gehört zum Medikament. Wie am Mac bleibt das
/// Original als zurückgenommen erhalten; die korrigierte Gabe gilt weiter für dieselbe Einnahmezeit.
struct DoseCorrectionSheet: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    let dose: MedicationAdministration
    @State private var amount = ""
    @State private var time = Date.now
    @State private var loaded = false
    @State private var confirmVoid = false

    private var valid: Bool {
        !amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private var dayRange: ClosedRange<Date> {
        let start = DayKey.calendar.startOfDay(for: dose.givenAt)
        let end = DayKey.calendar.date(byAdding: DateComponents(day: 1, second: -1), to: start)!
        return start...min(end, .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Tag", value: RosieText.dayTitle(dose.day, today: rosie.today))
                    LabeledContent("Einnahme", value: dose.slot?.rawValue ?? "Einzelgabe")
                    DatePicker("Uhrzeit", selection: $time, in: dayRange, displayedComponents: .hourAndMinute)
                }
                Section("Menge") {
                    HStack {
                        TextField("Menge", text: $amount, prompt: Text("z. B. 1/2"))
                        Text(MedicationUnit(text: dose.unit)?.phrase(plural: (MedicationUnit.quantity(amount) ?? 0) > 1) ?? dose.unit)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Gabe zurücknehmen", role: .destructive) { confirmVoid = true }
                        .confirmationDialog("Gabe zurücknehmen?", isPresented: $confirmVoid, titleVisibility: .visible) {
                            Button("Zurücknehmen", role: .destructive) { if rosie.void(dose) { dismiss() } }
                        } message: {
                            Text(dose.slot.map { "\(dose.name) (\($0.rawValue)) ist danach wieder offen." } ?? "Die Einzelgabe wird zurückgenommen.")
                        }
                }
            }
            .navigationTitle(dose.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", systemImage: "checkmark") {
                        if rosie.correct(dose, amount: amount, at: time) { dismiss() }
                    }
                    .disabled(!valid)
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true; amount = dose.amount; time = dose.givenAt
        }
    }
}

/// Eine Futtersorte mit Grammfeld; Tippen auf − / + ändert um 5 g, langes Drücken um 1 g.
struct GramRow: View {
    let name, kind: String
    let locked: Bool
    @Binding var text: String
    let step: (Double) -> Void
    let unlock: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if locked, let unlock {
                    Button { unlock() } label: { Text(Image(systemName: "lock.fill")) + Text(" Fixiert") }
                        .font(.caption).buttonStyle(.borderless)
                        .accessibilityHint("Löst die feste Menge und verwendet wieder den Vorschlag")
                } else {
                    Text(RosieText.kind(kind)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            TextField("0", text: $text)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .font(.body.weight(.semibold)).monospacedDigit().frame(width: 58)
                .accessibilityLabel("\(name) in Gramm")
            Text("g").foregroundStyle(.secondary)
            CoarseFineStepper(label: "\(name) um 5 g ändern", step: step)
        }
    }
}
