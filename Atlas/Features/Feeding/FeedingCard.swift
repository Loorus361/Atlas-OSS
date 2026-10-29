import SwiftUI

struct FeedingCard: View {
    let day: FeedingDay
    /// Futtertag der Karte; bis 04:00 der Vortag (Issue #61). Dann wird er sichtbar gekennzeichnet.
    let dayKey: String
    let today: String
    let feed: (UUID) -> Void
    private var isPreviousDay: Bool { dayKey != today }
    private var dayWord: String { isPreviousDay ? "gestern" : "heute" }
    var body: some View {
        Surface(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        heading.frame(maxWidth: .infinity, alignment: .leading)
                        FeedingTotal(consumed: day.consumed, target: day.targetKcal, dayWord: dayWord).frame(width: 225)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        heading
                        FeedingTotal(consumed: day.consumed, target: day.targetKcal, dayWord: dayWord)
                    }
                }
                if let meal = day.nextMeal {
                    Divider()
                    VStack(spacing: 10) {
                        ForEach(day.foods) { food in
                            FeedingAmountRow(food: food, text: Binding(
                                get: { day.drafts[food.id] ?? "" },
                                set: { day.edit(foodID: food.id, text: $0) }
                            ), suggested: day.suggestions[food.id] ?? 0,
                            locked: day.locked.contains(food.id),
                            unlock: { day.unlock(foodID: food.id) },
                            adjust: { day.adjust(foodID: food.id, by: $0) })
                        }
                        if let target = day.waterTarget {
                            FeedingWaterRow(text: Binding(get: { day.waterDraft }, set: { day.editWater(text: $0) }),
                                            suggested: day.waterSuggestion, given: day.waterGiven, target: target,
                                            dayWord: dayWord, adjust: { day.adjustWater(by: $0) })
                        }
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Palette.blue)
                        Text("Manuelle Mengen bleiben fest. Die übrigen Mengen passen sich an.")
                            .foregroundStyle(Palette.muted)
                        Spacer(minLength: 0)
                    }.font(.caption)
                    Divider()
                    HStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 5) {
                            if day.canFeed {
                                Text("Diese Mahlzeit: \(DisplayFormat.number(day.draftKcal.rounded())) kcal")
                                    .font(.headline).monospacedDigit()
                                Text("Nach dem Bestätigen: \(DisplayFormat.number((day.consumed + day.draftKcal).rounded())) / \(DisplayFormat.number(day.targetKcal.rounded())) kcal \(dayWord)")
                                    .font(.caption).foregroundStyle(Palette.muted)
                            } else {
                                Text(day.draftKcal == 0 ? "Keine weitere Menge empfohlen. Bei Bedarf eine tatsächliche Menge eingeben." : "Mengen von 0 bis 2.000 g eingeben; mindestens eine Menge muss größer als 0 sein.")
                                    .font(.callout).foregroundStyle(Palette.orange)
                            }
                        }
                        Spacer(minLength: 0)
                        Button { feed(meal.id) } label: { Label("Gefüttert", systemImage: "checkmark") }
                            .buttonStyle(AtlasButtonStyle(prominent: true)).disabled(!day.canFeed)
                    }
                }
            }
        }
    }
    private var heading: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("FÜTTERUNG", systemImage: "fork.knife")
                .font(.caption.weight(.semibold)).tracking(0.8).foregroundStyle(Palette.blue)
            Text(day.nextMeal?.name ?? "Für \(dayWord) erfasst").font(.title2.weight(.semibold))
            if isPreviousDay {
                Label("Zählt bis 4 Uhr für gestern, \(DayKey.display(dayKey))", systemImage: "moon")
                    .font(.callout).foregroundStyle(Palette.blue)
            }
            Text(day.nextMeal == nil ? "Alle geplanten Mahlzeiten sind eingetragen." : "\(day.open.count) \(day.open.count == 1 ? "Mahlzeit offen" : "Mahlzeiten offen")")
                .font(.callout).foregroundStyle(Palette.muted)
        }
    }
}

