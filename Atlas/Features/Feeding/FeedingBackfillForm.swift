import SwiftUI

/// Nachträge verwenden denselben Fütterungsstand und dieselben Speicherregeln wie das iPhone.
struct FeedingBackfillForm: View {
    let workspace: FeedingWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var time: Date
    @State private var feeding: FeedingDay?
    @State private var error: String?
    @State private var loaded = false

    init(workspace: FeedingWorkspace) {
        self.workspace = workspace
        // Tag und Uhrzeit vor der ersten Anzeige festlegen; sonst begrenzt die Uhrzeitauswahl den alten Wert auf 23:59.
        let day = workspace.selectedDay
        _date = State(initialValue: DayKey.date(day) ?? .now)
        _time = State(initialValue: FeedingEntryRules.defaultTime(for: day, now: workspace.currentInstant))
    }

    var body: some View {
        FormSheet(title: "Fütterung nachtragen", height: 480, validation: error,
                  primaryTitle: "Eintragen", primaryDisabled: feeding?.canFeed != true, primary: save) {
            Section {
                DatePicker("Zählt für", selection: $date, in: ...Date.now, displayedComponents: .date)
                if let range = FeedingEntryRules.range(dayKey: DayKey.string(date), scheduled: false, now: workspace.currentInstant) {
                    DatePicker("Gefüttert am", selection: $time, in: range)
                }
            }
            if let feeding {
                Section(feeding.nextMeal?.name ?? "Fütterung") {
                    ForEach(feeding.foods) { food in
                        UnitField(title: food.name,
                                  text: Binding(get: { feeding.drafts[food.id] ?? "" }, set: { feeding.edit(foodID: food.id, text: $0) }),
                                  prompt: "Gramm", unit: "g")
                    }
                    if feeding.showsWater {
                        UnitField(title: "Wasser",
                                  text: Binding(get: { feeding.waterDraft }, set: { feeding.editWater(text: $0) }),
                                  prompt: "Gramm", unit: "g")
                    }
                    Button("Mengen zurücksetzen") { feeding.resetSuggestions() }
                    Text("\(DisplayFormat.number(feeding.draftKcal)) kcal · bereits \(DisplayFormat.number(feeding.consumed)) kcal")
                        .foregroundStyle(Palette.muted)
                }
            } else {
                Text("Für diesen Tag fehlt ein lesbarer Futterplan. Es wird keine Fütterung angelegt.")
                    .foregroundStyle(Palette.muted)
            }
        }
        .environment(\.timeZone, DayKey.calendar.timeZone)
        .onAppear {
            guard !loaded else { return }; loaded = true
            feeding = workspace.preparedFeeding(on: DayKey.string(date))
        }
        .onChange(of: date) { select() }
    }

    private func select() {
        let key = DayKey.string(date)
        feeding = workspace.preparedFeeding(on: key)
        time = FeedingEntryRules.defaultTime(for: key, now: workspace.currentInstant)
        error = nil
    }

    private func save() {
        guard let feeding else { return }
        if workspace.recordFeeding(feeding, on: DayKey.string(date), at: time) { dismiss() }
        else { error = workspace.error; workspace.clearError() }
    }
}
