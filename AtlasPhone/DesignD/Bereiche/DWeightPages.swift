import SwiftUI

/// Rosies Gewicht in Papier (Bereich Rosie → Gewicht), Funktionen wie `WeightView`: letzter Wert mit Abstand zum
/// damals gültigen Ziel, Kurve mit Zielgewicht, Einträge (Tippen korrigiert). Zielgewichte lassen sich hier ebenfalls festlegen.
struct DRosieWeightView: View {
    @Environment(CareModel.self) private var care
    @Environment(DNavigation.self) private var nav
    @State private var months: Int? = 3
    @State private var settingTarget = false

    var body: some View {
        List {
            if let latest = care.latestWeight {
                Section {
                    DWeightSummary(kg: latest.kg, day: CareText.day(latest.day),
                                   target: CareDerivation.target(on: latest.day, targets: care.targets)?.kg)
                        .paperRow()
                }
            }
            if care.weights.count > 1 {
                Section {
                    WeightRangePicker(months: $months).paperRow()
                    WeightCurve(points: care.weights.map { .init(id: $0.id, at: $0.measuredAt, kg: $0.kg) },
                                targets: care.targets.map { .init(validFrom: $0.validFrom, kg: $0.kg) },
                                months: months, tint: PaperArea.rosie.color)
                        .frame(height: 200).padding(.vertical, 8)
                        .paperRow()
                } footer: {
                    if let target = care.currentTarget {
                        Text("Gestrichelt: Zielgewicht, aktuell \(WeightText.kg(target.kg)) seit \(CareText.day(target.validFrom)).")
                    }
                }
            }
            Section("Zielgewicht") {
                ForEach(care.targets) { target in
                    LabeledContent("Ab \(CareText.day(target.validFrom))", value: WeightText.kg(target.kg)).paperRow()
                }
                Button("Zielgewicht festlegen") { settingTarget = true }.paperRow().disabled(care.store == nil)
            }
            Section("Einträge") {
                // Unlesbarer Speicher ist nicht „noch kein Gewicht“.
                if let error = care.loadError {
                    Label("Pflegedaten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Paper.overdue).paperRow()
                } else if care.weights.isEmpty {
                    Text("Noch kein Gewicht").foregroundStyle(Paper.secondary).paperRow()
                }
                ForEach(care.weights) { weight in
                    Button { nav.present(.weightCorrection(weight)) } label: {
                        DEntryLine(title: CareText.day(weight.day), detail: weight.note,
                                   trailing: [CareDerivation.change(weight, weights: care.weights).map(WeightText.change),
                                              WeightText.kg(weight.kg)].compactMap { $0 }.joined(separator: "  "))
                    }
                    .buttonStyle(.plain)
                    .paperRow()
                }
            }
        }
        .paperList()
        .navigationTitle("Gewicht")
        .sheet(isPresented: $settingTarget) { DRosieTargetForm() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Gewicht eintragen", systemImage: "plus") { nav.present(.weighRosie) }
            }
        }
    }
}

