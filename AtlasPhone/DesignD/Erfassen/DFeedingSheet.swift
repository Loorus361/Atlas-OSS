import SwiftUI

/// Fütterung eintragen in Papier (D17, Aufbau aus A2). Gleiche Regeln wie `FeedingSheet`: nächste offene Mahlzeit mit
/// Mengenvorschlag, manuell geänderte Mengen bleiben fest (Entwurf lokal gespeichert über `RosieModel`), Futtertag mit
/// Wechsel 04:00 wählbar (heute, gestern, Datum), Vormerken für den Futterautomaten nur am laufenden Futtertag.
struct DFeedingSheet: View {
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
    private var choice: DayChoice { dayKey == rosie.today ? .today : dayKey == yesterday ? .yesterday : .older }
    private var olderLimit: Date { FeedingEntryRules.olderLimit(yesterday: yesterday) }

    var body: some View {
        PaperSheet(kicker: "Rosie · Fütterung", title: day?.nextMeal?.name ?? "Fütterung") {
            if let day, let meal = day.nextMeal {
                form(day, meal: meal)
            } else {
                PaperGroup {
                    PaperFieldRow("Kein Futterplan", labelColor: Paper.secondary) { EmptyView() }
                }
                PaperFootnote("Futterplan im Bereich Rosie über „…“ einrichten.")
            }
        } bottom: {
            if let day {
                PaperPrimaryButton(title: scheduled ? "Vormerken" : "Eintragen",
                                   disabled: !day.canFeed || (scheduled && time <= .now)) { save(day) }
            }
        }
        .presentationDetents([.large])
        .onChange(of: scheduled) { _, later in time = FeedingEntryRules.time(for: dayKey, scheduled: later) }
        .onChange(of: olderDate) { _, date in
            if !dayKey.isEmpty, choice == .older, DayKey.string(date) != dayKey { select(DayKey.string(date)) }
        }
        .saveErrorAlert($error)
        .onAppear {
            guard day == nil else { return }
            rosie.refreshDay()
            select(rosie.initialFeedingDay())
        }
    }

    private func save(_ day: FeedingDay) {
        let saved = scheduled ? rosie.schedule(day, planned: dayKey, at: time)
            : rosie.feed(day, planned: dayKey, at: min(time, .now))
        if saved { dismiss() } else { error = rosie.error; rosie.error = nil }
    }

    /// Wechselt den Futtertag: Vorschlag, offene Mahlzeit und Entwurf gehören zu genau diesem Tag.
    private func select(_ key: String) {
        guard rosie.canRecord(for: key) else { return }
        if key < yesterday, let date = DayKey.date(key) { olderDate = date }
        dayKey = key
        if key != rosie.feedingDay { scheduled = false }
        day = rosie.preparedFeeding(for: key)
        time = FeedingEntryRules.defaultTime(for: key)
    }

    private func choose(_ value: DayChoice) {
        switch value {
        case .today: select(rosie.today)
        case .yesterday: select(yesterday)
        case .older: select(DayKey.string(olderDate))
        }
    }

    private func choiceTitle(_ value: DayChoice) -> String {
        switch value {
        case .today: "Heute"
        case .yesterday: "Gestern"
        case .older: "Datum"
        }
    }

