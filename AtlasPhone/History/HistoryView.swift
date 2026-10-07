import SwiftUI

/// Ein Ereignis im Verlauf aller Bereiche: Fütterung, Medikamentengabe, Gassirunde oder neu angelegte Notiz.
struct HistoryEntry: Identifiable {
    enum Kind { case meal(MealEntry), dose(MedicationAdministration), walk(GassiWalk), note(LocalNote) }
    let kind: Kind
    let at: Date
    /// Tag im Verlauf: bei Fütterungen der Futtertag (kann vor dem Kalendertag liegen, Issue #61).
    let day: String
    /// Bereich für den Filter; Notizen ohne Zuordnung erscheinen nur unter „Alle Bereiche“.
    let area: String?

    init(kind: Kind, at: Date, area: String?) {
        self.kind = kind
        self.at = at
        self.area = area
        if case .meal(let meal) = kind { day = meal.day } else { day = DayKey.string(at) }
    }

    var id: String {
        switch kind {
        case .meal(let m): "meal-\(m.id)"
        case .dose(let d): "dose-\(d.id)"
        case .walk(let w): "walk-\(w.id)"
        case .note(let n): "note-\(n.id)"
        }
    }

    /// Fütterungen, gültige Gaben (zurückgenommene nicht) und Gassirunden (nach Start) plus Notizen nach
    /// Anlagezeitpunkt, neueste zuerst.
    static func build(rosie: RosieContent, walks: [GassiWalk], notes: [LocalNote]) -> [(day: String, entries: [HistoryEntry])] {
        var all = rosie.meals.map { HistoryEntry(kind: .meal($0), at: $0.recordedAt, area: NoteArea.rosie.rawValue) }
        all += rosie.doses.filter { $0.voidedAt == nil }
            .map { HistoryEntry(kind: .dose($0), at: $0.givenAt, area: NoteArea.rosie.rawValue) }
        all += walks.map { HistoryEntry(kind: .walk($0), at: $0.startedAt, area: NoteArea.rosie.rawValue) }
        all += notes.filter { !$0.isDeleted && !$0.title.isEmpty }
            .map { HistoryEntry(kind: .note($0), at: $0.createdAt, area: $0.area) }
        return Dictionary(grouping: all) { $0.day }
            .map { (day: $0.key, entries: $0.value.sorted { $0.at > $1.at }) }
            .sorted { $0.day > $1.day }
    }
}

