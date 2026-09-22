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
                    SectionHeading(title: "Übersicht", eyebrow: "Rosie · \(workspace.today)")
                    ActiveFeedingSection(workspace: workspace, navigate: navigate)
                    if !workspace.schedules.isEmpty { MedicationTodayCard(workspace: workspace) { navigate(.medications) } }
                case .category(.food):
                    FeedingDayHeader(workspace: workspace)
                    ActiveFeedingSection(workspace: workspace, navigate: navigate)
                    FeedingDayHistory(workspace: workspace)
                    FeedingPlanSection(workspace: workspace)
                case .history:
                    FeedingDayHeader(workspace: workspace)
                    FeedingDayHistory(workspace: workspace)
                    MedicationHistory(workspace: workspace)
                case .medications:
                    MedicationPage(workspace: workspace)
                case .data:
                    FeedingDataPage(workspace: workspace)
                default:
                    ContentUnavailableView("Noch nicht eingerichtet", systemImage: page.symbol,
                        description: Text("Dieser Bereich folgt nach der Fütterung."))
                }
            }.frame(maxWidth: 1080, alignment: .leading).padding(28).frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

struct ActiveFeedingSection: View {
    let workspace: FeedingWorkspace
    let navigate: (WorkspacePage) -> Void
    var body: some View {
        if workspace.isToday, let day = workspace.day {
            FeedingCard(day: day, feed: workspace.feed, openFoodTitle: "Futterübersicht öffnen") { navigate(.category(.food)) }
            if day.nextMeal == nil {
                Button("Zusätzliche Fütterung erfassen") { workspace.extraMeal() }.buttonStyle(.link)
            }
        } else if workspace.isToday {
            Surface {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Fütterung einrichten").font(.title2)
                    Text(workspace.dayIssue ?? "Übernimm die Historie aus Rosies Tagebuch oder lege einen Futterplan an.").foregroundStyle(Palette.muted)
                    HStack {
                        Button("Daten übernehmen") { navigate(.data) }.buttonStyle(.borderedProminent)
                        Button("Futterplan öffnen") { navigate(.category(.food)) }
                    }
                }
            }
        }
    }
}

struct FeedingDayHeader: View {
    let workspace: FeedingWorkspace
    var body: some View {
        HStack {
            SectionHeading(title: "Fütterung & Verlauf", eyebrow: "Rosie")
            Spacer()
            DatePicker("Tag", selection: Binding(get: { DayKey.date(workspace.selectedDay)! }, set: { workspace.select(DayKey.string($0)) }),
                       in: ...Date(), displayedComponents: .date).frame(width: 205)
            Button("Heute") { workspace.select(workspace.today) }
        }
        if !workspace.historyDays.isEmpty {
            Menu("Gespeicherte Tage") {
                ForEach(workspace.historyDays, id: \.self) { key in Button(key) { workspace.select(key) } }
            }.fixedSize()
        }
    }
}

struct FeedingDayHistory: View {
    let workspace: FeedingWorkspace
    @State private var correction: MealRecord?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mahlzeiten · \(workspace.selectedDay)").font(.title2)
            if let day = workspace.day, !day.completed.isEmpty {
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
                            Button("Korrigieren") { correction = meal }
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
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Fütterung korrigieren").font(.title2)
            Text("Gespeicherte Mengen bearbeiten. Andere Mengen werden dabei nicht ausgeglichen.").foregroundStyle(Palette.muted)
            DatePicker("Zeitpunkt", selection: $time, displayedComponents: [.date, .hourAndMinute])
            ForEach(meal.portions, id: \.food.id) { portion in
                HStack {
                    Text(portion.food.name)
                    Spacer()
                    TextField("Gramm", text: Binding(get: { grams[portion.food.id] ?? "" }, set: { grams[portion.food.id] = $0 }))
                        .frame(width: 90).accessibilityLabel("\(portion.food.name) korrigieren")
                    Text("g")
                }
            }
            HStack {
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Korrektur speichern") { if workspace.correct(meal, grams: grams, time: time) { dismiss() } }.buttonStyle(.borderedProminent)
            }
        }.padding(26).frame(width: 620)
            .onAppear {
                grams = Dictionary(uniqueKeysWithValues: meal.portions.map { ($0.food.id, String($0.grams).replacingOccurrences(of: ".", with: ",")) })
                time = meal.recordedAt ?? Date()
            }
    }
}
