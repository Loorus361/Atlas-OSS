import SwiftUI

struct ActiveFeedingSection: View {
    let workspace: FeedingWorkspace
    let navigate: (WorkspacePage) -> Void
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        if let day = workspace.activeDay {
            FeedingCard(day: day, dayKey: workspace.activeKey, today: workspace.today, feed: workspace.feed)
            if day.nextMeal == nil {
                Button("Zusätzliche Fütterung erfassen") { workspace.extraMeal() }.buttonStyle(AtlasButtonStyle())
            }
        } else if workspace.isToday {
            Surface {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Fütterung einrichten").font(.title2.weight(.semibold))
                    Text(workspace.dayIssue ?? "Übernimm die Historie aus Rosies Tagebuch oder lege einen Futterplan an.").foregroundStyle(Palette.muted)
                    HStack {
                        Button("Daten übernehmen") { openSettings() }.buttonStyle(AtlasButtonStyle(prominent: true))
                        Button("Futterplan öffnen") { navigate(.rosie(.feeding)) }.buttonStyle(AtlasButtonStyle())
                    }
                }
            }
        }
    }
}

/// Day navigation for the history page, placed in the window toolbar.
struct FeedingDayNavigation: ToolbarContent {
    let workspace: FeedingWorkspace
    private var date: Binding<Date> {
        Binding(get: { DayKey.date(workspace.selectedDay)! }, set: { workspace.select(DayKey.string($0)) })
    }
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            ControlGroup {
                Button("Vorheriger Tag", systemImage: "chevron.left") { move(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Nächster Tag", systemImage: "chevron.right") { move(1) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                    .disabled(workspace.isToday)
            }
            AtlasDateButton(date: date, upperBound: DayKey.date(workspace.today), plain: true)
            Button("Heute") { workspace.select(workspace.today) }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(workspace.isToday)
        }
    }
    private func move(_ step: Int) {
        if let value = DayKey.calendar.date(byAdding: .day, value: step, to: date.wrappedValue) {
            workspace.select(DayKey.string(value))
        }
    }
}

struct FeedingDayHistory: View {
    let workspace: FeedingWorkspace
    @State private var correction: HistoryMeal?
    @State private var removal: HistoryMeal?
    @State private var adding = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(workspace.isToday ? "Mahlzeiten heute" : "Mahlzeiten").font(.title2.weight(.semibold))
                Spacer()
                Button("Fütterung nachtragen", systemImage: "plus") { adding = true }
                    .buttonStyle(AtlasButtonStyle(compact: true)).disabled(!workspace.writable)
            }
            ForEach(workspace.historyFeedingDays, id: \.self) { key in
                meals(on: key)
            }
            if let issue = workspace.dayIssue { Text(issue).font(.callout).foregroundStyle(Palette.muted) }
        }
        .confirmationDialog("Fütterung zurücknehmen?", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }), titleVisibility: .visible) {
            Button("Fütterung zurücknehmen", role: .destructive) { if let removal { _ = workspace.removeMeal(removal.meal, on: removal.day) }; removal = nil }
        } message: {
            Text(removal.map { workspace.duplicateMeals.contains($0.meal.id) } == true
                 ? "Dieser Eintrag wird entfernt. Der andere Eintrag für diese Mahlzeit bleibt erhalten."
                 : "Die gespeicherten Mengen und die Uhrzeit dieser Fütterung werden entfernt. Die Mahlzeit wird wieder geöffnet. Medikamentengaben und andere Fütterungen bleiben erhalten.")
        }
        .sheet(item: $correction) { item in MealCorrectionForm(workspace: workspace, meal: item.meal, dayKey: item.day) }
        .sheet(isPresented: $adding) { FeedingBackfillForm(workspace: workspace) }
    }

    /// Fütterungen eines Futtertags. Zwischen 0 und 4 Uhr steht für heute zuerst der laufende Futtertag
    /// (gekennzeichnet wie die Fütterungskarte), danach – nur falls vorhanden – für den Kalendertag gezählte.
    @ViewBuilder private func meals(on key: String) -> some View {
        let primary = key == workspace.historyFeedingDays.first
        let completed = workspace.historyDay(key)?.completed
        if key != workspace.selectedDay {
            Label("Zählt bis 4 Uhr für gestern, \(DayKey.display(key))", systemImage: "moon")
                .font(.callout).foregroundStyle(Palette.blue)
        } else if !primary, completed?.isEmpty == false {
            Text("Für heute, \(DayKey.display(key))").font(.headline).padding(.top, 6)
        }
        if let completed {
            if completed.isEmpty && primary { Text("Keine Fütterungen für diesen Tag erfasst.").foregroundStyle(Palette.muted) }
            ForEach(completed) { meal in card(meal, on: key) }
        } else if let archive = workspace.archive, !archive.meals(on: key).isEmpty {
            ForEach(archive.meals(on: key)) { meal in ImportedMealCard(meal: meal) }
        } else if primary {
            Text("Keine Fütterungen für diesen Tag erfasst.").foregroundStyle(Palette.muted)
        }
    }

    private func card(_ meal: MealRecord, on key: String) -> some View {
        Surface(padding: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(meal.recordedAt.map { DayKey.time($0, on: key) } ?? meal.time) · \(meal.name)").font(.headline)
                    ForEach(meal.portions, id: \.food.id) { portion in
                        Text("\(DisplayFormat.number(portion.grams)) g \(portion.food.name)")
                    }
                    if let water = meal.waterGrams { Text("\(DisplayFormat.number(water)) g Wasser") }
                    Text("\(DisplayFormat.number(meal.kcal)) kcal").foregroundStyle(Palette.muted)
                    if workspace.duplicateMeals.contains(meal.id) { DuplicateNote() }
                }
                Spacer()
                Button("Korrigieren") { correction = HistoryMeal(meal: meal, day: key) }.buttonStyle(AtlasButtonStyle(compact: true))
                Button { removal = HistoryMeal(meal: meal, day: key) } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(AtlasButtonStyle(compact: true)).help("Fütterung zurücknehmen")
                    .accessibilityLabel("\(meal.name): Fütterung zurücknehmen")
            }
        }
    }
}

