import SwiftUI

/// Nachträge verwenden denselben Fütterungsstand und dieselben Speicherregeln wie das iPhone.
struct FeedingBackfillForm: View {
    let workspace: FeedingWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var time = Date.now
    @State private var feeding: FeedingDay?
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        FormSheet(title: "Fütterung nachtragen", height: 480, validation: error,
                  primaryTitle: "Eintragen", primaryDisabled: feeding?.canFeed != true, primary: save) {
            Section {
                DatePicker("Zählt für", selection: $date, in: ...Date.now, displayedComponents: .date)
                DatePicker("Gefüttert am", selection: $time, in: ...Date.now)
            }
            if let feeding {
                Section(feeding.nextMeal?.name ?? "Fütterung") {
                    ForEach(feeding.foods) { food in
                        UnitField(title: food.name,
                                  text: Binding(get: { feeding.drafts[food.id] ?? "" }, set: { feeding.edit(foodID: food.id, text: $0) }),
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
            date = DayKey.date(workspace.selectedDay) ?? .now
            select()
        }
        .onChange(of: date) { select() }
    }

    private func select() {
        let key = DayKey.string(date)
        feeding = workspace.preparedFeeding(on: key)
        let now = workspace.currentInstant
        if FeedingDayBoundary.allows(day: key, for: now) { time = now }
        else {
            let parts = DayKey.calendar.dateComponents([.hour, .minute], from: now)
            time = DayKey.calendar.date(bySettingHour: parts.hour ?? 12, minute: parts.minute ?? 0, second: 0, of: date) ?? date
        }
        error = nil
    }

    private func save() {
        guard let feeding else { return }
        if workspace.recordFeeding(feeding, on: DayKey.string(date), at: time) { dismiss() }
        else { error = workspace.error; workspace.clearError() }
    }
}
