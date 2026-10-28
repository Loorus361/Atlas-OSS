import SwiftUI

/// Fütterungen des Futtertags (Bereich Rosie → Fütterung): Stand des Tages, erfasste Mahlzeiten (Tippen korrigiert,
/// ordnet um oder entfernt), vorgemerkte Automatengaben, „Fütterung eintragen“.
struct DFeedingDayView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(DNavigation.self) private var nav

    var body: some View {
        let duplicates = rosie.duplicateMeals
        let scheduled = rosie.content.scheduledFeedings.sorted { $0.scheduledAt < $1.scheduledAt }
        List {
            Section {
                if rosie.feedingTimes == nil {
                    Text("Fütterungen nicht lesbar").foregroundStyle(Paper.overdue).paperRow()
                } else if let snapshot = rosie.reservationSnapshot {
                    LabeledContent("Heute") {
                        Text("\(RosieText.number(rosie.feedingDayKcal.rounded())) / \(RosieText.kcal(snapshot.plan.targetKcal))")
                            .monospacedDigit()
                    }
                    .paperRow()
                    if let water = snapshot.plan.waterGrams {
                        LabeledContent("Wasser") {
                            Text(RosieText.water(given: rosie.feedingDayWater, target: water)).monospacedDigit()
                        }
                        .paperRow()
                    }
                    LabeledContent("Offen") {
                        Text(snapshot.open.isEmpty ? "keine" : snapshot.open.map(\.name).joined(separator: " · "))
                            .multilineTextAlignment(.trailing)
                    }
                    .paperRow()
                } else {
                    Text("Kein Futterplan – am Mac einrichten").foregroundStyle(Paper.secondary).paperRow()
                }
            } footer: {
                if let note = rosie.previousFeedingDayNote { Text(note) }
            }

            Section("Erfasst") {
                if rosie.feedingDayMeals.isEmpty {
                    Text("Noch keine Fütterung").foregroundStyle(Paper.secondary).paperRow()
                }
                ForEach(rosie.feedingDayMeals) { meal in
                    Button { nav.present(.mealCorrection(meal)) } label: {
                        DEntryLine(title: meal.name,
                                   detail: [RosieText.portions(meal.portions, water: meal.waterGrams), RosieText.kcal(meal.record.kcal)]
                                       .filter { !$0.isEmpty }.joined(separator: " · "),
                                   trailing: DayKey.time(meal.recordedAt, on: meal.day),
                                   warning: duplicates.contains(meal.id) ? "Möglicher Doppeleintrag" : nil)
                    }
                    .buttonStyle(.plain)
                    .paperRow()
                }
            }

            if !scheduled.isEmpty {
                Section("Vorgemerkt") {
                    ForEach(scheduled) { value in
                        Button { nav.present(.scheduledFeeding(value)) } label: {
                            DEntryLine(title: value.entry.name,
                                       detail: [RosieText.portions(value.portions, water: value.waterGrams),
                                                value.day == rosie.feedingDay ? nil : RosieText.dayTitle(value.day, today: rosie.today)]
                                           .compactMap { $0 }.joined(separator: " · "),
                                       trailing: DayKey.time(value.scheduledAt))
                        }
                        .buttonStyle(.plain)
                        .paperRow()
                    }
                }
            }

            if rosie.feedingPlan != nil {
                Section {
                    Button("Fütterung eintragen", systemImage: "plus") { nav.present(.feeding) }.paperRow()
                }
            }
        }
        .paperList()
        .navigationTitle("Fütterung")
        .navigationSubtitle(RosieText.feedingDay(rosie.feedingDay, today: rosie.today))
    }
}

/// Medikamente des Tages (Bereich Rosie → Medikamente): Einnahmezeiten zum Abhaken (erneutes Tippen nimmt zurück),
/// gegebene Gaben und Einzelgaben öffnen die Korrektur; „Einnahmezeiten bearbeiten“ führt zur Einrichtung (#84).
struct DMedicationsView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(DNavigation.self) private var nav

    var body: some View {
        let singles = rosie.todayDoses.filter { $0.scheduleID == nil }
        List {
            Section {
                if rosie.todaySchedules.isEmpty {
                    Text("Heute keine Einnahmezeiten").foregroundStyle(Paper.secondary).paperRow()
                }
                ForEach(rosie.todaySchedules) { schedule in
                    let dose = rosie.dose(for: schedule)
                    let overdue = dose == nil && rosie.isDue(schedule)
                    PaperRow(control: .check(done: dose != nil,
                                             label: dose == nil ? "\(schedule.name) als gegeben abhaken" : "\(schedule.name) gegeben, zurücknehmen",
                                             action: { withAnimation { rosie.toggle(schedule) } }),
                             title: schedule.name,
                             subtitle: subtitle(schedule, dose: dose),
                             trailing: dose.map { DayKey.time($0.givenAt) } ?? "ab \(schedule.dueTime)",
                             status: overdue ? .overdue : .normal,
                             onOpen: dose.map { dose in { nav.present(.doseCorrection(dose)) } })
                        .listRowInsets(EdgeInsets())
                        .paperRow()
                }
            } header: {
                Text("Einnahmezeiten")
            }

            if !singles.isEmpty {
                Section("Einzelgaben") {
                    ForEach(singles) { dose in
                        Button { nav.present(.doseCorrection(dose)) } label: {
                            DEntryLine(title: dose.name, detail: RosieText.dose(amount: dose.amount, unit: dose.unit),
                                       trailing: DayKey.time(dose.givenAt),
                                       warning: rosie.duplicateDoses.contains(dose.id) ? "Möglicher Doppeleintrag" : nil)
                        }
                        .buttonStyle(.plain)
                        .paperRow()
                    }
                }
            }

            Section {
                Button("Medikament geben", systemImage: "plus") { nav.present(.medication) }.paperRow()
                Button("Einnahmezeiten bearbeiten", systemImage: "clock") { nav.push(.routine(.medicationSchedules)) }.paperRow()
            }
        }
        .paperList()
        .navigationTitle("Medikamente")
        .navigationSubtitle(RosieText.dayTitle(rosie.today, today: rosie.today))
    }

    private func subtitle(_ schedule: MedicationSchedule, dose: MedicationAdministration?) -> String {
        var lines = [[schedule.slotLabel, RosieText.dose(amount: dose?.amount ?? schedule.amount, unit: dose?.unit ?? schedule.unit)]
            .compactMap { $0 }.joined(separator: " · ")]
        if let dose, rosie.duplicateDoses.contains(dose.id) { lines.append("Möglicher Doppeleintrag") }
        return lines.joined(separator: "\n")
    }
}

/// Zeile einer Liste auf Papier: Titel, Angaben, Wert rechts, optional ein Warnhinweis in Rostrot. Bricht um.
struct DEntryLine: View {
    let title: String
    var detail: String?
    var trailing: String?
    var warning: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Paper.ink)
                if let detail, !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                }
                if let warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Paper.overdue)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing {
                Text(trailing).foregroundStyle(Paper.secondary).monospacedDigit().multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