/// Fütterung samt Futtertag, zu dem sie im Tagesverlauf steht (Korrektur und Zurücknehmen wirken dort).
private struct HistoryMeal: Identifiable {
    let meal: MealRecord
    let day: String
    var id: UUID { meal.id }
}

/// Hinweis an einem von zwei Einträgen derselben Mahlzeit bzw. Gabe; einen davon zurücknehmen.
struct DuplicateNote: View {
    var body: some View {
        Label("Möglicher Doppeleintrag – einen davon zurücknehmen", systemImage: "exclamationmark.triangle.fill")
            .font(.callout).foregroundStyle(Palette.orange)
    }
}

private struct ImportedMealCard: View {
    let meal: ImportedMeal
    var body: some View {
        Surface(padding: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Mahlzeit \(meal.number) · \(meal.completedAt.map(DayKey.time) ?? "Nicht bestätigt")").font(.headline)
                ForEach(meal.portions) { portion in
                    Text("\(portion.grams.map { DisplayFormat.number($0) + " g" } ?? "Menge unbekannt") · \(portion.name)")
                }
                Text(meal.kcal.map { "\(DisplayFormat.number($0)) kcal" } ?? "Energie für diesen Tag nicht vollständig hinterlegt")
                    .font(.callout).foregroundStyle(Palette.muted)
            }
        }
    }
}

private struct MealCorrectionForm: View {
    let workspace: FeedingWorkspace
    let meal: MealRecord
    let dayKey: String
    @State private var grams: [String: String] = [:]
    @State private var water = ""
    @State private var time = Date()
    @State private var targetDate = Date()
    @State private var timeValid = true
    @State private var validation: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        FormSheet(title: "Fütterung korrigieren", subtitle: "\(meal.name) · \(DayKey.display(dayKey))",
                  height: 330 + CGFloat(meal.portions.count + (showsWater ? 1 : 0)) * 34, validation: validation,
                  primaryTitle: "Korrektur speichern", primaryDisabled: !timeValid, primary: save) {
            Section {
                DatePicker("Zählt für", selection: $targetDate, in: ...Date.now, displayedComponents: .date)
                if DayKey.string(targetDate) != dayKey,
                   let range = FeedingEntryRules.range(dayKey: DayKey.string(targetDate), scheduled: false, now: workspace.currentInstant) {
                    DatePicker("Gefüttert am", selection: $time, in: range)
                } else {
                    DatePicker("Gefüttert am", selection: $time, in: ...Date.now)
                }
                Text("Der Zeitpunkt bleibt erhalten. Die Fütterung darf für diesen Kalendertag oder dessen Vortag zählen.")
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            Section {
                ForEach(meal.portions, id: \.food.id) { portion in
                    LabeledContent(portion.food.name) {
                        HStack(spacing: 6) {
                            TextField("Gramm", text: Binding(get: { grams[portion.food.id] ?? "" }, set: { grams[portion.food.id] = $0 }))
                                .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 70)
                                .accessibilityLabel("\(portion.food.name) in Gramm")
                            Text("g").foregroundStyle(Palette.muted)
                        }
                    }
                }
                if showsWater {
                    LabeledContent("Wasser") {
                        HStack(spacing: 6) {
                            TextField("Gramm", text: $water)
                                .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 70)
                                .accessibilityLabel("Wasser in Gramm")
                            Text("g").foregroundStyle(Palette.muted)
                        }
                    }
                }
            } header: {
                Text("Mengen")
            } footer: {
                Text("Andere Mengen werden nicht ausgeglichen.").foregroundStyle(Palette.muted)
            }
        }
        .onAppear {
            grams = Dictionary(uniqueKeysWithValues: meal.portions.map { ($0.food.id, String($0.grams).replacingOccurrences(of: ".", with: ",")) })
            water = meal.waterGrams.map(FeedingMath.text) ?? ""
            time = meal.recordedAt ?? Date()
            targetDate = DayKey.date(dayKey) ?? time
        }
        .environment(\.timeZone, DayKey.calendar.timeZone)
    }
    /// Wasserfeld, wenn die Fütterung Wasser hat oder der Plan ihres Futtertags Wasser vorsieht.
    private var showsWater: Bool {
        meal.waterGrams != nil || FeedingDayDerivation.plan(on: dayKey, from: workspace.document.plans)?.waterGrams != nil
    }
    private func save() {
        if workspace.correct(meal, on: dayKey, to: DayKey.string(targetDate), grams: grams, water: water, time: time) { dismiss() }
        else { validation = workspace.error; workspace.clearError() }
    }
}