    @ViewBuilder private func form(_ day: FeedingDay, meal: PlannedMeal) -> some View {
        PaperGroup {
            PaperFieldRow("Zählt für") {
                Menu {
                    Picker("Zählt für", selection: Binding(get: { choice }, set: { choose($0) })) {
                        ForEach([DayChoice.today, .yesterday, .older], id: \.self) { Text(choiceTitle($0)).tag($0) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(choiceTitle(choice)).font(.body.weight(.semibold))
                        Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold))
                            .foregroundStyle(Paper.secondary)
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .accessibilityLabel("Zählt für \(choiceTitle(choice))")
            }
            if choice == .older {
                PaperDivider().padding(.leading, 16)
                PaperFieldRow("Datum") {
                    DatePicker("Datum", selection: $olderDate, in: ...olderLimit, displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.timeZone, DayKey.calendar.timeZone)
                }
            }
            PaperDivider().padding(.leading, 16)
            PaperFieldRow(timeLabel) {
                FeedingTimePicker(time: $time, scheduled: scheduled, dayKey: dayKey).labelsHidden()
            }
        }
        if dayKey == rosie.feedingDay {
            PaperSegments(label: "Eintragen", options: [(false, "Jetzt"), (true, "Automatisch um …")], selection: $scheduled)
        }
        if scheduled {
            PaperFootnote("Ab dieser Uhrzeit beim nächsten Öffnen automatisch eingetragen. Die Vormerkung bleibt auf diesem iPhone.")
        } else if DayKey.string(time) != dayKey {
            PaperFootnote("Gefüttert am \(DayKey.time(time, on: dayKey)) Uhr, zählt für \(RosieText.feedingDay(dayKey, today: rosie.today)).")
        } else if dayKey != rosie.today {
            PaperFootnote("Für \(RosieText.feedingDay(dayKey, today: rosie.today))")
        }

        PaperGroup {
            ForEach(Array(day.foods.enumerated()), id: \.element.id) { index, food in
                if index > 0 { PaperDivider().padding(.leading, 16) }
                DGramRow(name: food.name, kind: food.kind, kcalPer100g: food.kcalPer100g,
                         locked: day.foods.count > 1 && day.locked.contains(food.id),
                         text: Binding(get: { day.drafts[food.id] ?? "" }, set: { day.edit(foodID: food.id, text: $0) }),
                         step: { day.adjust(foodID: food.id, by: $0) }, unlock: { day.unlock(foodID: food.id) })
            }
        }
        if !scheduled, dayKey == rosie.today, dayKey == rosie.feedingDay, let number = RosieModel.mealNumber(meal.name) {
            medicationRows(number)
        }
        if let target = day.waterTarget {
            PaperGroup {
                DWaterRow(text: Binding(get: { day.waterDraft }, set: { day.editWater(text: $0) }),
                          note: "\(RosieText.water(given: day.waterGiven, target: target)) am Futtertag",
                          step: { day.adjustWater(by: $0) })
            }
        }
        if !day.locked.isEmpty || day.waterEdited {
            Button("Mengen zurücksetzen") { day.resetSuggestions() }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Paper.ink)
                .frame(minHeight: 44).padding(.horizontal, 6)
        }

        if day.canFeed {
            DFeedingBalance(thisMeal: day.draftKcal, before: day.consumed, target: day.targetKcal,
                            afterLabel: scheduled || rosie.content.scheduledFeedings.contains { $0.day == dayKey }
                                ? "Mit Vormerkungen" : "Danach am Futtertag",
                            openAfter: openAfter(day))
        } else {
            PaperFootnote(day.draftKcal == 0 ? "Keine weitere Menge empfohlen" : "Mengen von 0 bis 2.000 g", warning: true)
        }
    }

    @ViewBuilder private func medicationRows(_ number: Int) -> some View {
        let medications = rosie.todaySchedules.filter {
            rosie.content.mealForMedication($0, on: dayKey, excluding: rosie.withoutMeal) == number
        }
        if !medications.isEmpty {
            Text("Medikamente").font(.headline)
            PaperGroup {
                ForEach(Array(medications.enumerated()), id: \.element.id) { index, schedule in
                    if index > 0 { PaperDivider().padding(.leading, 16) }
                    let dose = rosie.dose(for: schedule)
                    let amount = RosieText.dose(amount: dose?.amount ?? schedule.amount, unit: dose?.unit ?? schedule.unit)
                    PaperRow(control: dose == nil ? .check(done: false, label: "\(schedule.name) jetzt als gegeben speichern") {
                        rosie.giveWithMeal(schedule, on: dayKey)
                        if let message = rosie.error { error = message; rosie.error = nil }
                    } : .doneMark, title: schedule.name, subtitle: "\(amount) · \(schedule.timeLabel)",
                             trailing: dose.map { "Gegeben um \(DayKey.time($0.givenAt))" })
                }
            }
            PaperFootnote("Der Kreis speichert die Gabe sofort, auch wenn du die Fütterung abbrichst. Korrekturen unter Medikamente. Offene Gaben bleiben in Heute.")
        }
    }

    private var timeLabel: String {
        guard let range = FeedingTimePicker.range(dayKey: dayKey, scheduled: scheduled) else { return "Uhrzeit" }
        return DayKey.string(range.lowerBound) != DayKey.string(range.upperBound) ? "Zeitpunkt" : "Uhrzeit"
    }

