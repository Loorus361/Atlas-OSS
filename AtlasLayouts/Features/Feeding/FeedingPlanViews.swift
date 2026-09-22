import SwiftUI

struct FeedingPlanSection: View {
    let workspace: FeedingWorkspace
    @State private var editing = false
    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Futterplan").font(.title2)
                    Spacer()
                    Button("Neuen Plan anlegen") { editing = true }.disabled(!workspace.writable)
                }
                ForEach(workspace.document.plans.sorted { $0.effectiveDate > $1.effectiveDate }) { plan in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ab \(plan.effectiveDate) · \(DemoSession.number(plan.targetKcal)) kcal · \(plan.mealCount) Mahlzeiten").font(.headline)
                        ForEach(plan.foods) { food in
                            Text("\(food.name) · \(DemoSession.number(food.calorieShare * 100)) % · \(DemoSession.number(food.kcalPer100g)) kcal / 100 g")
                                .font(.callout).foregroundStyle(Palette.muted)
                        }
                    }
                }
                if workspace.document.plans.isEmpty { Text("Noch kein Kalorienplan eingerichtet.").foregroundStyle(Palette.muted) }
            }
        }.sheet(isPresented: $editing) { FeedingPlanForm(workspace: workspace) }
    }
}

private struct PlanFoodDraft: Identifiable {
    var id: String = UUID().uuidString
    var name = ""
    var kind = "dry"
    var energy = ""
    var percent = ""
}

private struct FeedingPlanForm: View {
    let workspace: FeedingWorkspace
    @State private var effective = Date()
    @State private var target = ""
    @State private var mealCount = 3
    @State private var foods: [PlanFoodDraft] = []
    @State private var validation: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Neuer Futterplan").font(.title2)
            Text("Gilt ab dem gewählten Tag. Bereits angelegte Tage und Fütterungen behalten ihre Werte.").foregroundStyle(Palette.muted)
            HStack {
                DatePicker("Gültig ab", selection: $effective, displayedComponents: .date)
                Spacer()
                Stepper("\(mealCount) Mahlzeiten", value: $mealCount, in: 1...8)
            }
            HStack {
                Text("Tagesziel")
                TextField("kcal", text: $target).frame(width: 100).accessibilityLabel("Tagesziel in kcal")
                Text("kcal")
            }
            ScrollView {
                VStack(spacing: 16) {
                    ForEach($foods) { $food in
                        PlanFoodRow(food: $food) { foods.removeAll { $0.id == food.id } }
                    }
                }
            }.frame(maxHeight: 320)
            Button("Futtersorte hinzufügen") { foods.append(PlanFoodDraft()) }.disabled(foods.count >= 8)
            if let validation { Text(validation).foregroundStyle(.red).font(.callout) }
            HStack {
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Plan speichern", action: save).buttonStyle(.borderedProminent)
            }
        }.padding(26).frame(width: 760)
            .onAppear {
                effective = DayKey.calendar.date(byAdding: .day, value: 1, to: Date())!
                if let plan = workspace.document.plans.sorted(by: { $0.effectiveDate > $1.effectiveDate }).first {
                    target = String(plan.targetKcal).replacingOccurrences(of: ".", with: ","); mealCount = plan.mealCount
                    foods = plan.foods.map { PlanFoodDraft(id: $0.id, name: $0.name, kind: $0.kind, energy: String($0.kcalPer100g).replacingOccurrences(of: ".", with: ","), percent: String($0.calorieShare * 100).replacingOccurrences(of: ".", with: ",")) }
                } else { foods = [PlanFoodDraft()] }
            }
    }
    private func save() {
        do {
            guard let kcal = Double(target.replacingOccurrences(of: ",", with: ".")) else { throw FeedingFailure.invalid("Tagesziel als Zahl eingeben.") }
            let components = try foods.map { food in
                guard let energy = Double(food.energy.replacingOccurrences(of: ",", with: ".")),
                      let percent = Double(food.percent.replacingOccurrences(of: ",", with: ".")) else { throw FeedingFailure.invalid("Energie und Anteil als Zahlen eingeben.") }
                return FoodComponent(id: food.id, name: food.name.trimmingCharacters(in: .whitespacesAndNewlines), kind: food.kind, kcalPer100g: energy, calorieShare: percent / 100)
            }
            let plan = FeedingPlan(effectiveDate: DayKey.string(effective), targetKcal: kcal, mealCount: mealCount, foods: components)
            if workspace.savePlan(plan) { dismiss() } else { validation = workspace.error }
        } catch { validation = error.localizedDescription }
    }
}

private struct PlanFoodRow: View {
    @Binding var food: PlanFoodDraft
    let remove: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Futtername", text: $food.name)
                Picker("Art", selection: $food.kind) { Text("Trocken").tag("dry"); Text("Nass").tag("wet") }.frame(width: 170)
                Button("Entfernen", systemImage: "minus.circle", action: remove).labelStyle(.iconOnly)
            }
            HStack {
                TextField("kcal / 100 g", text: $food.energy).frame(width: 100).accessibilityLabel("Energiegehalt")
                Text("kcal / 100 g")
                Spacer()
                TextField("Anteil", text: $food.percent).frame(width: 70).accessibilityLabel("Kalorienanteil in Prozent")
                Text("% des Tagesziels")
            }.font(.callout)
            Divider()
        }.textFieldStyle(.roundedBorder)
    }
}
