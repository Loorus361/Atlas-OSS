#if ATLAS_BETA
import SwiftUI

/// Bereichskarte Rosie in Heute (D1, D12): Stand-Band (Gassi, Fütterung, Futter), dann nur Fälliges – nächste
/// Mahlzeit (wie bisher über `showsTodayFeeding`, mit Richtzeit erst ab dieser), vorgemerkte Automatengaben, jetzt
/// anstehende Medikamente und fällige Pflege. „Später“ (Medikamente und eine Mahlzeit vor ihrer Richtzeit, „ab hh:mm“)
/// und „Erledigt“ eingeklappt am Ende. Regeln wie in der bisherigen Heute-Ansicht.
struct DRosieCard: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(CareModel.self) private var care
    @Environment(GassiModel.self) private var gassi
    @Environment(DNavigation.self) private var nav
    /// In diesem Besuch abgehakte Pflegeaufgaben bleiben sichtbar (wie Medikamente über `rosie.checkedHere`).
    @State private var careCheckedHere: Set<UUID> = []
    @State private var showsLater = false
    @State private var showsDone = false
    @State private var careError: String?

    var body: some View {
        // Minütlich neu: Stand-Band und das Erreichen einer Richtzeit.
        TimelineView(.everyMinute) { context in
            card(now: context.date)
        }
        .onDisappear { rosie.checkedHere.removeAll(); careCheckedHere.removeAll() }
        .careAlert($careError)
    }

    @ViewBuilder private func card(now: Date) -> some View {
        let dueMeds = rosie.todaySchedules.filter {
            (rosie.dose(for: $0) == nil && rosie.dueSlots.contains($0.slot)) || rosie.checkedHere.contains($0.id)
        }
        let laterMeds = rosie.todaySchedules.filter {
            rosie.dose(for: $0) == nil && !rosie.dueSlots.contains($0.slot) && !rosie.checkedHere.contains($0.id)
        }
        // Fällig und offen, oder in diesem Besuch abgehakt; nur heute tatsächlich Erledigtes bleibt stehen.
        let dueCare = care.tasks.filter {
            care.doneToday($0.id) == nil ? $0.status.rank < 2 : careCheckedHere.contains($0.id)
        }
        let showsFeeding = rosie.showsTodayFeeding
        // Vor ihrer Richtzeit steht die nächste Mahlzeit unter „Später“ (Entscheidung 6); ohne Richtzeit wie bisher.
        let pendingMinute = showsFeeding ? rosie.pendingMealTargetMinute(now: now) : nil
        let feedingOnTop = showsFeeding && pendingMinute == nil
        let open = (feedingOnTop && rosie.reservationSnapshot != nil ? 1 : 0)
            + dueMeds.filter { rosie.dose(for: $0) == nil }.count
            + dueCare.filter { care.doneToday($0.id) == nil }.count
        let later = laterSummary(meds: laterMeds, mealMinute: pendingMinute)
        let done = DoneItems(rosie: rosie, care: care, gassi: gassi, checkedCare: careCheckedHere)

        PaperAreaCard(area: .rosie, summary: open > 0 ? "\(open) offen" : nil, openArea: { nav.push(.rosie) }) {
            PaperStandBand(area: .rosie, items: standItems(now: now))
            if feedingOnTop { feedingRow(pendingMinute: nil) }
            ForEach(rosie.content.scheduledFeedings.sorted { $0.scheduledAt < $1.scheduledAt }) { scheduledRow($0) }
            ForEach(dueMeds) { medRow($0) }
            ForEach(dueCare) { careRow($0) }
            if let error = care.loadError {
                warning("Pflegedaten nicht vollständig lesbar: \(error)")
            }
            if !later.isEmpty {
                PaperDivider()
                PaperDisclosureRow(title: "Später", summary: later.joined(separator: " · "),
                                   count: later.count, symbol: "clock", expanded: $showsLater)
                if showsLater {
                    if let pendingMinute { feedingRow(pendingMinute: pendingMinute) }
                    ForEach(laterMeds) { medRow($0) }
                }
            }
            if !done.isEmpty {
                PaperDivider()
                PaperDisclosureRow(title: "Erledigt", summary: done.summary, count: done.count,
                                   symbol: "checkmark.circle", expanded: $showsDone)
                if showsDone { doneRows(done) }
            }
        }
    }

    /// „Mahlzeit 3 ab 17:00 · Medikament A ab 17:30“, nach Uhrzeit geordnet.
    private func laterSummary(meds: [MedicationSchedule], mealMinute: Int?) -> [String] {
        var items = meds.map { (minute: $0.slot.dueMinute, text: "\($0.name) ab \($0.slot.dueTime)") }
        if let mealMinute, let name = rosie.reservationSnapshot?.open.first?.name {
            items.append((minute: mealMinute, text: "\(name) ab \(MealTargetTimes.text(mealMinute))"))
        }
        // Stabil sortiert: gleiche Uhrzeit behält die bisherige Reihenfolge (Mahlzeit nach Medikamenten).
        return items.enumerated().sorted { ($0.element.minute, $0.offset) < ($1.element.minute, $1.offset) }.map(\.element.text)
    }

    // MARK: Stand

    private func standItems(now: Date) -> [PaperStandBand.Item] {
        [
            PaperStandBand.Item(label: "Gassi", value: walkStand(now: now), action: walkStandAction),
            PaperStandBand.Item(label: "Fütterung", value: mealStand(now: now), action: { nav.push(.rosie) }),
            PaperStandBand.Item(label: "Futter", value: kcalStand, action: { nav.push(.rosie) }),
        ]
    }

    private var lastWalk: GassiWalk? {
        gassi.walks.filter { !$0.isRunning }.max { ($0.endedAt ?? $0.startedAt) < ($1.endedAt ?? $1.startedAt) }
    }

    /// Fehlend ist nicht null: ohne lesbaren Speicher „unbekannt“, ohne Runde „keine Runde“.
    private func walkStand(now: Date) -> String {
        if let walk = gassi.running {
            let state = walk.isPaused ? "Pause" : "läuft"
            guard walk.routeRequested else { return state }
            // Wie die bisherige Leiste: ohne laufende Aufzeichnung den GPS-Zustand statt einer Strecke zeigen.
            switch gassi.gps {
            case _ where walk.isPaused, .recording: return "\(state) · \(GassiText.distance(gassi.summary(walk).distanceMeters))"
            default: return "\(state) · \(gassi.gps.title)"
            }
        }
        if let walk = lastWalk { return DTodayText.since(walk.endedAt ?? walk.startedAt, now: now) }
        return gassi.store == nil ? "unbekannt" : "keine Runde"
    }

    private var walkStandAction: (() -> Void)? {
        guard let id = gassi.running?.id ?? lastWalk?.id else { return nil }
        return { nav.present(.walk(id)) }
    }

    private func mealStand(now: Date) -> String {
        // Unlesbarer Stand: kein älterer Eintrag als gesicherte letzte Fütterung.
        guard rosie.feedingTimes != nil else { return "unbekannt" }
        return rosie.lastMeal.map { DTodayText.since($0.recordedAt, now: now) } ?? "noch keine"
    }

    private var kcalStand: String {
        if rosie.feedingTimes == nil { return "unbekannt" }
        guard let snapshot = rosie.reservationSnapshot else { return "kein Plan" }
        return "\(RosieText.number(rosie.feedingDayKcal.rounded())) / \(RosieText.kcal(snapshot.plan.targetKcal))"
    }

    // MARK: Zeilen

    /// Nächste Mahlzeit. `pendingMinute`: Richtzeit noch nicht erreicht (Zeile unter „Später“, rechts „ab hh:mm“);
    /// sonst rechts die bekannte Richtzeit.
    @ViewBuilder private func feedingRow(pendingMinute: Int?) -> some View {
        PaperDivider()
        if let snapshot = rosie.reservationSnapshot {
            let name = snapshot.open.first?.name ?? "Zusätzliche Fütterung"
            let trailing = pendingMinute.map { "ab \(MealTargetTimes.text($0))" }
                ?? (snapshot.open.isEmpty ? nil : rosie.nextMealTargetMinute.map(MealTargetTimes.text))
            PaperRow(control: .plus(.rosie, label: "\(name) eintragen", action: { nav.present(.feeding) }),
                     title: name, subtitle: feedingSubtitle(snapshot), trailing: trailing, onOpen: { nav.present(.feeding) })
        } else {
            PaperRow(control: .symbol("fork.knife", .rosie), title: "Kein Futterplan", subtitle: "Am Mac einrichten")
        }
    }

    private func feedingSubtitle(_ snapshot: FeedingSnapshot) -> String {
        var lines: [String] = []
        if !snapshot.open.isEmpty, let proposal = rosie.nextFeeding() {
            lines.append(proposal.foods.map { "\(proposal.drafts[$0.id] ?? "0") g \($0.name)" }.joined(separator: " · "))
        } else {
            lines.append(rosie.feedingStatus(snapshot))
        }
        if let note = rosie.previousFeedingDayNote { lines.append(note) }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder private func scheduledRow(_ value: ScheduledFeeding) -> some View {
        let recorded = rosie.content.meals.contains { value.number != nil && $0.day == value.day && $0.number == value.number }
        PaperDivider()
        PaperRow(control: .symbol("clock", .rosie), title: "\(value.entry.name) · vorgemerkt",
                 subtitle: scheduledSubtitle(value, recorded: recorded), trailing: DayKey.time(value.scheduledAt),
                 status: recorded ? .overdue : .normal, onOpen: { nav.present(.scheduledFeeding(value)) })
    }

    private func scheduledSubtitle(_ value: ScheduledFeeding, recorded: Bool) -> String {
        var lines = [RosieText.portions(value.portions)]
        if value.day != rosie.feedingDay { lines.append(RosieText.dayTitle(value.day, today: rosie.today)) }
        if recorded { lines.append("Mahlzeit bereits erfasst – Vormerkung prüfen") }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder private func medRow(_ schedule: MedicationSchedule) -> some View {
        let dose = rosie.dose(for: schedule)
        PaperDivider()
        PaperRow(control: .check(done: dose != nil,
                                 label: dose == nil ? "\(schedule.name) als gegeben abhaken" : "\(schedule.name) gegeben, zurücknehmen",
                                 action: { withAnimation { rosie.toggle(schedule) } }),
                 title: schedule.name, subtitle: medSubtitle(schedule, dose: dose),
                 trailing: dose.map { DayKey.time($0.givenAt) } ?? "ab \(schedule.slot.dueTime)",
                 onOpen: dose.map { dose in { nav.present(.doseCorrection(dose)) } })
    }

    private func medSubtitle(_ schedule: MedicationSchedule, dose: MedicationAdministration?) -> String {
        var lines = ["\(schedule.slot.rawValue) · \(RosieText.dose(amount: dose?.amount ?? schedule.amount, unit: dose?.unit ?? schedule.unit))"]
        if let dose, rosie.duplicateDoses.contains(dose.id) { lines.append("Möglicher Doppeleintrag") }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder private func careRow(_ state: CareTaskState) -> some View {
        let done = care.doneToday(state.id)
        let control: PaperRow.Control = if done?.weightID != nil {
            .doneMark
        } else if done == nil && state.task.recordsWeight {
            .plus(.rosie, label: "Gewicht eintragen", action: { nav.present(.weighRosie) })
        } else {
            .check(done: done != nil,
                   label: done == nil ? "\(state.task.title) abhaken" : "\(state.task.title) erledigt, zurücknehmen",
                   action: { toggle(state) })
        }
        let overdue = if case .overdue = state.status { true } else { false }
        PaperDivider()
        PaperRow(control: control, title: state.task.title, subtitle: done == nil ? "Pflege" : "Pflege · erledigt",
                 trailing: done.map { DayKey.time($0.doneAt) } ?? CareText.status(state.status),
                 status: done == nil && overdue ? .overdue : .normal,
                 onOpen: { nav.push(.careTask(state.id)) })
    }

    /// Wie `CareCheckRow`: Tag vorher auffrischen und die heutige Erledigung neu bestimmen.
    private func toggle(_ state: CareTaskState) {
        if CareDay.string(.now) != care.today { care.refreshDay() }
        do {
            if let done = care.doneToday(state.id) {
                try withAnimation { try care.undoCompletion(done.id) }
            } else {
                _ = try withAnimation { try care.complete(state.id) }
                careCheckedHere.insert(state.id)
            }
        } catch { careError = error.localizedDescription }
    }

    private func mealSubtitle(_ meal: MealEntry) -> String {
        var lines = ["\(RosieText.portions(meal.portions)) · \(RosieText.kcal(meal.record.kcal))"]
        if rosie.duplicateMeals.contains(meal.id) { lines.append("Möglicher Doppeleintrag") }
        return lines.joined(separator: "\n")
    }

    private func warning(_ text: String) -> some View {
        VStack(spacing: 0) {
            PaperDivider()
            Label(text, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Paper.overdue)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 10)
        }
    }

    // MARK: Erledigt

    @ViewBuilder private func doneRows(_ done: DoneItems) -> some View {
        ForEach(done.meals) { meal in
            PaperDivider()
            PaperRow(control: .doneMark, title: meal.name, subtitle: mealSubtitle(meal),
                     trailing: DayKey.time(meal.recordedAt, on: meal.day), onOpen: { nav.present(.mealCorrection(meal)) })
        }
        ForEach(done.doses) { dose in
            PaperDivider()
            PaperRow(control: .doneMark, title: dose.name, subtitle: RosieText.dose(amount: dose.amount, unit: dose.unit),
                     trailing: DayKey.time(dose.givenAt), onOpen: { nav.present(.doseCorrection(dose)) })
        }
        ForEach(done.care) { state in
            PaperDivider()
            PaperRow(control: .doneMark, title: state.task.title, subtitle: "Pflege · erledigt",
                     trailing: care.doneToday(state.id).map { DayKey.time($0.doneAt) },
                     onOpen: { nav.push(.careTask(state.id)) })
        }
        ForEach(done.walks) { walk in
            let end = walk.endedAt ?? walk.startedAt
            PaperDivider()
            PaperRow(control: .doneMark, title: "Runde",
                     subtitle: "\(GassiText.duration(walk.activeDuration(at: end))) · \(GassiText.distance(gassi.summary(walk).distanceMeters))",
                     trailing: "\(DayKey.time(walk.startedAt))–\(DayKey.time(end))",
                     onOpen: { nav.present(.walk(walk.id)) })
        }
    }
}

/// Heute Erledigtes im Bereich Rosie: Fütterungen des Futtertags, gültige Gaben, erledigte Pflege, beendete Runden.
/// Was in diesem Besuch abgehakt wurde, steht schon oben und wird hier nicht doppelt gezeigt.
private struct DoneItems {
    let meals: [MealEntry]
    let doses: [MedicationAdministration]
    let care: [CareTaskState]
    let walks: [GassiWalk]

    @MainActor init(rosie: RosieModel, care model: CareModel, gassi: GassiModel, checkedCare: Set<UUID>) {
        meals = rosie.feedingDayMeals
        let shownSchedules = rosie.checkedHere
        doses = rosie.todayDoses.filter { $0.scheduleID.map { !shownSchedules.contains($0) } ?? true }
        care = model.tasks.filter { model.doneToday($0.id) != nil && !checkedCare.contains($0.id) }
        walks = gassi.walks(on: rosie.today).filter { !$0.isRunning }.sorted { $0.startedAt < $1.startedAt }
    }

    var count: Int { meals.count + doses.count + care.count + walks.count }
    var isEmpty: Bool { count == 0 }

    var summary: String {
        var parts: [String] = []
        if !meals.isEmpty { parts.append(meals.count == 1 ? "1 Fütterung" : "\(meals.count) Fütterungen") }
        if !doses.isEmpty { parts.append(doses.count == 1 ? "1 Medikament" : "\(doses.count) Medikamente") }
        if !care.isEmpty { parts.append(care.count == 1 ? "1 Pflege" : "\(care.count) Pflege") }
        if !walks.isEmpty { parts.append(walks.count == 1 ? "1 Runde" : "\(walks.count) Runden") }
        return parts.joined(separator: " · ")
    }
}
#endif