/// Eigenes Gewicht in Papier (Bereich Privat → Gewicht), Funktionen wie `PrivateWeightView`: letzter Wert, Kurve,
/// Zielgewichte (festlegen, ändern, entfernen; frühere Einträge behalten ihr damaliges Ziel), Einträge korrigieren.
struct DPrivateWeightView: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(PrivateReminders.self) private var reminders
    @Environment(DNavigation.self) private var nav
    @State private var months: Int? = 3
    @State private var error: String?

    var body: some View {
        List {
            if let latest = personal.latestWeight {
                Section {
                    DWeightSummary(kg: latest.kg, day: PrivateText.day(latest.day),
                                   target: PrivateDerivation.target(on: latest.day, targets: personal.targets)?.kg)
                        .paperRow()
                }
            }
            if personal.weights.count > 1 {
                Section {
                    WeightRangePicker(months: $months).paperRow()
                    WeightCurve(points: personal.weights.map { .init(id: $0.id, at: $0.measuredAt, kg: $0.kg) },
                                targets: personal.targets.map { .init(validFrom: $0.validFrom, kg: $0.kg) },
                                months: months, tint: PaperArea.privat.color)
                        .frame(height: 200).padding(.vertical, 8)
                        .paperRow()
                } footer: {
                    if let target = personal.currentTarget {
                        Text("Gestrichelt: Zielgewicht, aktuell \(WeightText.kg(target.kg)) seit \(PrivateText.day(target.validFrom))")
                    }
                }
            }
            Section {
                PaperLinkRow(title: "Rhythmus", value: personal.routine(for: .weight).map { RhythmText.rule($0.rhythm) } ?? "ohne Rhythmus") {
                    nav.push(.routine(.privateWeight))
                }
                .listRowInsets(EdgeInsets())
                .paperRow()
                PaperLinkRow(title: "Erinnerung", value: reminders.time(for: .weight).map { "\($0.text) Uhr" } ?? "aus") {
                    nav.push(.reminders)
                }
                .listRowInsets(EdgeInsets())
                .paperRow()
            } footer: {
                Text("Mit Rhythmus steht „Wiegen“ in Heute, wenn es fällig ist. Nur auf diesem iPhone gespeichert.")
            }
            Section {
                ForEach(personal.targets) { target in
                    LabeledContent {
                        Text(WeightText.kg(target.kg)).monospacedDigit()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ab \(PrivateText.day(target.validFrom))")
                            if target.id == personal.currentTarget?.id {
                                Text("aktuell").font(.footnote).foregroundStyle(Paper.secondary)
                            }
                        }
                    }
                    .paperRow()
                    .swipeActions {
                        Button("Entfernen", systemImage: "trash", role: .destructive) {
                            do { try personal.deleteTarget(target.id) } catch { self.error = error.localizedDescription }
                        }
                    }
                }
                Button(personal.targets.isEmpty ? "Zielgewicht festlegen" : "Zielgewicht ändern", systemImage: "target") {
                    nav.present(.privateTarget)
                }
                .disabled(personal.store == nil)
                .paperRow()
            } header: {
                Text("Zielgewicht")
            } footer: {
                Text(personal.targets.isEmpty ? "Optional. Frühere Einträge behalten ihr damaliges Ziel." : "Frühere Einträge behalten ihr damaliges Ziel.")
            }
            if !personal.weights.isEmpty {
                Section("Einträge") {
                    ForEach(personal.weights) { weight in
                        Button { nav.present(.privateWeightCorrection(weight)) } label: {
                            DEntryLine(title: PrivateText.day(weight.day), detail: weight.note,
                                       trailing: [PrivateDerivation.change(weight, weights: personal.weights).map(WeightText.change),
                                                  WeightText.kg(weight.kg)].compactMap { $0 }.joined(separator: "  "))
                        }
                        .buttonStyle(.plain)
                        .paperRow()
                    }
                }
            }
            if let error = personal.loadError {
                Label("Private Daten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Paper.overdue).paperRow()
            }
        }
        .paperList()
        .navigationTitle("Gewicht")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Gewicht eintragen", systemImage: "plus") { nav.present(.weighPrivate) }.disabled(personal.store == nil)
            }
        }
        .saveErrorAlert($error)
    }
}

/// Letzter Wert groß, Tag, Abstand zum Ziel, das am Messtag galt.
struct DWeightSummary: View {
    let kg: Decimal
    let day: String
    let target: Decimal?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(WeightText.kg(kg)).font(.title.weight(.semibold)).foregroundStyle(Paper.ink).monospacedDigit()
            Text("Zuletzt am \(day)").font(.footnote).foregroundStyle(Paper.secondary)
            if let target {
                Text("\(WeightText.toTarget(kg - target)) · Ziel \(WeightText.kg(target))")
                    .font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 4)
    }
}
