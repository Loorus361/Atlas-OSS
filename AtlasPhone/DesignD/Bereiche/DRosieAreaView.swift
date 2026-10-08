#if ATLAS_BETA
import SwiftUI

/// Bereich Rosie (D4): je Modul eine Statuskachel aus echten Werten (Fütterung, Medikamente, Gassi, Pflege, Gewicht,
/// Notizen), darunter Verlauf des Bereichs und Erinnerungen. „…“: Gassi-Aufzeichnung, Erinnerungen und der Hinweis,
/// was am Mac eingerichtet wird. Tierarzt und Versicherung erscheinen erst mit echter Funktion (#5, #8).
struct DRosieAreaView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(CareModel.self) private var care
    @Environment(GassiModel.self) private var gassi
    @Environment(NotesModel.self) private var notes
    @Environment(RosieReminders.self) private var reminders
    @Environment(DNavigation.self) private var nav

    var body: some View {
        DAreaPage(area: .rosie) {
            Button("Gassi-Aufzeichnung", systemImage: "location") { nav.push(.gassiSettings) }
            Button("Erinnerungen", systemImage: "bell") { nav.push(.reminders) }
            Button("Richtzeiten der Mahlzeiten", systemImage: "clock") { nav.push(.routine(.mealTimes)) }
            Section("Am Mac einrichten") {
                Text("Futterplan, Medikamentenzeiten und Pflegeaufgaben")
            }
        } content: {
            DTileGrid(count: 6) {
                feedingTile
                medicationTile
                walkTile
                careTile
                weightTile
                notesTile
            }
            if let error = care.loadError { DWarningLine(text: "Pflegedaten nicht vollständig lesbar: \(error)") }
            PaperGroup {
                PaperLinkRow(title: "Verlauf", value: lastEntryText, symbol: "clock") { nav.push(.areaHistory(.rosie)) }
                PaperDivider().padding(.leading, 16)
                PaperLinkRow(title: "Erinnerungen", value: reminderText, symbol: "bell") { nav.push(.reminders) }
            }
        }
    }

    // MARK: Kacheln

    private var feedingTile: some View {
        let value: String, detail: String?
        if rosie.feedingTimes == nil {
            value = "unbekannt"; detail = nil
        } else if let snapshot = rosie.reservationSnapshot {
            value = "\(RosieText.number(rosie.feedingDayKcal.rounded())) / \(RosieText.number(snapshot.plan.targetKcal.rounded()))"
            detail = snapshot.open.isEmpty ? "alle erfasst" : "\(snapshot.open.count) von \(snapshot.plan.mealCount) offen"
        } else {
            value = "kein Plan"; detail = "am Mac einrichten"
        }
        return DStatusTile(label: "Fütterung", value: value, detail: detail) { nav.push(.feedingDay) }
    }

    private var medicationTile: some View {
        let schedules = rosie.todaySchedules
        let open = schedules.filter { rosie.dose(for: $0) == nil }
        let due = open.filter { rosie.dueSlots.contains($0.slot) }
        let value: String, detail: String?
        if schedules.isEmpty {
            let count = rosie.todayDoses.count
            value = "keine Zeiten"; detail = count == 0 ? nil : (count == 1 ? "1 Gabe heute" : "\(count) Gaben heute")
        } else if open.isEmpty {
            value = "alle gegeben"; detail = nil
        } else {
            value = "\(open.count) offen"
            detail = due.isEmpty ? open.map { "ab \($0.slot.dueTime)" }.first : "fällig"
        }
        return DStatusTile(label: "Medikamente", value: value, detail: detail, status: due.isEmpty ? .normal : .overdue) {
            nav.push(.medications)
        }
    }

    /// Runden heute; Tippen öffnet die laufende bzw. letzte Runde (wie das Stand-Band in Heute).
    private var walkTile: some View {
        let today = gassi.walks(on: rosie.today)
        let finished = today.filter { !$0.isRunning }
        let value: String, detail: String?
        if let walk = gassi.running {
            value = walk.isPaused ? "Pause" : "läuft"
            detail = finished.isEmpty ? nil : "\(finished.count) beendet"
        } else if gassi.store == nil {
            value = "unbekannt"; detail = nil
        } else {
            value = finished.count == 1 ? "1 Runde" : "\(finished.count) Runden"
            let withRoute = finished.filter(\.routeRequested)
            // Fehlt die Strecke einer Runde, ist die Summe unbekannt (nicht null).
            let distances = withRoute.map { gassi.summary($0).distanceMeters }
            detail = withRoute.isEmpty ? nil
                : distances.contains(where: { $0 == nil }) ? "Strecke unbekannt"
                : GassiText.distance(distances.compactMap { $0 }.reduce(0, +))
        }
        let latest = gassi.running ?? gassi.walks.filter { !$0.isRunning }.max { ($0.endedAt ?? $0.startedAt) < ($1.endedAt ?? $1.startedAt) }
        return DStatusTile(label: "Gassi", value: value, detail: detail, status: gassi.running == nil ? .normal : .running,
                           action: latest.map { walk in { nav.present(.walk(walk.id)) } })
    }

    private var careTile: some View {
        let active = care.tasks.filter { $0.status != .paused }
        let due = active.filter { $0.status.rank < 2 && care.doneToday($0.id) == nil }
        let overdue = due.contains { if case .overdue = $0.status { true } else { false } }
        let value: String, detail: String?
        if care.loadError != nil && active.isEmpty {
            value = "unbekannt"; detail = nil
        } else if active.isEmpty {
            value = "keine Aufgaben"; detail = "am Mac einrichten"
        } else if due.isEmpty {
            value = "nichts fällig"; detail = nil
        } else {
            value = "\(due.count) fällig"; detail = due.map(\.task.title).joined(separator: " · ")
        }
        return DStatusTile(label: "Pflege", value: value, detail: detail, status: overdue ? .overdue : .normal) {
            nav.push(.careTasks)
        }
    }

    private var weightTile: some View {
        let value = care.latestWeight.map { WeightText.kg($0.kg) } ?? "noch keins"
        let detail = care.currentTarget.map { "Ziel \(WeightText.kg($0.kg))" } ?? care.latestWeight.map { CareText.day($0.day) }
        return DStatusTile(label: "Gewicht", value: value, detail: detail) { nav.push(.rosieWeight) }
    }

    private var notesTile: some View {
        let list = notes.notes.filter { $0.knownArea == .rosie }
        let latest = list.map(\.updatedAt).max()
        return DStatusTile(label: "Notizen", value: "\(list.count)", detail: latest.map { "zuletzt \(NoteDateFormat.short($0))" }) {
            nav.push(.notes(.rosie))
        }
    }

    // MARK: Zeilen

    /// Zeitpunkt des letzten Eintrags im Verlauf Rosie.
    private var lastEntryText: String? {
        let candidates: [Date] = [
            rosie.lastMeal?.recordedAt,
            rosie.content.doses.filter { $0.voidedAt == nil }.map(\.givenAt).max(),
            gassi.walks.map(\.startedAt).max(),
            care.recentCompletions.map(\.doneAt).max(),
            care.weights.map(\.measuredAt).max(),
            notes.notes.filter { $0.knownArea == .rosie }.map(\.createdAt).max(),
        ].compactMap { $0 }
        guard let last = candidates.max() else { return nil }
        let day = DayKey.string(last)
        return day == rosie.today ? "zuletzt \(DayKey.time(last))" : "zuletzt \(RosieText.dayTitle(day, today: rosie.today))"
    }

    private var reminderText: String {
        let settings = reminders.settings
        guard settings.isEnabled, !settings.reminders.isEmpty else { return "Aus" }
        return settings.reminders.map(\.time)
            .sorted { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
            .map(\.text).joined(separator: " · ")
    }
}
#endif
