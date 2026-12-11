import SwiftUI

/// Bereichskarte Privat in Heute (D1). Mit Rhythmus (D11, nur auf diesem iPhone) steht ein Tracker bzw. „Wiegen“ nur
/// oben, wenn er fällig ist (Bauregel 1): Kreis = mit Standardmenge jetzt eintragen, Zeile = Einnahme mit eigener Menge.
/// Ohne Rhythmus („bei Bedarf“, #86): aktiver Tracker als Plus-Zeile, bis er heute einmal erfasst ist; Plus trägt die
/// Standardmenge (oder ohne Menge) sofort ein, auch mehrmals; Zeile = Einnahme mit eigener Menge. Wiegen nur über
/// Erfassen und den Bereich. Heute Erfasstes verschwindet beim nächsten Besuch aus Heute und steht im Verlauf
/// (Rückmeldung Carlos 08.10.).
struct DPrivateCard: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(DNavigation.self) private var nav
    /// In diesem Besuch per Kreis eingetragene Einnahmen (Tracker → Einnahme): bleiben oben mit Haken und lassen sich
    /// zurücknehmen, wie abgehakte Medikamente.
    @State private var checkedHere: [UUID: UUID] = [:]
    /// In diesem Besuch per Plus eingetragene Einnahmen ohne Rhythmus (Tracker → Einnahmen): Zeile bleibt mit Anzahl
    /// stehen, Tippen auf die Zeile korrigiert oder entfernt die letzte.
    @State private var loggedHere: [UUID: [UUID]] = [:]
    @State private var feedback = 0
    @State private var error: String?

    var body: some View {
        let trackers = personal.activeTrackers
        // Nur tatsächlich noch vorhandene Einnahmen von heute zählen als hier abgehakt (Abgleich, Tageswechsel).
        let checked = checkedHere.compactMapValues { id in personal.intakes.first { $0.id == id && $0.day == personal.today } }
        let logged = loggedHere.compactMapValues { ids -> [PrivateIntake]? in
            let found = personal.intakes.filter { ids.contains($0.id) && $0.day == personal.today }
            return found.isEmpty ? nil : found
        }
        let plain = trackers.filter {
            personal.routine(for: .tracker($0.id)) == nil && (logged[$0.id] != nil || personal.todayIntakes(for: $0.id).isEmpty)
        }
        let routine = trackers.filter { tracker in
            checked[tracker.id] != nil || personal.routineDue(for: .tracker(tracker.id))?.isDue == true
                || personal.routineDueUnknown(for: .tracker(tracker.id))
        }
        let weightDue = personal.routineDue(for: .weight).flatMap { $0.isDue ? $0 : nil }
        let weightUnknown = personal.routineDueUnknown(for: .weight)
        // Unbekannte Fälligkeit zählt nicht als offen, steht aber zur Prüfung in der Karte.
        let openCount = plain.filter { logged[$0.id] == nil }.count + (weightDue == nil ? 0 : 1)
            + routine.filter { checked[$0.id] == nil && !personal.routineDueUnknown(for: .tracker($0.id)) }.count
        let hasContent = openCount > 0 || !plain.isEmpty || !routine.isEmpty || weightUnknown || personal.loadError != nil

        PaperAreaCard(area: .privat, summary: openCount == 0 ? nil : "\(openCount) offen", hasContent: hasContent,
                      openArea: { nav.push(.privat) }) {
            ForEach(routine) { routineRow($0, checked: checked[$0.id]) }
            if weightDue != nil || weightUnknown { weightRow(weightDue) }
            ForEach(plain) { plainRow($0, logged: logged[$0.id]) }
            if let error = personal.loadError {
                PaperDivider()
                Label("Private Daten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Paper.overdue)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .onDisappear { checkedHere.removeAll(); loggedHere.removeAll() }
        .onChange(of: personal.today) { checkedHere.removeAll(); loggedHere.removeAll() }
        .sensoryFeedback(.success, trigger: feedback)
        .saveErrorAlert($error)
    }

    // MARK: Mit Rhythmus

    @ViewBuilder private func routineRow(_ tracker: PrivateTracker, checked: PrivateIntake?) -> some View {
        let due = personal.routineDue(for: .tracker(tracker.id))
        let rule = personal.routine(for: .tracker(tracker.id)).map { RhythmText.rule($0.rhythm) }
        let amount = PrivateText.amount(checked?.amount ?? tracker.defaultAmount, unit: checked?.unit ?? tracker.unit)
        // Unbekannte Fälligkeit: kein Ein-Tipp-Eintrag, nur das Blatt (Menge und Zeit bewusst wählen).
        let control: PaperRow.Control = checked == nil && due == nil
            ? .plus(.privat, label: "\(tracker.title) erfassen", action: { nav.present(.intake(tracker)) })
            : .check(done: checked != nil,
                     label: checked == nil ? "\(tracker.title) jetzt eintragen" : "\(tracker.title) eingetragen, zurücknehmen",
                     action: { toggle(tracker, checked: checked) })
        PaperDivider()
        PaperRow(control: control,
                 title: tracker.title, subtitle: [amount, rule].compactMap { $0 }.joined(separator: " · "),
                 trailing: checked.map { PrivateText.time($0.takenAt) } ?? due?.text ?? "unbekannt",
                 status: checked == nil && (due?.days ?? 0) < 0 ? .overdue : .normal,
                 onOpen: { nav.present(checked.map { .intakeCorrection($0) } ?? .intake(tracker)) })
    }

    /// Kreis: Standardmenge (oder ohne Menge) jetzt eintragen; erneutes Tippen nimmt genau diese Einnahme zurück.
    private func toggle(_ tracker: PrivateTracker, checked: PrivateIntake?) {
        do {
            if let checked {
                checkedHere[tracker.id] = nil
                // Nach Mitternacht (Tageswechsel noch nicht übernommen) keine gestrige Einnahme zurücknehmen.
                guard checked.day == PrivateDay.string(.now) else {
                    personal.refreshDay()
                    return
                }
                try withAnimation { try personal.deleteIntake(checked.id) }
            } else {
                let id = try withAnimation {
                    try personal.recordIntake(trackerID: tracker.id, amount: tracker.defaultAmount, expectedUnit: .some(tracker.unit))
                }
                checkedHere[tracker.id] = id
            }
        } catch { self.error = error.localizedDescription }
    }

    // MARK: Ohne Rhythmus (bei Bedarf)

    @ViewBuilder private func plainRow(_ tracker: PrivateTracker, logged: [PrivateIntake]?) -> some View {
        // Anzeige und Korrekturziel aus derselben Tagesliste, damit abgeglichene Einnahmen nicht die falsche öffnen.
        let today = personal.todayIntakes(for: tracker.id)
        let latest = logged == nil ? nil : today.max { $0.takenAt < $1.takenAt }
        PaperDivider()
        PaperRow(control: .plus(.privat, label: "\(tracker.title) jetzt eintragen", action: { record(tracker) }),
                 title: tracker.title, subtitle: PrivateText.amount(tracker.defaultAmount, unit: tracker.unit),
                 trailing: logged == nil ? nil : PrivateText.today(today),
                 onOpen: { nav.present(latest.map { .intakeCorrection($0) } ?? .intake(tracker)) })
    }

    /// Plus: Standardmenge (oder ohne Menge) sofort eintragen, jede Betätigung eine neue Einnahme.
    private func record(_ tracker: PrivateTracker) {
        do {
            let id = try withAnimation {
                try personal.recordIntake(trackerID: tracker.id, amount: tracker.defaultAmount, expectedUnit: .some(tracker.unit))
            }
            loggedHere[tracker.id, default: []].append(id)
            feedback += 1
        } catch { self.error = error.localizedDescription }
    }

    /// `due == nil`: Fälligkeit unbekannt (Gewichte fehlen in diesem Stand).
    @ViewBuilder private func weightRow(_ due: PrivateRoutineDue?) -> some View {
        let rule = personal.routine(for: .weight).map { RhythmText.rule($0.rhythm) }
        let last = personal.latestWeight.map { "zuletzt \(WeightText.kg($0.kg))" }
        PaperDivider()
        PaperRow(control: .plus(.privat, label: "Gewicht eintragen", action: { nav.present(.weighPrivate) }),
                 title: "Wiegen", subtitle: [rule, last].compactMap { $0 }.joined(separator: " · "),
                 trailing: due?.text ?? "unbekannt", status: (due?.days ?? 0) < 0 ? .overdue : .normal,
                 onOpen: { nav.present(.weighPrivate) })
    }
}
