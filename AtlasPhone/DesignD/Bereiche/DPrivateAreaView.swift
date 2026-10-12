import SwiftUI

/// Bereich Privat (D5): je Routine (technisch Tracker) eine Zeile (Plus trägt ein, ohne Rhythmus sofort mit der
/// Standardmenge (#86), mit Rhythmus über das Blatt; Tippen öffnet die Routine mit
/// Rhythmus, Einstellungen und Einträgen), darunter Gewicht im selben Muster, dann Notizen und Verlauf des Bereichs. Ausgeblendete Einnahmen
/// stehen eingeklappt am Ende der Gruppe. Ersetzt die frühere Kachel plus „Alle Einnahmen“/„Tracker verwalten“.
struct DPrivateAreaView: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav
    @State private var showsHidden = false
    @State private var feedback = 0
    @State private var error: String?

    var body: some View {
        // Kein „…“: Anlegen steht in der Liste, Zielgewicht und Rhythmus auf der Gewichtsseite (Rückmeldung 12.10.).
        DAreaPage(area: .privat) {
            if let error = personal.loadError { DWarningLine(text: "Private Daten nicht vollständig lesbar: \(error)") }
            section("Routinen") { intakes }
            section("Gewicht") {
                PaperGroup {
                    PaperRow(control: .plus(.privat, label: "Gewicht eintragen", action: { nav.present(.weighPrivate) }),
                             title: "Wiegen", subtitle: weightDetail,
                             trailing: personal.latestWeight.map { WeightText.kg($0.kg) } ?? "noch keins",
                             onOpen: { nav.push(.privateWeight) })
                }
                .disabled(personal.store == nil)
            }
            PaperGroup {
                PaperLinkRow(title: "Notizen", value: "\(notes.notes.filter { $0.knownArea == .privat }.count)",
                             symbol: "note.text") { nav.push(.notes(.privat)) }
                PaperDivider().padding(.leading, 16)
                PaperLinkRow(title: "Verlauf", value: lastEntryText, symbol: "clock") { nav.push(.areaHistory(.privat)) }
            }
            .padding(.top, 6)
        }
        .sensoryFeedback(.success, trigger: feedback)
        .privateAlert($error)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(Paper.ink).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    // MARK: Einnahmen

    @ViewBuilder private var intakes: some View {
        let hidden = personal.trackers.filter { $0.archivedAt != nil }
        PaperGroup {
            ForEach(personal.activeTrackers) { tracker in
                trackerRow(tracker)
                PaperDivider().padding(.leading, 60)
            }
            Button { nav.present(.tracker(nil)) } label: {
                Label("Routine anlegen", systemImage: "plus").font(.body).foregroundStyle(Paper.secondary)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .padding(.horizontal, 16).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(personal.store == nil)
            if !hidden.isEmpty {
                PaperDivider()
                PaperDisclosureRow(title: "Ausgeblendet", summary: hidden.map(\.title).joined(separator: " · "),
                                   count: hidden.count, symbol: "eye.slash", expanded: $showsHidden)
                if showsHidden {
                    ForEach(hidden) { tracker in
                        PaperDivider().padding(.leading, 16)
                        PaperLinkRow(title: tracker.title, value: PrivateText.amount(tracker.defaultAmount, unit: tracker.unit)) {
                            nav.push(.tracker(tracker.id))
                        }
                    }
                }
            }
        }
    }

    private func trackerRow(_ tracker: PrivateTracker) -> some View {
        let subject = PrivateRoutineSubject.tracker(tracker.id)
        let last = personal.intakes(for: tracker.id).first
        let rule = personal.routine(for: subject).map { RhythmText.rule($0.rhythm) }
        let due = personal.routineDue(for: subject)
        let todayCount = personal.todayIntakes(for: tracker.id).count
        let trailing: String = if let last, last.day == personal.today {
            todayCount > 1 ? "heute \(todayCount)× · \(PrivateText.time(last.takenAt))" : "heute \(PrivateText.time(last.takenAt))"
        } else if let due {
            due.text
        } else if personal.routineDueUnknown(for: subject) {
            "unbekannt"
        } else {
            "heute offen"
        }
        // Ohne Rhythmus (bei Bedarf): Plus trägt sofort ein, jede Betätigung eine neue Einnahme; Korrektur über die Routine.
        let plus: () -> Void = rule == nil ? { record(tracker) } : { nav.present(.intake(tracker)) }
        return PaperRow(control: .plus(.privat, label: rule == nil ? "\(tracker.title) jetzt eintragen" : "\(tracker.title) erfassen",
                                       action: plus),
                        title: tracker.title,
                        subtitle: [PrivateText.amount(tracker.defaultAmount, unit: tracker.unit), rule ?? "ohne Rhythmus"]
                            .compactMap { $0 }.joined(separator: " · "),
                        trailing: trailing,
                        status: last?.day != personal.today && (due?.days ?? 0) < 0 ? .overdue : .normal,
                        onOpen: { nav.push(.tracker(tracker.id)) })
    }

    private func record(_ tracker: PrivateTracker) {
        do {
            _ = try withAnimation {
                try personal.recordIntake(trackerID: tracker.id, amount: tracker.defaultAmount, expectedUnit: .some(tracker.unit))
            }
            feedback += 1
        } catch { self.error = error.localizedDescription }
    }

    // MARK: Gewicht

    private var weightDetail: String {
        var parts: [String] = []
        if let target = personal.currentTarget { parts.append("Ziel \(WeightText.kg(target.kg))") }
        parts.append(personal.routine(for: .weight).map { RhythmText.rule($0.rhythm) } ?? "ohne Rhythmus")
        return parts.joined(separator: " · ")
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

/// Eine Routine (Tracker) mit allem, was dazugehört: erfassen, Rhythmus (D11), Name/Einheit/Standardmenge,
/// alle Einträge mit Korrektur, Ausblenden und Löschen (nur ohne Einträge).
struct DTrackerView: View {
    let trackerID: UUID
    @Environment(PrivateModel.self) private var personal
    @Environment(PrivateReminders.self) private var reminders
    @Environment(DNavigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        if let tracker = personal.tracker(trackerID) {
            content(tracker)
        } else {
            ContentUnavailableView("Routine nicht vorhanden", systemImage: "questionmark.circle")
                .background(Paper.background)
        }
    }

    private func content(_ tracker: PrivateTracker) -> some View {
        let hidden = tracker.archivedAt != nil
        let entries = personal.intakes(for: tracker.id)
        let routine = personal.routine(for: .tracker(tracker.id))
        return List {
            if !hidden {
                Section {
                    Button { nav.present(.intake(tracker)) } label: {
                        Label("Eintragen", systemImage: "plus").font(.body.weight(.semibold))
                    }
                    .disabled(personal.store == nil)
                    .paperRow()
                }
                Section {
                    PaperLinkRow(title: "Rhythmus", value: routine.map { RhythmText.rule($0.rhythm) } ?? "ohne Rhythmus") {
                        nav.push(.routine(.tracker(tracker.id)))
                    }
                    .listRowInsets(EdgeInsets())
                    .paperRow()
                    PaperLinkRow(title: "Erinnerung", value: reminders.time(for: .tracker(tracker.id)).map { "\($0.text) Uhr" } ?? "aus") {
                        nav.push(.reminders)
                    }
                    .listRowInsets(EdgeInsets())
                    .paperRow()
                } footer: {
                    Text(routine == nil ? "Bei Bedarf: Plus in Heute trägt sofort ein, auch mehrmals am Tag. Steht in Heute, bis sie heute eingetragen ist."
                                        : "Steht in Heute, wenn sie fällig ist. Nur auf diesem iPhone gespeichert.")
                }
            }
            Section {
                PaperLinkRow(title: "Name und Menge", value: PrivateText.amount(tracker.defaultAmount, unit: tracker.unit) ?? tracker.unit) {
                    nav.present(.tracker(tracker))
                }
                .listRowInsets(EdgeInsets())
                .paperRow()
            }
            Section("Einträge") {
                if entries.isEmpty { Text("Noch keine Einträge").foregroundStyle(Paper.secondary).paperRow() }
                ForEach(entries) { intake in
                    Button { nav.present(.intakeCorrection(intake)) } label: {
                        DEntryLine(title: "\(PrivateText.day(intake.day)), \(PrivateText.time(intake.takenAt))",
                                   detail: intake.note,
                                   trailing: PrivateText.amount(intake.amount, unit: intake.unit) ?? "ohne Menge")
                    }
                    .buttonStyle(.plain)
                    .paperRow()
                }
            }
            Section {
                Button(hidden ? "Einblenden" : "Ausblenden", systemImage: hidden ? "eye" : "eye.slash") {
                    run { try personal.setArchived(tracker.id, archived: !hidden) }
                }
                .paperRow()
                if entries.isEmpty {
                    Button("Löschen", systemImage: "trash", role: .destructive) { deleting = true }.paperRow()
                }
            } footer: {
                Text(hidden ? "Ausgeblendete Routinen erscheinen nicht in Heute und Erfassen; ihre Einträge bleiben erhalten."
                            : "Ausblenden nimmt die Routine aus Heute und Erfassen; ihre Einträge bleiben erhalten.")
            }
        }
        .paperList()
        .navigationTitle(tracker.title)
        .confirmationDialog("„\(tracker.title)“ löschen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                run { try personal.deleteTracker(tracker.id) }
                if personal.tracker(trackerID) == nil { dismiss() }
            }
        } message: { Text("Für diese Routine gibt es keine Einträge; sie wird entfernt.") }
        .privateAlert($error)
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}
