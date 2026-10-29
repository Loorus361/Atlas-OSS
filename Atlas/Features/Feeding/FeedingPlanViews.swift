import SwiftUI

struct FeedingPlanSection: View {
    let workspace: FeedingWorkspace
    @State private var request: PlanEditRequest?
    private var futurePlans: [FeedingPlan] { workspace.document.plans.filter { $0.effectiveDate > workspace.today }.sorted { $0.effectiveDate < $1.effectiveDate } }
    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("Futterplan", systemImage: "slider.horizontal.3").font(.title2.weight(.semibold))
                    Spacer()
                    Button(workspace.currentPlan == nil ? "Futterplan einrichten" : "Plan bearbeiten", systemImage: "pencil") {
                        request = PlanEditRequest(source: workspace.currentPlan)
                    }.buttonStyle(AtlasButtonStyle()).disabled(!workspace.writable)
                }
                if let plan = workspace.currentPlan {
                    FeedingPlanSummary(plan: plan)
                } else { Text("Noch kein Kalorienplan eingerichtet.").foregroundStyle(Palette.muted) }
                ForEach(futurePlans) { plan in
                    Divider()
                    HStack {
                        Text("Geplante Änderung ab \(DayKey.display(plan.effectiveDate))").font(.headline)
                        Spacer()
                        Button("Bearbeiten") { request = PlanEditRequest(source: plan) }.buttonStyle(AtlasButtonStyle(compact: true))
                    }
                    FeedingPlanSummary(plan: plan)
                }
            }
        }.sheet(item: $request) { FeedingPlanForm(workspace: workspace, source: $0.source) }
    }
}

private struct PlanEditRequest: Identifiable {
    let id = UUID()
    let source: FeedingPlan?
}

private struct FeedingPlanSummary: View {
    let plan: FeedingPlan
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(DisplayFormat.number(plan.targetKcal)) kcal am Tag · \(plan.mealCount) Mahlzeiten")
                .font(.headline)
            if let water = plan.waterGrams {
                Text("Dazu \(DisplayFormat.number(water)) g Wasser am Tag").font(.callout).foregroundStyle(Palette.muted)
            }
            ForEach(plan.foods) { food in
                HStack {
                    Text(food.name)
                    Spacer()
                    Text("\(DisplayFormat.number(food.calorieShare * 100)) %").fontWeight(.semibold).frame(width: 55, alignment: .trailing)
                    Text("\(DisplayFormat.number(food.kcalPer100g)) kcal / 100 g")
                        .foregroundStyle(Palette.muted).frame(width: 150, alignment: .trailing)
                }.font(.callout)
            }
        }
    }
}

