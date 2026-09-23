import SwiftUI

struct FeedingWorkspaceContent: View {
    let workspace: FeedingWorkspace
    let page: WorkspacePage
    let navigate: (WorkspacePage) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                switch page {
                case .overview:
                    SectionHeading(title: "Übersicht", eyebrow: "Rosie · \(DayKey.display(workspace.today))")
                    ActiveFeedingSection(workspace: workspace, navigate: navigate)
                    MedicationTodayCard(workspace: workspace)
                case .category(.food):
                    HStack {
                        SectionHeading(title: "Futter", eyebrow: "Heute · \(DayKey.display(workspace.today))")
                        Spacer()
                        Button("Verlauf", systemImage: "clock") { navigate(.history) }
                            .buttonStyle(AtlasButtonStyle(compact: true))
                    }
                    ActiveFeedingSection(workspace: workspace, navigate: navigate, showsFoodLink: false)
                    FeedingPlanSection(workspace: workspace)
                    FeedingDayHistory(workspace: workspace)
                case .history:
                    FeedingDayHeader(workspace: workspace)
                    FeedingDayHistory(workspace: workspace)
                    MedicationHistory(workspace: workspace)
                case .medications:
                    MedicationPage(workspace: workspace)
                case .settings:
                    SectionHeading(title: "Einstellungen", eyebrow: "Atlas")
                    FeedingDataPage(workspace: workspace)
                default:
                    ContentUnavailableView("Noch nicht eingerichtet", systemImage: page.symbol,
                        description: Text("Dieser Bereich folgt nach der Fütterung."))
                }
            }.frame(maxWidth: 1080, alignment: .leading).padding(28).frame(maxWidth: .infinity, alignment: .topLeading)
        }.id(page)
    }
}

struct ActiveFeedingSection: View {
    let workspace: FeedingWorkspace
    let navigate: (WorkspacePage) -> Void
    var showsFoodLink = false
    var body: some View {
        if workspace.isToday, let day = workspace.day {
            FeedingCard(day: day, feed: workspace.feed, openFoodTitle: "Futterübersicht öffnen", showsFoodLink: showsFoodLink) { navigate(.category(.food)) }
            if day.nextMeal == nil {
                Button("Zusätzliche Fütterung erfassen") { workspace.extraMeal() }.buttonStyle(AtlasButtonStyle())
            }
        } else if workspace.isToday {
            Surface {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Fütterung einrichten").font(.title2)
                    Text(workspace.dayIssue ?? "Übernimm die Historie aus Rosies Tagebuch oder lege einen Futterplan an.").foregroundStyle(Palette.muted)
                    HStack {
                        Button("Daten übernehmen") { navigate(.settings) }.buttonStyle(AtlasButtonStyle(prominent: true))
                        Button("Futterplan öffnen") { navigate(.category(.food)) }
                    }
                }
            }
        }
    }
}

