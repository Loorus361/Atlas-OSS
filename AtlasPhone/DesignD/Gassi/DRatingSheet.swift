import SwiftUI

/// Runde bewerten nach „Beenden“ (D9, Entscheidung 7): kurz, − und +, jede Änderung speichert sofort, ein Knopf
/// „Fertig“. Zeigt denselben Stand wie das Detail während der Runde (D18). „Runde“ öffnet das Rundenblatt.
struct DRatingSheet: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(DNavigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    let walkID: UUID

    var body: some View {
        Group {
            if let walk = gassi.walks.first(where: { $0.id == walkID }) {
                if walk.isRunning { DRunningWalkView(walk: walk) } else { content(walk) }
            } else {
                DWalkMissingView()
            }
        }
        .presentationBackground(Paper.background)
        .tint(Paper.ink)
    }

    private func content(_ walk: GassiWalk) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                header(walk)
                DWalkObservationCards(walk: walk, scoreStyle: .slider)
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Paper.background)
        .safeAreaInset(edge: .bottom) {
            PaperPrimaryButton(title: "Fertig") { dismiss() }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 8)
        }
    }

    private func header(_ walk: GassiWalk) -> some View {
        let end = walk.endedAt ?? walk.startedAt
        let text = VStack(alignment: .leading, spacing: 2) {
            Text("\(walk.isManualEntry ? "Runde nachgetragen" : "Runde beendet") · \(DayKey.time(walk.startedAt))–\(DayKey.time(end))")
                .font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary).monospacedDigit()
            Text("\(GassiText.duration(walk.activeDuration(at: end))) · \(GassiText.distance(gassi.summary(walk).distanceMeters, of: walk))")
                .font(.title.weight(.bold)).foregroundStyle(Paper.ink).monospacedDigit()
                .accessibilityAddTraits(.isHeader)
        }
        let open = Button { nav.present(.walk(walk.id)) } label: {
            HStack(spacing: 4) {
                Text("Runde")
                Image(systemName: "chevron.right").font(.footnote.weight(.bold))
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(PaperArea.rosie.dark)
            .padding(.leading, 16).padding(.trailing, 14)
            .frame(minHeight: 44)
            .background(Paper.card, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Rundenblatt öffnen")
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) { text; Spacer(minLength: 0); open }
            VStack(alignment: .leading, spacing: 10) { text; open }
        }
    }
}
