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
    @State private var validation: String?
    @State private var customDate = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text(source == nil ? "Futterplan einrichten" : "Futterplan bearbeiten")
                    .font(.system(size: 25, weight: .semibold))
                Text("Tagesziel und Aufteilung auf die Futtersorten.").foregroundStyle(Palette.muted)
            }
            HStack(alignment: .top, spacing: 30) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tagesziel").font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TextField("800", text: $draft.target).font(.system(size: 30, weight: .semibold))
                            .monospacedDigit().frame(width: 116).modifier(AtlasInput()).accessibilityLabel("Tagesziel in kcal")
                        Text("kcal / Tag").foregroundStyle(Palette.muted)
                    }
                }
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mahlzeiten pro Tag").font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                    HStack(spacing: 16) {
                        Button { draft.mealCount -= 1 } label: { Image(systemName: "minus") }
                            .disabled(draft.mealCount <= 1).accessibilityLabel("Eine Mahlzeit weniger")
                        Text("\(draft.mealCount)").font(.system(size: 30, weight: .semibold)).monospacedDigit().frame(width: 32)
                        Button { draft.mealCount += 1 } label: { Image(systemName: "plus") }
                            .disabled(draft.mealCount >= 8).accessibilityLabel("Eine Mahlzeit mehr")
                    }.buttonStyle(AtlasButtonStyle()).frame(height: 56)
                }
            }.padding(20).background(Palette.canvas, in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Aufteilung der Kalorien").font(.headline)
                    Spacer()
                    Text("Automatischer Ausgleich").font(.callout).foregroundStyle(Palette.muted)
                }
                ScrollView {
                    VStack(spacing: 16) {
                        ForEach($draft.foods) { $food in
                            PlanFoodRow(food: $food, preview: draft.preview[food.id],
                                changePercent: { draft.changePercent(id: food.id, text: $0) },
                                remove: { draft.remove(id: food.id) }, canRemove: draft.foods.count > 1)
                        }
                    }
                }.frame(height: min(300, CGFloat(draft.foods.count) * 136))
                Button("Futtersorte hinzufügen", systemImage: "plus") { draft.foods.append(PlanFoodDraft()) }
                    .buttonStyle(.plain).foregroundStyle(Palette.blue).disabled(draft.foods.count >= 8)
            }
            HStack(spacing: 12) {
                Text("Gültig ab").foregroundStyle(Palette.muted)
                Picker("Gültig ab", selection: Binding(get: { effectiveChoice }, set: setEffectiveChoice)) {
                    Text("Heute").tag(0)
                    Text("Morgen").tag(1)
                    Text("Datum wählen").tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 280)
                if effectiveChoice == 2 {
                    AtlasDateButton(date: $effective, lowerBound: DayKey.date(workspace.today))
                }
                Spacer(minLength: 0)
            }
            if let validation { Text(validation).foregroundStyle(.red).font(.callout) }
            Divider()
            HStack {
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(AtlasButtonStyle())
                Spacer()
                Text("Bereits Gefüttertes bleibt erhalten.").font(.caption).foregroundStyle(Palette.muted)
                Button("Plan speichern", action: save).buttonStyle(AtlasButtonStyle(prominent: true))
            }
        }.padding(26).frame(width: 740)
        .onAppear {
            effective = DayKey.date(max(source?.effectiveDate ?? workspace.today, workspace.today))!
            draft = FeedingPlanDraft(plan: source)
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
            if workspace.savePlan(try draft.plan(effectiveDate: DayKey.string(effective))) { dismiss() }
            else { validation = workspace.error; workspace.clearError() }
        } catch { validation = error.localizedDescription }
    }
}

private struct PlanFoodRow: View {
    @Binding var food: PlanFoodDraft
    let preview: Double?
    let changePercent: (String) -> Void
    let remove: () -> Void
    let canRemove: Bool
    @State private var details = false
    private var color: Color { food.kind == "wet" ? Palette.green : Palette.blue }
    private var share: Binding<Double> {
        Binding(get: { min(100, max(0, FeedingPlanDraft.number(food.percent) ?? 0)) },
                set: { changePercent(FeedingMath.text($0.rounded())) })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Circle().fill(color).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 4) {
                    Text(food.name.isEmpty ? "Neue Futtersorte" : food.name).font(.headline)
                    Text(preview.map { "≈ \(DisplayFormat.number($0)) g pro Tag" } ?? "Futterdetails ergänzen")
                        .font(.callout).foregroundStyle(Palette.muted)
                }
                Spacer()
                TextField("Anteil", text: Binding(get: { food.percent }, set: { changePercent($0) }))
                    .font(.system(size: 23, weight: .semibold)).monospacedDigit().multilineTextAlignment(.trailing)
                    .frame(width: 76).modifier(AtlasInput()).accessibilityLabel("\(food.name) Kalorienanteil in Prozent")
                Text("%").font(.title3).foregroundStyle(Palette.muted)
            }
            Slider(value: share, in: 0...100).tint(color).accessibilityLabel("\(food.name) Anteil")
            DisclosureGroup("Futterdetails", isExpanded: $details) {
                HStack(spacing: 10) {
                    TextField("Futtername", text: $food.name).modifier(AtlasInput()).accessibilityLabel("Futtername")
                    Picker("Art", selection: $food.kind) { Text("Trocken").tag("dry"); Text("Nass").tag("wet") }.labelsHidden().frame(width: 95)
                    TextField("Energie", text: $food.energy).frame(width: 66).modifier(AtlasInput()).accessibilityLabel("\(food.name) kcal pro 100 g")
                    Text("kcal / 100 g").font(.caption).foregroundStyle(Palette.muted)
                    Button("Entfernen", systemImage: "trash", action: remove).labelStyle(.iconOnly)
                        .buttonStyle(.borderless).disabled(!canRemove).accessibilityLabel("\(food.name) entfernen")
                }.padding(.top, 10)
            }.font(.caption).foregroundStyle(Palette.muted).accessibilityLabel("\(food.name): Futterdetails")
            Divider().padding(.top, 4)
        }.onAppear { details = food.name.isEmpty }
    }
}