private struct FeedingPlanForm: View {
    let workspace: FeedingWorkspace
    let source: FeedingPlan?
    @State private var effective = Date()
    @State private var draft = FeedingPlanDraft(plan: nil)
    @State private var expectedPlans: [FeedingPlan] = []
    @State private var validation: String?
    @State private var customDate = false
    /// Der künftige Ausgangsplan ist inzwischen entfallen; Speichern würde einen anderen Stand überschreiben.
    @State private var stale = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        FormSheet(title: source == nil ? "Futterplan einrichten" : "Futterplan bearbeiten",
                  width: 520, height: 640, validation: validation, primaryTitle: "Plan speichern", primaryDisabled: stale,
                  note: "Bereits Gefüttertes bleibt erhalten.", primary: save) {
            Section {
                LabeledContent("Tagesziel") {
                    HStack(spacing: 6) {
                        TextField("Tagesziel", text: $draft.target, prompt: Text("800"))
                            .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 80)
                            .accessibilityLabel("Tagesziel in kcal")
                        Text("kcal").foregroundStyle(Palette.muted)
                    }
                }
                Picker("Mahlzeiten pro Tag", selection: $draft.mealCount) {
                    // Five meals cover daily use; older plans with more stay selectable.
                    ForEach(1...max(5, draft.mealCount), id: \.self) { Text("\($0)").monospacedDigit().tag($0) }
                }.pickerStyle(.segmented)
            }
            ForEach($draft.foods) { $food in
                PlanFoodSection(food: $food, preview: draft.preview[food.id],
                    changePercent: { draft.changePercent(id: food.id, text: $0) },
                    remove: { draft.remove(id: food.id) }, canRemove: draft.foods.count > 1)
            }
            Section {
                Button("Futtersorte hinzufügen", systemImage: "plus") { draft.foods.append(PlanFoodDraft()) }
                    .disabled(draft.foods.count >= 8)
            } footer: {
                Text("Die Anteile gleichen sich automatisch auf 100 % aus.").foregroundStyle(Palette.muted)
            }
            Section {
                LabeledContent("Wasser pro Tag") {
                    HStack(spacing: 6) {
                        TextField("Wasser", text: $draft.water, prompt: Text("keins"))
                            .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 80)
                            .accessibilityLabel("Wasser pro Tag in Gramm")
                        Text("g").foregroundStyle(Palette.muted)
                    }
                }
            } footer: {
                Text("Zusätzlich zum Futter, ohne Kalorien. Wird wie das Futter auf die Mahlzeiten verteilt.").foregroundStyle(Palette.muted)
            }
            Section {
                Picker("Gültig ab", selection: Binding(get: { effectiveChoice }, set: setEffectiveChoice)) {
                    Text("Heute").tag(0)
                    Text("Morgen").tag(1)
                    Text("Datum").tag(2)
                }.pickerStyle(.segmented)
                if effectiveChoice == 2 {
                    LabeledContent("Datum") { AtlasDateButton(date: $effective, lowerBound: DayKey.date(workspace.today)) }
                }
            }
        }
        .onAppear {
            effective = DayKey.date(max(source?.effectiveDate ?? workspace.today, workspace.today))!
            // Entwurf und Vergleichsstand aus demselben gespeicherten Stand (der Arbeitsstand kann während eines
            // Abgleichs noch älter sein, z. B. ohne nachgeladenes Wasser).
            expectedPlans = workspace.planBaseline()
            do { draft = FeedingPlanDraft(plan: try workspace.planForEditing(source, baseline: expectedPlans)) }
            catch { draft = FeedingPlanDraft(plan: source); stale = true; validation = error.localizedDescription }
        }
    }
    private var effectiveChoice: Int {
        if customDate { return 2 }
        let key = DayKey.string(effective)
        if key == workspace.today { return 0 }
        if key == DayKey.string(DayKey.calendar.date(byAdding: .day, value: 1, to: DayKey.date(workspace.today)!)!) { return 1 }
        return 2
    }
    private func setEffectiveChoice(_ choice: Int) {
        customDate = choice == 2
        if choice != 2 { effective = DayKey.calendar.date(byAdding: .day, value: choice, to: DayKey.date(workspace.today)!)! }
    }
    private func save() {
        do {
            if workspace.savePlan(try draft.plan(effectiveDate: DayKey.string(effective)), expectedPlans: expectedPlans) { dismiss() }
            else { validation = workspace.error; workspace.clearError() }
        } catch { validation = error.localizedDescription }
    }
}

/// One food of the plan; all details stay visible while editing.
private struct PlanFoodSection: View {
    @Binding var food: PlanFoodDraft
    let preview: Double?
    let changePercent: (String) -> Void
    let remove: () -> Void
    let canRemove: Bool
    private var color: Color { food.kind == "wet" ? Palette.green : Palette.blue }
    private var share: Binding<Double> {
        Binding(get: { min(100, max(0, FeedingPlanDraft.number(food.percent) ?? 0)) },
                set: { changePercent(FeedingMath.text($0.rounded())) })
    }
    var body: some View {
        Section {
            TextField("Name", text: $food.name, prompt: Text("Futtername"))
            Picker("Art", selection: $food.kind) { Text("Trocken").tag("dry"); Text("Nass").tag("wet") }
                .pickerStyle(.segmented)
            LabeledContent("Energie") {
                HStack(spacing: 6) {
                    TextField("Energie", text: $food.energy).labelsHidden()
                        .multilineTextAlignment(.trailing).monospacedDigit().frame(width: 70)
                        .accessibilityLabel("\(food.name) kcal pro 100 g")
                    Text("kcal / 100 g").foregroundStyle(Palette.muted)
                }
            }
            LabeledContent("Anteil") {
                HStack(spacing: 10) {
                    Slider(value: share, in: 0...100).tint(color).labelsHidden()
                        .accessibilityLabel("\(food.name) Anteil")
                    TextField("Anteil", text: Binding(get: { food.percent }, set: { changePercent($0) }))
                        .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 52)
                        .accessibilityLabel("\(food.name) Kalorienanteil in Prozent")
                    Text("%").foregroundStyle(Palette.muted)
                }
            }
            LabeledContent("Menge pro Tag") {
                Text(preview.map { "≈ \(DisplayFormat.number($0)) g" } ?? "–").monospacedDigit()
            }
        } header: {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(food.name.isEmpty ? "Neue Futtersorte" : food.name)
                Spacer()
                Button("Entfernen", systemImage: "trash", role: .destructive, action: remove)
                    .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(!canRemove)
                    .help("Futtersorte entfernen").accessibilityLabel("\(food.name) entfernen")
            }
        }
    }
}
