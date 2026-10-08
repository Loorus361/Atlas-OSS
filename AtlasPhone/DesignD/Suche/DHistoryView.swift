#if ATLAS_BETA
import SwiftUI

/// Ganzer Verlauf in Papier (aus Suche D6) bzw. Verlauf eines Bereichs (aus Bereich Rosie/Privat). Wie `HistoryView`:
/// nach Tagen gruppiert, zunächst nur die letzten Tage mit Einträgen, Kalender zum Springen; ohne festen Bereich mit
/// Bereichsfilter, der auf diesem Gerät gemerkt wird. Einträge öffnen ihre Korrektur bzw. Runde oder Notiz.
struct DHistoryView: View {
    /// Fester Bereich (Verlauf eines Bereichs); `nil` = ganzer Verlauf mit gemerktem Filter.
    let fixedArea: PaperArea?
    @Environment(RosieModel.self) private var rosie
    @Environment(GassiModel.self) private var gassi
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav
    /// Gewählter Bereich; leer = alle. Gleicher Schlüssel wie im bisherigen Verlauf.
    @AppStorage("history.areaFilter") private var filterRaw = ""
    @State private var pickingDay = false
    @State private var jumpDate = Date.now
    @State private var jumpTarget: String?
    @State private var scrollTarget: String?
    @State private var dayLimit = Self.initialDays
    private static let initialDays = 7
    private static let moreDays = 30

    private var area: PaperArea? { fixedArea ?? PaperArea(rawValue: filterRaw) }

    var body: some View {
        let allDays = filteredDays
        let days = Array(allDays.prefix(dayLimit))
        ScrollViewReader { proxy in
            List {
                if days.isEmpty {
                    Text(area.map { "Noch keine Einträge im Bereich \($0.title)" } ?? "Noch keine Einträge")
                        .foregroundStyle(Paper.secondary).paperRow()
                }
                ForEach(days, id: \.day) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            Button { DHistoryOpen.open(entry, nav: nav) } label: { DHistoryRow(entry: entry) }
                                .buttonStyle(.plain)
                                .paperRow()
                        }
                    } header: {
                        Text(RosieText.dayTitle(group.day, today: rosie.today)).foregroundStyle(Paper.secondary)
                    }
                    .id(group.day)
                }
                if allDays.count > days.count {
                    Button("Ältere Einträge laden", systemImage: "arrow.down.circle") { dayLimit += Self.moreDays }
                        .paperRow()
                }
            }
            .paperList()
            .onChange(of: jumpTarget) { _, target in
                guard let target else { return }
                // Ohne Einträge an diesem Tag: nächster früherer Tag mit Einträgen.
                let index = allDays.firstIndex { $0.day <= target } ?? allDays.count - 1
                jumpTarget = nil
                guard allDays.indices.contains(index) else { return }
                if index >= dayLimit { dayLimit = index + 1 }
                scrollTarget = allDays[index].day
            }
            .task(id: scrollTarget) {
                guard let day = scrollTarget else { return }
                withAnimation { proxy.scrollTo(day, anchor: .top) }
                scrollTarget = nil
            }
        }
        .navigationTitle(fixedArea.map { "Verlauf \($0.title)" } ?? "Verlauf")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if fixedArea == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Bereich", selection: $filterRaw) {
                            Text("Alle Bereiche").tag("")
                            ForEach(PaperArea.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                        }
                    } label: {
                        Label("Bereich", systemImage: filterRaw.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Bereich: \(area?.title ?? "Alle Bereiche")")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Zu Tag springen", systemImage: "calendar") { jumpDate = .now; pickingDay = true }
            }
        }
        .sheet(isPresented: $pickingDay) { dayPicker }
    }

    private var dayPicker: some View {
        PaperSheet(kicker: "Verlauf", title: "Zu Tag springen", closeLabel: "Abbrechen") {
            PaperGroup {
                DatePicker("Tag", selection: $jumpDate, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.timeZone, DayKey.calendar.timeZone)
                    .padding(8)
            }
        } bottom: {
            PaperPrimaryButton(title: "Anzeigen") { pickingDay = false; jumpTarget = DayKey.string(jumpDate) }
        }
        .presentationDetents([.large])
    }

    /// Alle Tage nach Bereich; die Anzeige begrenzt danach auf `dayLimit`.
    private var filteredDays: [(day: String, entries: [DHistoryEntry])] {
        var entries = DHistorySources.all(rosie: rosie, gassi: gassi, care: care, personal: personal, notes: notes)
        if let area { entries = entries.filter { $0.area == area } }
        return DHistorySources.grouped(entries)
    }
}
#endif
