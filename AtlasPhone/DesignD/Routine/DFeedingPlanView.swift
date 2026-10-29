import SwiftUI

struct DFeedingPlanView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    @State private var draft = FeedingPlanDraft(plan: nil)
    @State private var effective = Date.now
    @State private var expectedPlans: [FeedingPlan] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        PaperSheet(kicker: "Rosie · Fütterung", title: "Futterplan", closeLabel: "Abbrechen") {
            PaperGroup {
                PaperFieldRow("Tagesziel (kcal)") { TextField("kcal", text: $draft.target).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                PaperFieldRow("Mahlzeiten") { Stepper("\(draft.mealCount)", value: $draft.mealCount, in: 1...8) }
                PaperFieldRow("Gültig ab") {
                    DatePicker("Gültig ab", selection: $effective, in: (DayKey.date(rosie.today) ?? .now)..., displayedComponents: .date).labelsHidden()
                }
            }
            ForEach($draft.foods) { $food in
                PaperGroup {
                    TextField("Futtersorte", text: $food.name).padding(16)
                    PaperFieldRow("Art") {
                        Picker("Art", selection: $food.kind) { Text("Trocken").tag("dry"); Text("Nass").tag("wet") }.labelsHidden()
                    }
                    PaperFieldRow("kcal / 100 g") { TextField("Energie", text: $food.energy).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    PaperFieldRow("Anteil (%)") {
                        TextField("Anteil", text: Binding(get: { food.percent }, set: { draft.changePercent(id: food.id, text: $0) }))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    if let grams = draft.preview[food.id] { PaperFieldRow("Pro Tag") { Text("≈ \(RosieText.number(grams)) g") } }
                    Button("Futtersorte entfernen", role: .destructive) { draft.remove(id: food.id) }
                        .disabled(draft.foods.count <= 1).padding(16)
                }
            }
            Button("Futtersorte hinzufügen", systemImage: "plus") { draft.foods.append(PlanFoodDraft()) }
                .disabled(draft.foods.count >= 8).frame(minHeight: 44)
            PaperGroup {
                PaperFieldRow("Wasser pro Tag (g)") {
                    TextField("keins", text: $draft.water).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .accessibilityLabel("Wasser pro Tag in Gramm")
                }
            }
            PaperFootnote("Zusätzlich zum Futter, ohne Kalorien. Wird wie das Futter auf die Mahlzeiten verteilt; leer lassen für kein Wasser.")
            PaperFootnote("Bereits gefütterte Mengen und ihre damaligen Energiewerte bleiben erhalten. Richtzeiten werden getrennt eingestellt.")
            let future = expectedPlans.filter { $0.effectiveDate > rosie.today }
            if !future.isEmpty {
                PaperGroup {
                    ForEach(future) { plan in
                        Button("Geplanten Stand ab \(DayKey.display(plan.effectiveDate)) bearbeiten") {
                            draft = FeedingPlanDraft(plan: plan); effective = DayKey.date(plan.effectiveDate) ?? .now
                        }.padding(16)
                    }
                }
            }
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: rosie.store == nil) { save() }
        }
        .presentationDetents([.large])
        .environment(\.timeZone, DayKey.calendar.timeZone)
        .feedingErrorAlert($error)
        .onAppear {
            guard !loaded else { return }; loaded = true
            expectedPlans = rosie.content.plans
            draft = FeedingPlanDraft(plan: FeedingDayDerivation.plan(on: rosie.today, from: expectedPlans))
        }
    }

    private func save() {
        do {
            let plan = try draft.plan(effectiveDate: DayKey.string(effective))
            if rosie.perform({ try rosie.openStore().savePlan(plan, expectedPlans: expectedPlans) }) { dismiss() }
            else { error = rosie.error; rosie.error = nil }
        } catch { self.error = error.localizedDescription }
    }
}
