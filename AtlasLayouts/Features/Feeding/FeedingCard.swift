import SwiftUI

struct FeedingCard: View {
    let day: FeedingDay
    let feed: (UUID) -> Void
    var openFoodTitle = "Futterübersicht öffnen"
    let openFood: () -> Void
    var body: some View {
        Surface(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 35) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("FÜTTERUNG").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundStyle(Palette.blue)
                        Text(day.nextMeal?.name ?? "Heute erfasst").font(.system(size: 26, weight: .medium))
                        if day.nextMeal != nil {
                            Button(openFoodTitle, action: openFood).buttonStyle(.link).font(.system(size: 11))
                        }
                        if day.nextMeal == nil {
                            Text("Alle geplanten Mahlzeiten sind eingetragen.").font(.system(size: 12)).foregroundStyle(Palette.muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    FeedingTotal(consumed: day.consumed, target: day.targetKcal).frame(width: 235)
                }
                if let meal = day.nextMeal {
                    Divider()
                    VStack(spacing: 10) {
                        ForEach(day.foods) { food in
                            FeedingAmountRow(food: food, text: Binding(
                                get: { day.drafts[food.id] ?? "" },
                                set: { day.edit(foodID: food.id, text: $0) }
                            ), locked: day.locked.contains(food.id), unlock: { day.unlock(foodID: food.id) })
                        }
                    }
                    Divider()
                    HStack(alignment: .center, spacing: 20) {
                        VStack(alignment: .leading, spacing: 5) {
                            if day.canFeed {
                                Text("Diese Mahlzeit: \(DemoSession.number(day.draftKcal)) kcal")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Danach heute: \(DemoSession.number(day.consumed + day.draftKcal)) / \(DemoSession.number(day.targetKcal)) kcal")
                                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
                            } else {
                                Text("Bitte gültige Mengen von 0 bis 2.000 g eingeben; mindestens eine Menge muss größer als 0 sein.")
                                    .font(.system(size: 12)).foregroundStyle(Palette.orange)
                            }
                            Text("Vorschläge in 5-g-Schritten · manuelle Mengen bleiben erhalten")
                                .font(.system(size: 10)).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Button("Gefüttert") { feed(meal.id) }
                            .buttonStyle(.borderedProminent).controlSize(.large).disabled(!day.canFeed)
                    }
                }
                if day.nextMeal == nil {
                    Button(openFoodTitle, action: openFood).buttonStyle(.link).font(.system(size: 11))
                }
            }
        }
    }
}

private struct FeedingAmountRow: View {
    let food: FoodComponent
    @Binding var text: String
    let locked: Bool
    let unlock: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: food.kind == "dry" ? "circle.grid.2x2" : "takeoutbag.and.cup.and.straw")
                .font(.system(size: 19)).foregroundStyle(Palette.muted).frame(width: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(food.name).font(.system(size: 14, weight: .medium))
                Text("\(food.kind == "dry" ? "Trockenfutter" : food.kind == "wet" ? "Nassfutter" : food.kind) · \(DemoSession.number(food.kcalPer100g)) kcal / 100 g")
                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 15)
            if locked {
                Button(action: unlock) { Image(systemName: "lock.fill") }
                    .buttonStyle(.plain).foregroundStyle(Palette.blue)
                    .help("Manuelle Menge lösen und Vorschlag verwenden")
                    .accessibilityLabel("\(food.name): manuelle Menge lösen")
            }
            TextField("Gramm", text: $text)
                .textFieldStyle(.roundedBorder).font(.system(size: 17, weight: .medium))
                .multilineTextAlignment(.trailing).frame(width: 85)
                .accessibilityLabel("\(food.name) in Gramm")
            Text("g").font(.system(size: 12)).foregroundStyle(Palette.muted)
        }
    }
}

struct FeedingTotal: View {
    let consumed: Double
    let target: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(consumed <= target ? "Heute · noch \(DemoSession.number(target - consumed)) kcal" : "Heute · \(DemoSession.number(consumed - target)) kcal über Ziel")
                .font(.system(size: 11)).foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(DemoSession.number(consumed)).font(.system(size: 25, weight: .semibold)).monospacedDigit()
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