private struct FeedingAmountRow: View {
    let food: FoodComponent
    @Binding var text: String
    let suggested: Double
    let locked: Bool
    let unlock: () -> Void
    let adjust: (Double) -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { identity; Spacer(minLength: 12); controls }
            VStack(alignment: .leading, spacing: 12) { identity; controls }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(locked ? Palette.blue.opacity(0.045) : Palette.fill, in: .rect(cornerRadius: 10))
    }
    private var identity: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(food.name).font(.headline).fixedSize(horizontal: true, vertical: false)
            Text(food.kind == "wet" ? "Nassfutter" : "Trockenfutter")
                .font(.caption).foregroundStyle(Palette.muted)
            Label("Empfehlung: \(DisplayFormat.number(suggested)) g · \(locked ? "Manuell fixiert" : "Automatisch")",
                  systemImage: locked ? "lock.fill" : "arrow.triangle.2.circlepath")
                .font(.caption).foregroundStyle(locked ? Palette.blue : Palette.muted)
        }
    }
    private var controls: some View {
        HStack(spacing: 6) {
            ForEach([-10, -1], id: \.self) { delta in adjustButton(delta) }
            TextField("Gramm", text: $text)
                .textFieldStyle(.roundedBorder).font(.title3.weight(.semibold)).monospacedDigit()
                .multilineTextAlignment(.trailing).frame(width: 76)
                .accessibilityLabel("\(food.name) in Gramm")
            Text("g").foregroundStyle(Palette.muted).padding(.trailing, 4)
            ForEach([1, 10], id: \.self) { delta in adjustButton(delta) }
            Button(action: unlock) { Image(systemName: "arrow.counterclockwise").frame(width: 14) }
                .buttonStyle(AtlasButtonStyle(compact: true)).disabled(!locked)
                .help("Manuelle Menge lösen und Vorschlag verwenden")
                .accessibilityLabel("\(food.name): Vorschlag verwenden")
        }.fixedSize()
    }
    private func adjustButton(_ delta: Int) -> some View {
        Button(delta > 0 ? "+\(delta)" : "−\(-delta)") { adjust(Double(delta)) }
            .buttonStyle(AtlasButtonStyle(compact: true))
            .accessibilityLabel("\(delta > 0 ? "+" : "")\(delta) Gramm \(food.name)")
    }
}

/// Wasser zur Mahlzeit: ohne Kalorien, gleicht keine Futtermenge aus.
private struct FeedingWaterRow: View {
    @Binding var text: String
    let suggested: Double
    let given: Double
    let target: Double
    let dayWord: String
    let adjust: (Double) -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { identity; Spacer(minLength: 12); controls }
            VStack(alignment: .leading, spacing: 12) { identity; controls }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Palette.fill, in: .rect(cornerRadius: 10))
    }
    private var identity: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Wasser").font(.headline)
            Text("Ohne Kalorien · \(DisplayFormat.number(given)) / \(DisplayFormat.number(target)) g \(dayWord)")
                .font(.caption).foregroundStyle(Palette.muted).monospacedDigit()
            Label("Empfehlung: \(DisplayFormat.number(suggested)) g", systemImage: "drop")
                .font(.caption).foregroundStyle(Palette.muted)
        }
    }
    private var controls: some View {
        HStack(spacing: 6) {
            ForEach([-10, -1], id: \.self) { delta in adjustButton(delta) }
            TextField("Gramm", text: $text)
                .textFieldStyle(.roundedBorder).font(.title3.weight(.semibold)).monospacedDigit()
                .multilineTextAlignment(.trailing).frame(width: 76)
                .accessibilityLabel("Wasser in Gramm")
            Text("g").foregroundStyle(Palette.muted).padding(.trailing, 4)
            ForEach([1, 10], id: \.self) { delta in adjustButton(delta) }
            // Platzhalter in Breite des Lösen-Knopfs der Futterzeilen, damit die Felder untereinander stehen.
            Color.clear.frame(width: 30, height: 1)
        }.fixedSize()
    }
    private func adjustButton(_ delta: Int) -> some View {
        Button(delta > 0 ? "+\(delta)" : "−\(-delta)") { adjust(Double(delta)) }
            .buttonStyle(AtlasButtonStyle(compact: true))
            .accessibilityLabel("\(delta > 0 ? "+" : "")\(delta) Gramm Wasser")
    }
}

struct FeedingTotal: View {
    let consumed: Double
    let target: Double
    var dayWord = "heute"
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(dayWord.capitalized) bestätigt\(consumed <= target ? "" : " · über Tagesziel")")
                .font(.caption).foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(DisplayFormat.number(consumed.rounded())).font(.title2.weight(.semibold)).monospacedDigit()
                Text("/ \(DisplayFormat.number(target)) kcal").font(.callout).foregroundStyle(Palette.muted)
            }
            ProgressView(value: min(consumed, target), total: target).tint(Palette.blue)

        }
    }
}
