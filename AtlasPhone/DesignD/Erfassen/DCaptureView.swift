import SwiftUI

/// Erfassen (D2): reine Auswahl über alle Bereiche (Bauregel 2), danach das jeweilige Blatt. Oben „Notiz oder Link“,
/// darunter Kacheln je Bereich in der Reihenfolge aus Heute. Arbeit erscheint nur mit Arbeit-Notizen.
/// Eine Kachel ersetzt dieses Blatt durch das gewählte; „Pflege“ öffnet zuerst die Auswahl der Aufgabe.
struct DCaptureView: View {
    @Environment(DNavigation.self) private var nav
    @Environment(RosieModel.self) private var rosie
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    @Environment(HealthModel.self) private var health
    @Environment(NotesModel.self) private var notes
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(DAreaOrder.storageKey) private var orderRaw = DAreaOrder.defaultValue
    @State private var choosingCare = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    noteRow
                    ForEach(DAreaOrder.decode(orderRaw)) { area in
                        switch area {
                        case .rosie: rosieSection
                        case .privat: privatSection
                        case .gesundheit: healthSection
                        case .arbeit: arbeitSection
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 24)
            }
            .background(Paper.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $choosingCare) { DCareChoiceView() }
        }
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .presentationBackground(Paper.background)
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Erfassen").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            PaperCloseButton { dismiss() }
        }
    }

    private var noteRow: some View {
        Button { nav.present(.note(nil)) } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.and.pencil").font(.title3).foregroundStyle(Paper.ink)
                Text("Notiz oder Link").font(.body.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Paper.arrow)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background(Paper.card, in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    // MARK: Bereiche

    @ViewBuilder private var rosieSection: some View {
        let activeCare = care.tasks.filter { $0.status != .paused }
        section(.rosie) {
            tile(.rosie, "Fütterung", feedingSubtitle) {
                nav.present(.feeding)
            }
            if !rosie.content.schedules.isEmpty || !rosie.todayDoses.isEmpty {
                tile(.rosie, "Medikament", medicationSubtitle) { nav.present(.medication) }
            }
            if !activeCare.isEmpty {
                let due = activeCare.filter { care.doneToday($0.id) == nil && $0.status.rank < 2 }
                let overdue = due.contains { if case .overdue = $0.status { true } else { false } }
                tile(.rosie, "Pflege", due.isEmpty ? "nichts fällig" : "\(due.count) fällig", warning: overdue) { choosingCare = true }
            }
            // Issue #62: vergessene Runde nachträglich erfassen.
            tile(.rosie, "Gassi nachtragen", "vergessene Runde") { nav.present(.manualWalk) }
            tile(.rosie, "Gewicht", care.latestWeight.map { "zuletzt \(WeightText.kg($0.kg))" } ?? "noch kein Eintrag") {
                nav.present(.weighRosie)
            }
        }
    }

    @ViewBuilder private var privatSection: some View {
        section(.privat) {
            ForEach(personal.activeTrackers) { tracker in
                tile(.privat, tracker.title, PrivateText.amount(tracker.defaultAmount, unit: tracker.unit) ?? "ohne Standardmenge") {
                    nav.present(.intake(tracker))
                }
            }
            tile(.privat, "Gewicht", personal.latestWeight.map { "zuletzt \(WeightText.kg($0.kg))" } ?? "noch kein Eintrag") {
                nav.present(.weighPrivate)
            }
            if personal.activeTrackers.isEmpty && personal.store != nil {
                tile(.privat, "Routine anlegen", "z. B. Flohsamenschalen") { nav.present(.tracker(nil)) }
            }
        }
    }

    /// Gesundheit (#82): Rechnung (auch gescannt), Einreichung und Bescheid.
    @ViewBuilder private var healthSection: some View {
        section(.gesundheit) {
            tile(.gesundheit, "Rechnung scannen", "Kamera oder PDF") { nav.present(.healthInvoice(nil, scan: true)) }
            tile(.gesundheit, "Rechnung", "von Hand erfassen") { nav.present(.healthInvoice(nil, scan: false)) }
            if !health.invoices.isEmpty {
                let open = health.statuses.filter { $0.phase == .open }.count
                tile(.gesundheit, "Einreichen", open == 0 ? "nichts offen" : "\(open) nicht eingereicht") {
                    nav.present(.healthSubmission(payer: nil, invoiceIDs: []))
                }
                let pending = health.statuses.filter { $0.total.pending != 0 }.count
                tile(.gesundheit, "Bescheid", pending == 0 ? "nichts ausstehend" : "\(pending) ausstehend") {
                    nav.present(.healthDecision(payer: nil, invoiceIDs: [], editing: nil))
                }
            }
        }
    }

    /// Arbeit hat noch keine eigenen Einträge: nur mit vorhandenen Arbeit-Notizen, dann als Notiz im Bereich.
    @ViewBuilder private var arbeitSection: some View {
        let count = notes.notes.filter { $0.area == NoteArea.arbeit.rawValue }.count
        if count > 0 {
            section(.arbeit) {
                tile(.arbeit, "Notiz", count == 1 ? "1 Notiz" : "\(count) Notizen") { nav.present(.note(.arbeit)) }
            }
        }
    }

    // MARK: Texte

    private var feedingSubtitle: String {
        guard let snapshot = rosie.reservationSnapshot else { return "kein Futterplan" }
        return snapshot.open.first?.name ?? "Zusätzliche Fütterung"
    }

    private var medicationSubtitle: String {
        let schedules = rosie.todaySchedules
        if schedules.isEmpty { return rosie.todayDoses.isEmpty ? "heute keine" : "Einzelgaben" }
        let open = schedules.filter { rosie.dose(for: $0) == nil }
        if open.isEmpty { return "alle gegeben" }
        let dueNow = open.contains { rosie.isDue($0) }
        if !dueNow, let next = rosie.upcomingSchedule { return "\(open.count) offen · ab \(next.dueTime)" }
        return "\(open.count) offen"
    }

    // MARK: Bausteine

    private func section<Content: View>(_ area: PaperArea, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3).fill(area.color).frame(width: 9, height: 9)
                Text(area.title).font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
            }
            .padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) { content() }
        }
        .padding(.top, 4)
    }

    /// Zwei Spalten wie im Entwurf; bei sehr großer Schrift eine.
    private var columns: [GridItem] {
        typeSize.isAccessibilitySize ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
    }

    private func tile(_ area: PaperArea, _ title: String, _ subtitle: String, warning: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.semibold)).foregroundStyle(Paper.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle).font(.footnote.weight(warning ? .semibold : .regular))
                    .foregroundStyle(warning ? Paper.overdue : Paper.secondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Paper.card, in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Pflege über Erfassen: alle aktiven Aufgaben nach Fälligkeit; Plus öffnet das Abhaken mit Zeitpunkt und Notiz,
/// Wiegen-Aufgaben öffnen das Wiegen (das Gewicht hakt sie ab).
struct DCareChoiceView: View {
    @Environment(DNavigation.self) private var nav
    @Environment(CareModel.self) private var care

    var body: some View {
        let active = care.tasks.filter { $0.status != .paused }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let error = care.loadError {
                    PaperFootnote("Pflegedaten nicht vollständig lesbar: \(error)", warning: true)
                }
                PaperGroup {
                    ForEach(Array(active.enumerated()), id: \.element.id) { index, state in
                        if index > 0 { PaperDivider().padding(.leading, 60) }
                        row(state)
                    }
                }
                PaperFootnote("Pflegeaufgaben werden am Mac eingerichtet.")
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(Paper.background)
        .navigationTitle("Pflege")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ state: CareTaskState) -> some View {
        let done = care.doneToday(state.id)
        let overdue = if case .overdue = state.status { true } else { false }
        let open: () -> Void = {
            if state.task.recordsWeight { nav.present(.weighRosie) } else { nav.present(.careCompletion(state.id)) }
        }
        let rule = CareText.rule(state.task)
        return PaperRow(control: .plus(.rosie, label: state.task.recordsWeight ? "Gewicht eintragen" : "\(state.task.title) eintragen",
                                       action: open),
                        title: state.task.title,
                        subtitle: rule.prefix(1).uppercased() + rule.dropFirst(),
                        trailing: done.map { "erledigt \(DayKey.time($0.doneAt))" } ?? CareText.status(state.status),
                        status: done == nil && overdue ? .overdue : .normal,
                        onOpen: open)
    }
}
