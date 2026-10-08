#if ATLAS_BETA
import SwiftUI

/// Bereichskarte Privat in Heute (D1). Einnahmen haben noch keinen Rhythmus (Scheibe 6): Ein aktiver Tracker steht
/// als Plus-Zeile in Heute, bis er heute einmal erfasst ist; weitere Einnahmen über Erfassen oder den Bereich.
/// Heute Erfasstes (Einnahmen, eigenes Gewicht) steht eingeklappt unter „Erledigt“.
struct DPrivateCard: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(DNavigation.self) private var nav
    @State private var showsDone = false

    var body: some View {
        let open = personal.activeTrackers.filter { personal.todayIntakes(for: $0.id).isEmpty }
        let intakes = personal.intakes.filter { $0.day == personal.today }.sorted { $0.takenAt < $1.takenAt }
        let weights = personal.weights.filter { $0.day == personal.today }
        let doneCount = intakes.count + weights.count
        let hasContent = !open.isEmpty || doneCount > 0 || personal.loadError != nil

        PaperAreaCard(area: .privat, summary: open.isEmpty ? nil : "\(open.count) offen", hasContent: hasContent,
                      openArea: { nav.push(.privat) }) {
            ForEach(open) { tracker in
                PaperDivider()
                PaperRow(control: .plus(.privat, label: "\(tracker.title) erfassen", action: { nav.present(.intake(tracker)) }),
                         title: tracker.title, subtitle: PrivateText.amount(tracker.defaultAmount, unit: tracker.unit),
                         onOpen: { nav.present(.intake(tracker)) })
            }
            if let error = personal.loadError {
                PaperDivider()
                Label("Private Daten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Paper.overdue)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
            if doneCount > 0 {
                PaperDivider()
                PaperDisclosureRow(title: "Erledigt", summary: summary(intakes: intakes.count, weights: weights.count),
                                   count: doneCount, symbol: "checkmark.circle", expanded: $showsDone)
                if showsDone {
                    ForEach(intakes) { intake in
                        PaperDivider()
                        PaperRow(control: .doneMark, title: personal.tracker(intake.trackerID)?.title ?? "Entfernter Tracker",
                                 subtitle: PrivateText.amount(intake.amount, unit: intake.unit) ?? "ohne Menge",
                                 trailing: PrivateText.time(intake.takenAt),
                                 onOpen: { nav.present(.intakeCorrection(intake)) })
                    }
                    ForEach(weights) { weight in
                        PaperDivider()
                        PaperRow(control: .doneMark, title: "Gewicht", subtitle: WeightText.kg(weight.kg),
                                 onOpen: { nav.push(.privateWeight) })
                    }
                }
            }
        }
    }

    private func summary(intakes: Int, weights: Int) -> String {
        var parts: [String] = []
        if intakes > 0 { parts.append(intakes == 1 ? "1 Einnahme" : "\(intakes) Einnahmen") }
        if weights > 0 { parts.append("Gewicht") }
        return parts.joined(separator: " · ")
    }
}
#endif
