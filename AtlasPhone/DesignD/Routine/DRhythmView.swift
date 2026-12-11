import SwiftUI

/// Rhythmus einer Einnahme oder des eigenen Wiegens (D11): ohne Rhythmus, täglich, alle n Tage, Wochentage.
/// Mit Rhythmus erscheint der Eintrag in Heute nur, wenn er fällig ist, und wird abgehakt; ohne Rhythmus („bei Bedarf“,
/// #86) trägt Plus jede Einnahme einzeln ein. Gespeichert nur auf diesem iPhone.
struct DRhythmView: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(DNavigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    let subject: PrivateRoutineSubject

    private enum Choice: Hashable { case none, daily, everyDays, weekdays, other }

    @State private var choice = Choice.none
    @State private var count = 2
    @State private var weekdays: Set<RhythmWeekday> = []
    /// Gespeicherte Regel, die sich hier nicht darstellen lässt (z. B. Wochen); bleibt, solange nichts anderes gewählt ist.
    @State private var other: Rhythm?
    @State private var loaded = false
    @State private var error: String?

    private var tracker: PrivateTracker? {
        if case .tracker(let id) = subject { personal.tracker(id) } else { nil }
    }

    private var rhythm: Rhythm? {
        switch choice {
        case .none: nil
        case .daily: .daily
        case .everyDays: .interval(count: count, unit: .day)
        case .weekdays: weekdays.isEmpty ? nil : .weekdays(weekdays)
        case .other: other
        }
    }

    private var canSave: Bool { personal.store != nil && !(choice == .weekdays && weekdays.isEmpty) }

    var body: some View {
        DRoutinePage(kicker: tracker == nil ? "Privat · Gewicht" : "Privat · Routine",
                     title: tracker?.title ?? "Wiegen") {
            if case .tracker = subject, tracker == nil {
                PaperFootnote("Diese Routine ist nicht mehr vorhanden.", warning: true)
            }
            if let tracker {
                PaperGroup {
                    Button { nav.present(.tracker(tracker)) } label: {
                        PaperFieldRow("Standardmenge") {
                            HStack(spacing: 8) {
                                PaperValueText(text: PrivateText.amount(tracker.defaultAmount, unit: tracker.unit) ?? "keine")
                                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Paper.arrow)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            DRoutineSectionTitle("Rhythmus")
            PaperGroup {
                DRadioRow(title: tracker == nil ? "Ohne Rhythmus" : "Bei Bedarf",
                          detail: tracker == nil ? "nur über Erfassen" : "Einzelgaben mit Plus, auch mehrmals",
                          selected: choice == .none) { choice = .none }
                PaperDivider().padding(.leading, 16)
                DRadioRow(title: "Täglich", selected: choice == .daily) { choice = .daily }
                PaperDivider().padding(.leading, 16)
                DRadioRow(title: choice == .everyDays ? "Alle \(count) Tage" : "Alle … Tage", selected: choice == .everyDays) {
                    choice = .everyDays
                }
                if choice == .everyDays {
                    PaperFieldRow("Abstand") {
                        HStack(spacing: 10) {
                            PaperValueText(text: "\(count) Tage")
                            PaperStepperCapsule(label: "Abstand in Tagen", coarse: 1, fine: 1) { step in
                                count = min(365, max(2, count + Int(step)))
                            }
                        }
                    }
                }
                PaperDivider().padding(.leading, 16)
                DRadioRow(title: "Wochentage", detail: choice == .weekdays ? nil : "z. B. Mo, Do",
                          selected: choice == .weekdays) { choice = .weekdays }
                if choice == .weekdays { weekdayChips }
                if let other {
                    PaperDivider().padding(.leading, 16)
                    DRadioRow(title: RhythmText.rule(other), detail: "bisher", selected: choice == .other) { choice = .other }
                }
            }
            PaperGroup {
                PaperFieldRow("In Heute") { PaperValueText(text: todayText) }
                if let tracker, rhythm != nil {
                    PaperDivider().padding(.leading, 16)
                    PaperFieldRow("Abhaken trägt ein") {
                        PaperValueText(text: "\(PrivateText.amount(tracker.defaultAmount, unit: tracker.unit) ?? "ohne Menge"), jetzt")
                    }
                }
            }
            PaperFootnote(tracker == nil ? "Nur auf diesem iPhone gespeichert, wird nicht abgeglichen."
                          : "Regelmäßig (täglich, alle … Tage, Wochentage): in Heute zum Abhaken, wenn fällig. Bei Bedarf: "
                            + "Plus trägt jede Einnahme einzeln ein. Nur auf diesem iPhone gespeichert, wird nicht abgeglichen.")
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: !canSave) { save() }
        }
        .onAppear(perform: load)
        .saveErrorAlert($error)
    }

    private var todayText: String {
        if rhythm != nil { return "wenn fällig" }
        return tracker == nil ? "nicht" : "bis heute erfasst"
    }

    private var weekdayChips: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(RhythmWeekday.allCases, id: \.self) { day in
                PaperChip(title: RhythmText.shortName(day), selected: weekdays.contains(day), selectedFill: PaperArea.privat.color,
                          selectedText: .white) {
                    if weekdays.contains(day) { weekdays.remove(day) } else { weekdays.insert(day) }
                }
                .accessibilityLabel(Self.longName(day))
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    private static func longName(_ day: RhythmWeekday) -> String {
        ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"][day.rawValue - 1]
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch personal.routine(for: subject)?.rhythm {
        case nil: choice = .none
        case .interval(1, .day): choice = .daily
        case .interval(let n, .day): choice = .everyDays; count = n
        case .weekdays(let days): choice = .weekdays; weekdays = days
        case let value?: other = value; choice = .other
        }
    }

    private func save() {
        do {
            try personal.setRhythm(rhythm, for: subject)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
