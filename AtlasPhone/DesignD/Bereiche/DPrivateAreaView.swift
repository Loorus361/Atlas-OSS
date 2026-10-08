#if ATLAS_BETA
import SwiftUI

/// Bereich Privat (D5): Einnahmen je Tracker als Kachel (Tippen erfasst), Liste aller Einnahmen, Gewicht mit Ziel,
/// Notizen und Verlauf des Bereichs. „…“: Tracker anlegen und verwalten, Zielgewicht. Packliste und Finanzen
/// erscheinen erst mit echter Funktion.
struct DPrivateAreaView: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav

    var body: some View {
        DAreaPage(area: .privat) {
            Button("Tracker anlegen", systemImage: "plus") { nav.present(.tracker(nil)) }
                .disabled(personal.store == nil)
            Button("Tracker verwalten", systemImage: "list.bullet") { nav.push(.routines) }
            Button("Zielgewicht", systemImage: "target") { nav.present(.privateTarget) }
                .disabled(personal.store == nil)
            // Rhythmus (D11) je Einnahme und für das eigene Wiegen.
            Menu("Rhythmus", systemImage: "repeat") {
                ForEach(personal.activeTrackers) { tracker in
                    Button(tracker.title) { nav.push(.routine(.tracker(tracker.id))) }
                }
                Button("Wiegen") { nav.push(.routine(.privateWeight)) }
            }
            .disabled(personal.store == nil)
        } content: {
            if let error = personal.loadError { DWarningLine(text: "Private Daten nicht vollständig lesbar: \(error)") }
            intakes
            weightCard
            PaperGroup {
                PaperLinkRow(title: "Notizen", value: "\(notes.notes.filter { $0.knownArea == .privat }.count)",
                             symbol: "note.text") { nav.push(.notes(.privat)) }
                PaperDivider().padding(.leading, 16)
                PaperLinkRow(title: "Verlauf", value: lastEntryText, symbol: "clock") { nav.push(.areaHistory(.privat)) }
            }
        }
    }

    // MARK: Einnahmen

    @ViewBuilder private var intakes: some View {
        let trackers = personal.activeTrackers
        VStack(alignment: .leading, spacing: 8) {
            Text("Einnahmen").font(.headline).foregroundStyle(Paper.ink).accessibilityAddTraits(.isHeader)
            if trackers.isEmpty {
                PaperGroup {
                    PaperLinkRow(title: "Tracker anlegen", symbol: "plus") { nav.present(.tracker(nil)) }
                }
                .disabled(personal.store == nil)
            } else {
                DTileGrid(count: trackers.count, maxColumns: 2) {
                    ForEach(trackers) { tracker in
                        let today = personal.todayIntakes(for: tracker.id)
                        DStatusTile(label: tracker.title,
                                    value: today.max(by: { $0.takenAt < $1.takenAt }).map { "heute \(PrivateText.time($0.takenAt))" } ?? "heute offen",
                                    detail: PrivateText.amount(tracker.defaultAmount, unit: tracker.unit)) {
                            nav.present(.intake(tracker))
                        }
                        .accessibilityHint("Einnahme erfassen")
                    }
                }
            }
            PaperGroup {
                PaperLinkRow(title: "Alle Einnahmen", value: "\(personal.intakes.count)", symbol: "list.bullet") {
                    nav.push(.routines)
                }
            }
        }
    }

    // MARK: Gewicht

    private var weightCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { nav.push(.privateWeight) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gewicht").font(.caption.weight(.semibold)).foregroundStyle(Paper.secondary)
                        Text(personal.latestWeight.map { WeightText.kg($0.kg) } ?? "noch keins")
                            .font(.title2.weight(.bold)).foregroundStyle(Paper.ink).monospacedDigit()
                        if let detail = weightDetail {
                            Text(detail).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Paper.arrow)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            PaperPrimaryButton(title: "Gewicht eintragen", disabled: personal.store == nil) { nav.present(.weighPrivate) }
        }
        .padding(16)
        .background(Paper.card, in: .rect(cornerRadius: 22))
    }

    private var weightDetail: String? {
        var parts: [String] = []
        if let target = personal.currentTarget { parts.append("Ziel \(WeightText.kg(target.kg))") }
        if let latest = personal.latestWeight { parts.append(PrivateText.day(latest.day)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Zeitpunkt des letzten Eintrags im Verlauf Privat.
    private var lastEntryText: String? {
        let candidates: [Date] = [
            personal.intakes.map(\.takenAt).max(),
            personal.weights.map(\.measuredAt).max(),
            notes.notes.filter { $0.knownArea == .privat }.map(\.createdAt).max(),
        ].compactMap { $0 }
        guard let last = candidates.max() else { return nil }
        let day = PrivateDay.string(last)
        return day == personal.today ? "zuletzt \(PrivateText.time(last))" : "zuletzt \(RosieText.dayTitle(day, today: personal.today))"
    }
}

/// Einnahmen und Tracker in Papier (Bereich Privat → Tracker verwalten, Alle Einnahmen), Funktionen wie `IntakesView`:
/// Tippen erfasst, Wischen bearbeitet, blendet aus/ein oder löscht (nur ohne Einnahmen); alle Einnahmen mit Korrektur.
struct DIntakesView: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(DNavigation.self) private var nav
    @State private var deleting: PrivateTracker?
    @State private var error: String?

    var body: some View {
        let hidden = personal.trackers.filter { $0.archivedAt != nil }
        List {
            Section {
                if personal.trackers.isEmpty { Text("Noch keine Tracker").foregroundStyle(Paper.secondary).paperRow() }
                ForEach(personal.activeTrackers) { trackerRow($0) }
            } header: {
                Text("Tracker")
            } footer: {
                Text("Tippen erfasst eine Einnahme. Zum Bearbeiten oder Ausblenden nach links wischen.")
            }
            if !hidden.isEmpty {
                Section("Ausgeblendet") { ForEach(hidden) { trackerRow($0) } }
            }
            if !personal.intakes.isEmpty {
                Section("Einnahmen") {
                    ForEach(personal.intakes) { intake in
                        Button { nav.present(.intakeCorrection(intake)) } label: {
                            DEntryLine(title: personal.tracker(intake.trackerID)?.title ?? "Entfernter Tracker",
                                       detail: ["\(PrivateText.day(intake.day)), \(PrivateText.time(intake.takenAt))", intake.note]
                                           .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                                       trailing: PrivateText.amount(intake.amount, unit: intake.unit) ?? "ohne Menge")
                        }
                        .buttonStyle(.plain)
                        .paperRow()
                    }
                }
            }
        }
        .paperList()
        .navigationTitle("Einnahmen")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Tracker anlegen", systemImage: "plus") { nav.present(.tracker(nil)) }.disabled(personal.store == nil)
            }
        }
        .confirmationDialog("„\(deleting?.title ?? "")“ löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { if let tracker = deleting { run { try personal.deleteTracker(tracker.id) } } }
        } message: { Text("Für diesen Tracker gibt es keine Einnahmen; er wird entfernt.") }
        .privateAlert($error)
    }

    private func trackerRow(_ tracker: PrivateTracker) -> some View {
        let hidden = tracker.archivedAt != nil
        return Button { nav.present(hidden ? .tracker(tracker) : .intake(tracker)) } label: {
            DEntryLine(title: tracker.title, detail: PrivateText.trackerDetail(tracker))
                .opacity(hidden ? 0.6 : 1)
        }
        .buttonStyle(.plain)
        .paperRow()
        .swipeActions {
            if personal.intakes(for: tracker.id).isEmpty {
                Button("Löschen", systemImage: "trash", role: .destructive) { deleting = tracker }
            }
            Button(hidden ? "Einblenden" : "Ausblenden", systemImage: hidden ? "eye" : "eye.slash") {
                run { try personal.setArchived(tracker.id, archived: !hidden) }
            }
            Button("Bearbeiten", systemImage: "pencil") { nav.present(.tracker(tracker)) }.tint(Paper.secondary)
            if !hidden {
                Button("Rhythmus", systemImage: "repeat") { nav.push(.routine(.tracker(tracker.id))) }.tint(PaperArea.privat.color)
            }
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}
#endif
