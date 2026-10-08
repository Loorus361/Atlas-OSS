import SwiftUI

/// Karte „nächste Fütterung“ in „Heute“: Mahlzeit, Abstand zur letzten Fütterung, Mengenvorschlag.
struct NextFeedingButton: View {
    @Environment(RosieModel.self) private var rosie
    @Binding var feeding: Bool

    var body: some View {
        if let snapshot = rosie.reservationSnapshot {
            Button { feeding = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "fork.knife").font(.title3).foregroundStyle(.tint)
                        .frame(width: 44, height: 44).background(.tint.opacity(0.12), in: .circle)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(snapshot.open.first?.name ?? "Zusätzliche Fütterung") eintragen")
                            .font(.headline).foregroundStyle(.primary)
                        TimelineView(.everyMinute) { context in
                            Text(rosie.lastMeal.map { "Letzte \(RosieText.since($0.recordedAt, now: context.date))" } ?? "Noch keine Fütterung erfasst")
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                        if !snapshot.open.isEmpty, let proposal = rosie.nextFeeding() {
                            Text(proposal.foods.map { "\(proposal.drafts[$0.id] ?? "0") g \($0.name)" }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        } else {
                            Text(rosie.feedingStatus(snapshot))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        if let note = rosie.previousFeedingDayNote {
                            Label(note, systemImage: "moon").font(.caption).foregroundStyle(.tint)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            Label("Kein Futterplan – am Mac einrichten", systemImage: "fork.knife")
                .foregroundStyle(.secondary)
        }
    }
}

/// Einnahmezeiten des Tages zum Abhaken. `onlyOpen`: nur offene, deren Tageszeit schon ansteht
/// (frühere, vergessene bleiben stehen), plus die in diesem Besuch abgehakten.
struct MedList: View {
    @Environment(RosieModel.self) private var rosie
    var onlyOpen = false

    var body: some View {
        ForEach(rosie.todaySchedules) { schedule in
            let dose = rosie.dose(for: schedule)
            if !onlyOpen || (dose == nil && rosie.dueSlots.contains(schedule.slot)) || rosie.checkedHere.contains(schedule.id) {
                HStack(spacing: 12) {
                    Button { withAnimation { rosie.toggle(schedule) } } label: {
                        Image(systemName: dose == nil ? "circle" : "checkmark.circle.fill")
                            .font(.title2).foregroundStyle(dose == nil ? Color.secondary : Color.purple)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(dose == nil ? "\(schedule.name) als gegeben abhaken" : "\(schedule.name) gegeben, zurücknehmen")
                    CorrectableDose(dose: dose) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(schedule.name)
                                Text("\(schedule.slot.rawValue) · \(RosieText.dose(amount: dose?.amount ?? schedule.amount, unit: dose?.unit ?? schedule.unit))")
                                    .font(.caption).foregroundStyle(.secondary)
                                if let dose, rosie.duplicateDoses.contains(dose.id) { DuplicateLabel() }
                            }
                            Spacer()
                            if let dose {
                                Text(DayKey.time(dose.givenAt)).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Erfasste Fütterung als Zeile; Tippen öffnet die Korrektur.
struct MealRow: View {
    @Environment(RosieModel.self) private var rosie
    let meal: MealEntry
    var detailed = false
    @State private var correcting = false

    var body: some View {
        Button { correcting = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                if !detailed { Image(systemName: "fork.knife").foregroundStyle(.blue).frame(width: 22) }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(meal.name).foregroundStyle(.primary)
                        Spacer()
                        Text("\(DayKey.time(meal.recordedAt, on: meal.day)) · \(RosieText.kcal(meal.record.kcal))")
                            .font(detailed ? .body : .subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                    if detailed { Text(RosieText.portions(meal.portions)).font(.caption).foregroundStyle(.secondary) }
                    if rosie.duplicateMeals.contains(meal.id) { DuplicateLabel() }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $correcting) { MealCorrectionSheet(meal: meal) }
    }
}

/// Zwei Einträge für dieselbe Mahlzeit bzw. Gabe (z. B. offline auf zwei Geräten). Einen davon entfernen.
struct DuplicateLabel: View {
    var body: some View {
        (Text(Image(systemName: "exclamationmark.triangle.fill")) + Text(" Möglicher Doppeleintrag"))
            .font(.caption).foregroundStyle(.orange)
    }
}

/// Macht eine gegebene Gabe antippbar: öffnet die Korrektur. Ohne Gabe bleibt der Inhalt unverändert.
struct CorrectableDose<Content: View>: View {
    let dose: MedicationAdministration?
    @ViewBuilder let content: Content
    @State private var correcting: MedicationAdministration?

    var body: some View {
        if let dose {
            Button { correcting = dose } label: { content.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityHint("Uhrzeit oder Menge korrigieren")
                .sheet(item: $correcting) { DoseCorrectionSheet(dose: $0) }
        } else {
            content
        }
    }
}

struct DoneRow: View {
    let time, title, detail, symbol: String
    let tint: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 22)
            Text(title)
            Spacer()
            Text("\(time) · \(detail)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

// MARK: Heute

struct TodayView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(CareModel.self) private var care
    @Environment(GassiModel.self) private var gassi
    @Binding var feeding: Bool
    /// In diesem Besuch abgehakte Pflegeaufgaben bleiben sichtbar (wie Medikamente).
    @State private var careCheckedHere: Set<UUID> = []
    @State private var privateRecording: PrivateTracker?

    var body: some View {
        List {
            if gassi.running == nil {
                Section {
                    WalkStartButton()
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }
            }
            Section("Jetzt") {
                if rosie.showsTodayFeeding {
                    NextFeedingButton(feeding: $feeding)
                }
                MedList(onlyOpen: true)
                // Fällig und offen, oder in diesem Besuch abgehakt (dann liegt die Fälligkeit schon in der Zukunft).
                // Nur eine heute tatsächlich erledigte Aufgabe bleibt nach dem Abhaken stehen (nicht über Mitternacht).
                ForEach(care.tasks.filter { care.doneToday($0.id) == nil ? $0.status.rank < 2 : careCheckedHere.contains($0.id) }) {
                    CareCheckRow(state: $0) { careCheckedHere.insert($0) }
                }
                if let error = care.loadError {
                    Label("Pflegedaten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let slot = rosie.upcomingSlot {
                    Label("Später: \(slot.rawValue) ab \(slot.dueTime) Uhr", systemImage: "clock")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ScheduledFeedingSection()
            WalkSection(showsStart: false)
            // Erledigte Fütterungen und Gaben stehen nur im Verlauf (Issue #16).
            PrivateTodaySection(recording: $privateRecording)
        }
        .privateRecordingSheet($privateRecording)
        .navigationTitle("Heute")
        .navigationSubtitle(DayKey.date(rosie.today).map {
            $0.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE")))
        } ?? "")
        .onDisappear { rosie.checkedHere.removeAll(); careCheckedHere.removeAll() }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { SyncStatusButton() }
                .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) { QuickNoteButton() }
        }
    }
}

// MARK: Rosie

struct RosieView: View {
    @Environment(RosieModel.self) private var rosie
    @Binding var feeding: Bool

    var body: some View {
        List {
            WalkSection(showsSettings: true)
            Section {
                ForEach(rosie.feedingDayMeals) { MealRow(meal: $0, detailed: true) }
                if rosie.feedingPlan != nil {
                    Button("Fütterung eintragen", systemImage: "plus") { feeding = true }
                } else {
                    Text("Kein Futterplan – am Mac einrichten").foregroundStyle(.secondary)
                }
            } header: {
                Label("Fütterung", systemImage: "fork.knife")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let snapshot = rosie.reservationSnapshot {
                        Text("\(RosieText.number(rosie.feedingDayKcal.rounded())) / \(RosieText.kcal(snapshot.plan.targetKcal)) · \(snapshot.open.count) von \(snapshot.plan.mealCount) offen")
                            .monospacedDigit()
                    }
                    if let note = rosie.previousFeedingDayNote { Text(note) }
                }
            }
            Section {
                if rosie.todaySchedules.isEmpty && singleDoses.isEmpty {
                    Text("Heute keine Einnahmezeiten").foregroundStyle(.secondary)
                }
                MedList()
                ForEach(singleDoses) { dose in
                    CorrectableDose(dose: dose) {
                        DoneRow(time: DayKey.time(dose.givenAt), title: dose.name,
                                detail: RosieText.dose(amount: dose.amount, unit: dose.unit), symbol: "pills", tint: .purple)
                    }
                }
            } header: {
                Label("Medikamente", systemImage: "pills")
            }
            RosieReminderSection()
            ScheduledFeedingSection()
            CareSection()
            WeightSection()
            Section {
                NavigationLink { Text("Tierarzt") } label: { Label("Tierarzt", systemImage: "cross.case") }
                NavigationLink { Text("Versicherung") } label: { Label("Versicherung", systemImage: "doc.text") }
            }
            #if ATLAS_BETA
            // Atlas Beta (#79): zurück zur neuen Gestaltung D.
            Section { DesignSwitchRow() }
            #endif
        }
        .navigationTitle("Rosie")
    }

    private var singleDoses: [MedicationAdministration] { rosie.todayDoses.filter { $0.scheduleID == nil } }
}