struct HistoryView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(NotesModel.self) private var notes
    @Environment(GassiModel.self) private var gassi
    @Environment(GassiPresentation.self) private var presentation
    /// Gewählter Bereich; leer = alle. Bleibt auf diesem Gerät gemerkt.
    @AppStorage("history.areaFilter") private var filterRaw = ""
    @State private var pickingDay = false
    @State private var jumpDate = Date.now
    @State private var jumpTarget: String?
    /// Tag, zu dem gescrollt wird, sobald die Liste ihn enthält.
    @State private var scrollTarget: String?
    /// Angezeigte Tage mit Einträgen; ältere erst auf Wunsch, damit der Verlauf sofort erscheint (Issue #68).
    @State private var dayLimit = Self.initialDays
    private static let initialDays = 7
    private static let moreDays = 30

    var body: some View {
        let allDays = filteredDays
        let days = Array(allDays.prefix(dayLimit))
        let duplicates = rosie.duplicateMeals
        ScrollViewReader { proxy in
            List {
                if days.isEmpty {
                    ContentUnavailableView("Noch keine Einträge", systemImage: "clock")
                        .listRowBackground(Color.clear)
                }
                ForEach(days, id: \.day) { group in
                    Section(RosieText.dayTitle(group.day, today: rosie.today)) {
                        ForEach(group.entries) { row($0, duplicates: duplicates) }
                    }
                    .id(group.day)
                }
                if allDays.count > days.count {
                    Button("Ältere Einträge laden", systemImage: "arrow.down.circle") { dayLimit += Self.moreDays }
                }
            }
            .onChange(of: jumpTarget) { _, target in
                guard let target else { return }
                // Ohne Einträge an diesem Tag: nächster früherer Tag mit Einträgen.
                let index = allDays.firstIndex { $0.day <= target } ?? allDays.count - 1
                jumpTarget = nil
                guard allDays.indices.contains(index) else { return }
                // Ältere Tage gezielt nachladen, dann erst springen, wenn die Liste sie enthält.
                if index >= dayLimit { dayLimit = index + 1 }
                scrollTarget = allDays[index].day
            }
            .task(id: scrollTarget) {
                guard let day = scrollTarget else { return }
                withAnimation { proxy.scrollTo(day, anchor: .top) }
                scrollTarget = nil
            }
        }
        .navigationTitle("Verlauf")
        .navigationDestination(for: UUID.self) { NoteEditorView(id: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Bereich", selection: $filterRaw) {
                        Text("Alle Bereiche").tag("")
                        ForEach(NoteArea.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                    }
                } label: {
                    Label("Filter", systemImage: filterRaw.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Kalender", systemImage: "calendar") { jumpDate = .now; pickingDay = true }
            }
        }
        .sheet(isPresented: $pickingDay) {
            NavigationStack {
                DatePicker("Tag", selection: $jumpDate, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical).padding()
                    .navigationTitle("Zu Tag springen").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { pickingDay = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Anzeigen", systemImage: "checkmark") { pickingDay = false; jumpTarget = DayKey.string(jumpDate) }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// Alle Tage nach Bereichsfilter; die Anzeige begrenzt danach auf `dayLimit`.
    private var filteredDays: [(day: String, entries: [HistoryEntry])] {
        let all = HistoryEntry.build(rosie: rosie.content, walks: gassi.walks, notes: notes.notes)
        guard !filterRaw.isEmpty else { return all }
        return all.compactMap { group in
            let entries = group.entries.filter { $0.area == filterRaw }
            return entries.isEmpty ? nil : (group.day, entries)
        }
    }

    @ViewBuilder private func row(_ entry: HistoryEntry, duplicates: Set<UUID>) -> some View {
        switch entry.kind {
        case .meal(let meal):
            MealHistoryRow(meal: meal, isDuplicate: duplicates.contains(meal.id))
        case .dose(let dose):
            // Tippen öffnet die Korrektur (auch an früheren Tagen).
            CorrectableDose(dose: dose) {
                line(DayKey.time(dose.givenAt), dose.name,
                     [RosieText.dose(amount: dose.amount, unit: dose.unit), dose.slot?.rawValue ?? "Einzelgabe"].joined(separator: " · "),
                     "pills", .purple)
            }
        case .walk(let walk):
            Button { presentation.walkID = walk.id } label: {
                line(DayKey.time(walk.startedAt), walk.isRunning ? "Gassi läuft" : "Gassi", walkDetail(walk), "figure.walk", .green)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        case .note(let note):
            NavigationLink(value: note.id) {
                let isLink = NoteText.link(in: note.body) != nil
                line(note.createdAt.formatted(date: .omitted, time: .shortened),
                     isLink ? "Link gespeichert" : "Notiz", note.title, isLink ? "link" : "note.text", .orange)
            }
        }
    }
}

extension HistoryView {
    /// „34 min · 740 m“; laufende Runde nur die Strecke bis jetzt.
    fileprivate func walkDetail(_ walk: GassiWalk) -> String {
        var parts: [String] = []
        if let end = walk.endedAt { parts.append(GassiText.duration(walk.totalDuration(at: end))) }
        if walk.routeRequested { parts.append(GassiText.distance(gassi.summary(walk).distanceMeters)) }
        return parts.isEmpty ? "läuft" : parts.joined(separator: " · ")
    }
}

/// Fütterung im Verlauf; Tippen öffnet die Korrektur (auch an früheren Tagen).
private struct MealHistoryRow: View {
    let meal: MealEntry
    /// Einmal je Verlauf berechnet statt je Zeile über alle Fütterungen.
    let isDuplicate: Bool
    @State private var correcting = false
    /// „am 03.10. · “, wenn die Fütterung nach Mitternacht für den Vortag zählt; sonst leer.
    private var actualDate: String {
        guard DayKey.string(meal.recordedAt) != meal.day else { return "" }
        let parts = DayKey.calendar.dateComponents([.day, .month], from: meal.recordedAt)
        return String(format: "am %02d.%02d. · ", parts.day!, parts.month!)
    }
    var body: some View {
        Button { correcting = true } label: {
            VStack(alignment: .leading, spacing: 2) {
                // Gruppiert nach Futtertag; liegt der tatsächliche Zeitpunkt am Folgetag, steht dessen Datum dabei.
                line(DayKey.time(meal.recordedAt), meal.name,
                     "\(actualDate)\(RosieText.kcal(meal.record.kcal)) · \(RosieText.portions(meal.portions))", "fork.knife", .blue)
                if isDuplicate { DuplicateLabel().padding(.leading, 90) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $correcting) { MealCorrectionSheet(meal: meal) }
    }
}

private func line(_ time: String, _ title: String, _ detail: String, _ symbol: String, _ tint: Color) -> some View {
    HStack(spacing: 12) {
        Text(time).font(.subheadline).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
        Image(systemName: symbol).foregroundStyle(tint).frame(width: 22)
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