    /// „1 von 4 offen“ nach dieser Mahlzeit; nur mit geplanten Mahlzeiten.
    private func openAfter(_ day: FeedingDay) -> String? {
        guard let snapshot = rosie.reservationSnapshot(on: dayKey), !snapshot.open.isEmpty else { return nil }
        return "\(snapshot.open.count - 1) von \(snapshot.plan.mealCount) offen"
    }
}

/// Kalorien der Mahlzeit und Stand des Futtertags danach, mit Balken (bisher gefüttert in Tinte, diese Mahlzeit in
/// Rosies Farbe).
struct DFeedingBalance: View {
    let thisMeal: Double
    let before: Double
    let target: Double
    let afterLabel: String
    var openAfter: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            line("Diese Mahlzeit", RosieText.kcal(thisMeal), strong: true)
            GeometryReader { proxy in
                let width = proxy.size.width
                let first = min(1, max(0, before / target))
                let second = min(1 - first, max(0, thisMeal / target))
                HStack(spacing: 0) {
                    Rectangle().fill(Paper.ink).frame(width: width * first)
                    Rectangle().fill(PaperArea.rosie.color).frame(width: width * second)
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 8)
            .background(Paper.track)
            .clipShape(.capsule)
            .accessibilityHidden(true)
            line(afterLabel, "\(RosieText.number((before + thisMeal).rounded())) / \(RosieText.kcal(target))"
                 + (openAfter.map { " · \($0)" } ?? ""), strong: false)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Paper.card, in: .rect(cornerRadius: 22))
        .monospacedDigit()
    }

    private func line(_ label: String, _ value: String, strong: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).font(.subheadline).foregroundStyle(Paper.secondary).fixedSize()
                Spacer(minLength: 8)
                Text(value).font(strong ? .body.weight(.semibold) : .subheadline).fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.subheadline).foregroundStyle(Paper.secondary)
                Text(value).font(strong ? .body.weight(.semibold) : .subheadline)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Mengenzeile (Entscheidung 14): Name links, Menge daneben, „− | +“ als eine Kapsel rechts;
/// Tippen ±5 g, Halten in Einern. Bei großer Schrift stehen Menge und Kapsel unter dem Namen.
struct DGramRow: View {
    let name: String
    let kind: String
    let kcalPer100g: Double
    let locked: Bool
    @Binding var text: String
    let step: (Double) -> Void
    let unlock: (() -> Void)?
    /// Ersetzt die Zeile „Art · kcal“ (z. B. beim Wasser, das keine Kalorien hat).
    var note: String? = nil
    @ScaledMetric(relativeTo: .title3) private var fieldWidth = 58.0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                info.frame(maxWidth: .infinity, alignment: .leading)
                amount
                capsule
            }
            VStack(alignment: .leading, spacing: 8) {
                info
                HStack(spacing: 10) { amount; Spacer(minLength: 0); capsule }
            }
        }
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 10)
        .frame(minHeight: 64)
    }

    private var detail: String {
        if let note { return note }
        let grams = FeedingMath.grams(text) ?? 0
        return "\(RosieText.kind(kind)) · \(RosieText.kcal(grams * kcalPer100g / 100))"
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            if locked, let unlock {
                Button(action: unlock) {
                    Text("\(Image(systemName: "lock.fill")) Fixiert").font(.footnote).foregroundStyle(Paper.secondary)
                        .frame(minHeight: 28).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Löst die feste Menge und verwendet wieder den Vorschlag")
            } else {
                Text(detail).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
            }
        }
    }

    private var amount: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            TextField("0", text: $text)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .font(.title3.weight(.bold)).monospacedDigit()
                .frame(width: fieldWidth)
                .accessibilityLabel("\(name) in Gramm")
            Text("g").font(.subheadline).foregroundStyle(Paper.secondary)
        }
    }

    private var capsule: some View {
        PaperStepperCapsule(label: "\(name) um 5 g ändern", step: step)
    }
}

/// Wasser zur Mahlzeit (ohne Kalorien, gleicht kein Futter aus); gleiche Bedienung wie eine Futtermenge.
struct DWaterRow: View {
    @Binding var text: String
    let note: String
    let step: (Double) -> Void

    var body: some View {
        DGramRow(name: "Wasser", kind: "", kcalPer100g: 0, locked: false, text: $text, step: step, unlock: nil, note: note)
    }
}