struct FeedingDayHeader: View {
    let workspace: FeedingWorkspace
    private var date: Binding<Date> {
        Binding(get: { DayKey.date(workspace.selectedDay)! }, set: { workspace.select(DayKey.string($0)) })
    }
    var body: some View {
        HStack {
            SectionHeading(title: "Verlauf", eyebrow: "Rosie")
            Spacer()
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(AtlasButtonStyle(compact: true)).accessibilityLabel("Vorheriger Tag")
            AtlasDateButton(date: date, upperBound: DayKey.date(workspace.today),
                labelWidth: 180)
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(AtlasButtonStyle(compact: true)).disabled(workspace.isToday).accessibilityLabel("Nächster Tag")
            Button("Heute") { workspace.select(workspace.today) }
                .buttonStyle(AtlasButtonStyle(compact: true)).disabled(workspace.isToday)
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
    @State private var correction: MealRecord?
    @State private var removal: MealRecord?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mahlzeiten · \(DayKey.display(workspace.selectedDay))").font(.title2)
            if let day = workspace.day {
                if day.completed.isEmpty { Text("Keine Fütterungen für diesen Tag erfasst.").foregroundStyle(Palette.muted) }
                ForEach(day.completed) { meal in
                    Surface(padding: 18) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("\(meal.time) · \(meal.name)").font(.headline)
                                ForEach(meal.portions, id: \.food.id) { portion in
                                    Text("\(DemoSession.number(portion.grams)) g \(portion.food.name)")
                                }
                                Text("\(DemoSession.number(meal.kcal)) kcal").foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Button("Korrigieren") { correction = meal }.buttonStyle(AtlasButtonStyle(compact: true))
                            Button { removal = meal } label: { Image(systemName: "arrow.uturn.backward") }
                                .buttonStyle(AtlasButtonStyle(compact: true)).help("Fütterung zurücknehmen")
                                .accessibilityLabel("\(meal.name): Fütterung zurücknehmen")
                        }
                    }
                }
            } else if let archive = workspace.archive, !archive.meals(on: workspace.selectedDay).isEmpty {
                ForEach(archive.meals(on: workspace.selectedDay)) { meal in ImportedMealCard(meal: meal) }
            } else {
                Text("Keine Fütterungen für diesen Tag erfasst.").foregroundStyle(Palette.muted)
            }
            if let issue = workspace.dayIssue { Text(issue).font(.callout).foregroundStyle(Palette.muted) }
        }
        .confirmationDialog("Fütterung zurücknehmen?", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }), titleVisibility: .visible) {
            Button("Fütterung zurücknehmen", role: .destructive) { if let removal { _ = workspace.removeMeal(removal) }; removal = nil }
        } message: { Text("Die gespeicherten Mengen und die Uhrzeit dieser Fütterung werden entfernt. Die Mahlzeit wird wieder geöffnet. Medikamentengaben und andere Fütterungen bleiben erhalten.") }
        .sheet(item: $correction) { meal in MealCorrectionForm(workspace: workspace, meal: meal) }
    }
}

private struct ImportedMealCard: View {
    let meal: ImportedMeal
    var body: some View {
        Surface(padding: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Mahlzeit \(meal.number) · \(meal.completedAt.map(DayKey.time) ?? "Nicht bestätigt")").font(.headline)
                ForEach(meal.portions) { portion in
                    Text("\(portion.grams.map { DemoSession.number($0) + " g" } ?? "Menge unbekannt") · \(portion.name)")
                }
                Text(meal.kcal.map { "\(DemoSession.number($0)) kcal" } ?? "Energie für diesen Tag nicht vollständig hinterlegt")
                    .font(.callout).foregroundStyle(Palette.muted)
            }
        }
    }
}

private struct MealCorrectionForm: View {
    let workspace: FeedingWorkspace
    let meal: MealRecord
    @State private var grams: [String: String] = [:]
    @State private var time = Date()
    @State private var timeValid = true
    @State private var validation: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Fütterung korrigieren").font(.title2)
            Text("Gespeicherte Mengen bearbeiten. Andere Mengen werden dabei nicht ausgeglichen.").foregroundStyle(Palette.muted)
            HStack {
                Text(DayKey.display(workspace.selectedDay)).foregroundStyle(Palette.muted)
                Spacer()
                AtlasTimeInput(time: $time, valid: $timeValid)
            }
            ForEach(meal.portions, id: \.food.id) { portion in
                HStack {
                    Text(portion.food.name)
                    Spacer()
                    TextField("Gramm", text: Binding(get: { grams[portion.food.id] ?? "" }, set: { grams[portion.food.id] = $0 }))
                        .frame(width: 90).accessibilityLabel("\(portion.food.name) korrigieren")
                    Text("g")
                }
            }
            if let validation { Text(validation).foregroundStyle(.red) }
            HStack {
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Korrektur speichern") {
                    if workspace.correct(meal, grams: grams, time: time) { dismiss() }
                    else { validation = workspace.error; workspace.clearError() }
                }.buttonStyle(AtlasButtonStyle(prominent: true)).disabled(!timeValid)
            }
        }.padding(26).frame(width: 620)
            .onAppear {
                grams = Dictionary(uniqueKeysWithValues: meal.portions.map { ($0.food.id, String($0.grams).replacingOccurrences(of: ".", with: ",")) })
                time = meal.recordedAt ?? Date()
            }
    }
}
