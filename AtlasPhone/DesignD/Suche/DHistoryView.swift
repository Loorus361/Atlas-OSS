import SwiftUI

/// Ganzer Verlauf in Papier (aus Suche D6) bzw. Verlauf eines Bereichs (aus Bereich Rosie/Privat). Wie `HistoryView`:
/// nach Tagen gruppiert, zunächst nur die letzten Tage mit Einträgen, Kalender zum Springen; ohne festen Bereich mit
/// Bereichsfilter, der auf diesem Gerät gemerkt wird. Darüber der Filter nach Eintragsart (#105) als Chip-Leiste mit
/// Anzahl; er gilt nur für diesen Besuch und kann beim Öffnen vorgewählt sein (z. B. Gassi aus Heute). Einträge öffnen
/// ihre Korrektur bzw. Runde.
struct DHistoryView: View {
    /// Fester Bereich (Verlauf eines Bereichs); `nil` = ganzer Verlauf mit gemerktem Filter.
    let fixedArea: PaperArea?
    @Environment(RosieModel.self) private var rosie
    @Environment(GassiModel.self) private var gassi
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    @Environment(DNavigation.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Gewählter Bereich; leer = alle.
    @AppStorage("history.areaFilter") private var filterRaw = ""
    @State private var pickingDay = false
    @State private var jumpDate = Date.now
    @State private var jumpTarget: String?
    @State private var scrollTarget: String?
    @State private var dayLimit = Self.initialDays
    /// Gewählte Eintragsart; `nil` = alle. Nicht gemerkt (Zustand dieses Besuchs).
    @State private var kind: DHistoryKindFilter?
    private static let initialDays = 7
    private static let moreDays = 30

    init(fixedArea: PaperArea?, initialKind: DHistoryKindFilter? = nil) {
        self.fixedArea = fixedArea
        _kind = State(initialValue: initialKind)
    }

    private var area: PaperArea? { fixedArea ?? PaperArea(rawValue: filterRaw) }

    var body: some View {
        let inArea = DHistorySources.filtered(
            DHistorySources.all(rosie: rosie, gassi: gassi, care: care, personal: personal),
            area: area, kind: nil)
        // Tagesgrenze und Tagessprung arbeiten auf der gefilterten Liste (Filter vor `prefix`).
        let allDays = DHistorySources.grouped(DHistorySources.filtered(inArea, area: nil, kind: kind))
        let days = Array(allDays.prefix(dayLimit))
        ScrollViewReader { proxy in
            List {
                Section {
                    kindChips(counts: Dictionary(grouping: inArea, by: \.filterKind).mapValues(\.count), total: inArea.count)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }
                if days.isEmpty {
                    Text(emptyText).foregroundStyle(Paper.secondary).paperRow()
                }
                ForEach(days, id: \.day) { group in
                    daySection(group)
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
        .navigationTitle(area.map { "Verlauf \($0.title)" } ?? "Verlauf")
        // Aktive Art unter dem Titel, auch nach dem Scrollen erkennbar (im Titel würde sie neben zwei Knöpfen abgeschnitten).
        .navigationSubtitle(kind.map { "Nur \($0.title(in: area))" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if fixedArea == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Bereich", selection: $filterRaw) {
                            Text("Alle Bereiche").tag("")
                            ForEach(PaperArea.allCases.filter { !DHistoryKindFilter.available(in: $0).isEmpty }) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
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
        .onAppear {
            if fixedArea == nil, area == nil, !filterRaw.isEmpty { filterRaw = "" }
        }
        .onChange(of: filterRaw) {
            // Art, die nicht zum neuen Bereich passt, zurücksetzen.
            if let kind, !DHistoryKindFilter.available(in: area).contains(kind) { self.kind = nil }
        }
    }

    private func daySection(_ group: (day: String, entries: [DHistoryEntry])) -> some View {
        Section {
            ForEach(group.entries) { entry in
                Button { DHistoryOpen.open(entry, nav: nav) } label: { DHistoryRow(entry: entry) }
                    .buttonStyle(.plain)
                    .paperRow()
            }
        } header: {
            Text(dayHeader(group.day, count: group.entries.count)).foregroundStyle(Paper.secondary)
        }
        .id(group.day)
    }

    private var emptyText: String {
        if let kind { return kind.emptyText }
        return area.map { "Noch keine Einträge im Bereich \($0.title)" } ?? "Noch keine Einträge"
    }

    /// Bei aktivem Artfilter mit Anzahl, z. B. „Heute · 3 Runden“.
    private func dayHeader(_ day: String, count: Int) -> String {
        let title = RosieText.dayTitle(day, today: rosie.today)
        return kind.map { "\(title) · \($0.countText(count))" } ?? title
    }

    /// „Alle Arten“ und jede Art des Bereichs mit Anzahl; Tippen auf die gewählte Art hebt den Filter auf. „Alle Arten“
    /// steht fest links (bei Bedienungshilfen-Größen darüber), damit das Zurücksetzen immer ein Tipp bleibt; die Arten
    /// scrollen daneben, eine vorgewählte Art wird in den sichtbaren Bereich gescrollt.
    private func kindChips(counts: [DHistoryKindFilter: Int], total: Int) -> some View {
        let stacked = typeSize.isAccessibilitySize
        // Nebeneinander ohne Abstand: Den Abstand zur ersten Art hält der Rand der Leiste, unter dem sie ausblendet.
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            PaperChip(title: "Alle Arten", detail: "\(total)", selected: kind == nil) { kind = nil }
                .padding(.leading, 20)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(DHistoryKindFilter.available(in: area)) { candidate in
                            PaperChip(title: candidate.title(in: area), detail: "\(counts[candidate] ?? 0)",
                                      selected: kind == candidate) {
                                kind = kind == candidate ? nil : candidate
                            }
                            .id(candidate)
                        }
                    }
                    .padding(.leading, stacked ? 20 : 8).padding(.trailing, 20)
                }
                .scrollIndicators(.hidden)
                // Weich ausblenden statt hart neben „Alle Arten“ abschneiden.
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 8)
                        Rectangle()
                    }
                }
                // Erst nach dem Aufbau scrollen.
                .task { if let kind { proxy.scrollTo(kind, anchor: .center) } }
                .onChange(of: kind) { if let kind { withAnimation { proxy.scrollTo(kind, anchor: .center) } } }
                // Neuer Bereich oder neue Anordnung (Schriftgröße): neu aufbauen statt an der alten Scrollposition
                // stehen zu bleiben; danach rückt `task` die gewählte Art wieder ins Bild.
                .id("\(area?.rawValue ?? "alle")-\(stacked)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Art: \(kind?.title(in: area) ?? "Alle Arten")")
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
}
