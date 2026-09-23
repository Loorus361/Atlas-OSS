import SwiftUI

struct FeedingCard: View {
    let day: FeedingDay
    let feed: (UUID) -> Void
    var openFoodTitle = "Futterübersicht öffnen"
    var showsFoodLink = true
    let openFood: () -> Void
    var body: some View {
        Surface(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 14) {
                            Label("FÜTTERUNG", systemImage: "fork.knife")
                                .font(.system(size: 11, weight: .semibold)).tracking(1).foregroundStyle(Palette.blue)
                            if showsFoodLink {
                            Button(action: openFood) { Image(systemName: "arrow.up.right") }
                                .buttonStyle(.plain).foregroundStyle(Palette.blue)
                                .help(openFoodTitle).accessibilityLabel(openFoodTitle)
                            }
                        }
                        Text(day.nextMeal?.name ?? "Für heute erfasst").font(.system(size: 25, weight: .semibold))
                        Text(day.nextMeal == nil ? "Alle geplanten Mahlzeiten sind eingetragen." : "\(day.open.count) \(day.open.count == 1 ? "Mahlzeit offen" : "Mahlzeiten offen")")
                            .font(.callout).foregroundStyle(Palette.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    FeedingTotal(consumed: day.consumed, target: day.targetKcal).frame(width: 225)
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
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Palette.blue)
                        Text("Manuelle Mengen bleiben fest. Die übrigen Mengen passen sich an.")
                            .foregroundStyle(Palette.muted)
                        Spacer(minLength: 0)
                        if !day.locked.isEmpty {
                            Button("Alles zurücksetzen") { day.resetSuggestions() }
                                .buttonStyle(AtlasButtonStyle(compact: true))
                        }
                    }.font(.caption)
                    Divider()
                    HStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 5) {
                            if day.canFeed {
                                Text("Diese Mahlzeit: \(DemoSession.number(day.draftKcal.rounded())) kcal")
                                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                                Text("Nach dem Bestätigen: \(DemoSession.number((day.consumed + day.draftKcal).rounded())) / \(DemoSession.number(day.targetKcal.rounded())) kcal heute")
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
        .padding(12)
        .background(locked ? Palette.blue.opacity(0.045) : Palette.canvas, in: .rect(cornerRadius: 10))
    }
    private var identity: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(food.name).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: true, vertical: false)
            Text(food.kind == "wet" ? "Nassfutter" : "Trockenfutter")
                .font(.caption).foregroundStyle(Palette.muted)
            Label("Empfehlung: \(DemoSession.number(suggested)) g · \(locked ? "Manuell fixiert" : "Automatisch")",
                  systemImage: locked ? "lock.fill" : "arrow.triangle.2.circlepath")
                .font(.caption).foregroundStyle(locked ? Palette.blue : Palette.muted)
        }
    }
    private var controls: some View {
        HStack(spacing: 6) {
            ForEach([-10, -1], id: \.self) { delta in adjustButton(delta) }
            TextField("Gramm", text: $text)
                .textFieldStyle(.roundedBorder).font(.system(size: 18, weight: .semibold)).monospacedDigit()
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

struct FeedingTotal: View {
    let consumed: Double
    let target: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(consumed <= target ? "Heute bestätigt" : "Heute bestätigt · über Tagesziel")
                .font(.system(size: 11)).foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(DemoSession.number(consumed.rounded())).font(.system(size: 25, weight: .semibold)).monospacedDigit()
                Text("/ \(DemoSession.number(target)) kcal").font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
            ProgressView(value: min(consumed, target), total: target).tint(Palette.blue)

        }
    }
}

struct FeedingEntrySheet: View {
    let session: DemoSession
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Fütterung · Beispieldaten").font(.headline)
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            FeedingCard(day: session.feeding, feed: session.feed, openFoodTitle: "Schließen", openFood: { dismiss() })
        }.padding(24).frame(width: 730)
    }
}
