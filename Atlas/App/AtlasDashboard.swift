import SwiftUI

/// Tagesübersicht über die vorhandenen Bereiche. Fachaktionen und Korrekturen bleiben auf den Fachseiten.
struct AtlasDashboard: View {
    let workspace: FeedingWorkspace
    let navigate: (WorkspacePage) -> Void
    @Environment(GassiArchive.self) private var gassi
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    @Environment(HealthModel.self) private var health

    var body: some View {
        let now = workspace.currentInstant
        let today = DayKey.string(now)
        let open = workspace.document.schedules.filter { schedule in
            schedule.applies(to: today) && !workspace.document.administrations.contains {
                $0.scheduleID == schedule.id && $0.day == today && $0.voidedAt == nil
            }
        }
        // Nur zu den noch ausstehenden Einnahmezeiten aktualisieren. Die Bedingung für die
        // ganze Karte gehört ins Raster, damit vor der ersten Gabe keine leere Zelle bleibt.
        let upcoming = Set(open.map(\.effectiveDueMinute)).compactMap { minute in
            DayKey.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: now)
        }.filter { $0 > now && DayKey.string($0) == today }.sorted()
        PageScroll {
            if upcoming.isEmpty {
                cards(due: open.filter { $0.isDue(at: now) })
            } else {
                TimelineView(.explicit([now] + upcoming)) { context in
                    cards(due: open.filter { $0.isDue(at: context.date) })
                }
            }
        }
    }

    private func cards(due: [MedicationSchedule]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18, alignment: .top)], alignment: .leading, spacing: 18) {
            rosieCard(due: due)
            privateCard
            healthCard
        }
    }

    @ViewBuilder private func rosieCard(due: [MedicationSchedule]) -> some View {
        let walks = gassi.walks(on: workspace.today)
        let tasks = care.tasks.filter { $0.status.rank < 2 && care.doneToday($0.id) == nil }
        if workspace.currentPlan != nil || !due.isEmpty || !tasks.isEmpty || !walks.isEmpty
            || care.loadError != nil || gassi.error != nil {
            dashboardCard("Rosie", symbol: "dog.fill") {
                HStack(alignment: .top, spacing: 18) {
                    summary("Gassi", "\(walks.count) Runden")
                    if let day = workspace.activeDay {
                        summary("Fütterung", "\(day.completed.count) erfasst")
                        summary("Futter", "\(DisplayFormat.number(day.consumed)) kcal")
                    }
                }
                if let day = workspace.activeDay, day.nextMeal != nil {
                    link(day.nextMeal?.name ?? "Fütterung", detail: "\(DisplayFormat.number(day.draftKcal)) kcal vorgeschlagen", to: .rosie(.feeding))
                }
                medicationLinks(due)
                ForEach(tasks) { state in
                    link(state.task.title, detail: CareText.status(state.status), to: .rosie(.care))
                }
                if let walk = walks.max(by: { $0.startedAt < $1.startedAt }), !gassi.geometry(walk).segments.isEmpty {
                    Button { navigate(.rosie(.walks)) } label: {
                        GassiRouteMap(walk: walk, segments: gassi.geometry(walk).segments, dwells: gassi.geometry(walk).dwells)
                            .frame(height: 200)
                    }.buttonStyle(.plain).help("Gassi-Runde öffnen")
                }
                if let error = care.loadError { warning(error) }
                if let error = gassi.error { warning(error) }
                Button("Verlauf öffnen") { navigate(.rosie(.history)) }.buttonStyle(.link)
            }
        }
    }

    private func medicationLinks(_ due: [MedicationSchedule]) -> some View {
        ForEach(due) { schedule in
            link(schedule.name, detail: "\(schedule.dueTime) · \(MedicationUnit.display(amount: schedule.amount, unit: schedule.unit))", to: .rosie(.medications))
        }
    }

    @ViewBuilder private var privateCard: some View {
        let due = personal.activeTrackers.filter { tracker in
            if personal.routine(for: .tracker(tracker.id)) == nil { return personal.todayIntakes(for: tracker.id).isEmpty }
            return personal.routineDue(for: .tracker(tracker.id))?.isDue == true || personal.routineDueUnknown(for: .tracker(tracker.id))
        }
        let weightDue = personal.routineDue(for: .weight)?.isDue == true || personal.routineDueUnknown(for: .weight)
        if !due.isEmpty || weightDue || personal.loadError != nil {
            dashboardCard("Privat", symbol: "person") {
                summary("Routinen", "\(due.count) zu prüfen")
                ForEach(due) { tracker in
                    link(tracker.title, detail: personal.routineDue(for: .tracker(tracker.id))?.text ?? "Noch nicht eingetragen", to: .personal(.intakes))
                }
                if weightDue { link("Wiegen", detail: personal.routineDue(for: .weight)?.text ?? "Fälligkeit unbekannt", to: .personal(.weight)) }
                if let error = personal.loadError { warning(error) }
            }
        }
    }

    @ViewBuilder private var healthCard: some View {
        if !health.tasks.isEmpty || health.outstanding > 0 || health.loadError != nil {
            dashboardCard("Gesundheit", symbol: "cross.case") {
                summary("Noch nicht zurück", HealthText.money(health.outstanding))
                ForEach(health.tasks) { task in
                    link(task.invoiceID.flatMap(health.invoice)?.practice ?? "Beitragsrückerstattung", detail: HealthText.task(task), to: .health(.overview))
                }
                if health.outstanding > 0 { Button("Rechnungen öffnen") { navigate(.health(.invoices)) }.buttonStyle(.link) }
                if let error = health.loadError { warning(error) }
            }
        }
    }

    private func dashboardCard(_ title: String, symbol: String, @ViewBuilder content: () -> some View) -> some View {
        Surface(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                Label(title, systemImage: symbol).font(.title2.weight(.semibold))
                content()
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func summary(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(Palette.muted)
            Text(value).font(.callout.weight(.medium)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func link(_ title: String, detail: String, to page: WorkspacePage) -> some View {
        VStack(spacing: 8) {
            Divider()
            Button { navigate(page) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).foregroundStyle(.primary)
                        Text(detail).font(.caption).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.plain)
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Palette.orange)
    }
}
