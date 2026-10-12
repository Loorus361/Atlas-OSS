import SwiftUI

/// Ziele der Routine-Seiten: Rhythmus einer Einnahme bzw. des eigenen Wiegens (D11) und Richtzeiten der Mahlzeiten.
/// Aufruf z. B. `nav.push(.routine(.tracker(tracker.id)))`, `nav.push(.routine(.privateWeight))`,
/// `nav.push(.routine(.mealTimes))`, Einnahmezeiten der Medikamente `nav.push(.routine(.medicationSchedules))`.
enum DRoutineTarget: Hashable {
    case tracker(UUID)
    case privateWeight
    case mealTimes
    case medicationSchedules
    /// `nil` legt eine neue Einnahmezeit an.
    case medicationSchedule(UUID?)
}

struct DRoutineView: View {
    let target: DRoutineTarget

    var body: some View {
        switch target {
        case .tracker(let id): DRhythmView(subject: .tracker(id))
        case .privateWeight: DRhythmView(subject: .weight)
        case .mealTimes: DMealTimesView()
        case .medicationSchedules: DMedicationSchedulesView()
        case .medicationSchedule(let id): DMedicationScheduleEditor(scheduleID: id)
        }
    }
}

/// Seitenrahmen in Papier wie das Blatt in D11, aber als gepushte Seite: Kopf mit Bereich · Art und Titel, Karten,
/// Hauptknopf in Tinte unten anstelle der Leiste.
struct DRoutinePage<Content: View, Bottom: View>: View {
    let kicker: String
    let title: String
    @ViewBuilder let content: Content
    @ViewBuilder let bottom: Bottom

    init(kicker: String, title: String, @ViewBuilder content: () -> Content, @ViewBuilder bottom: () -> Bottom) {
        self.kicker = kicker; self.title = title; self.content = content(); self.bottom = bottom()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kicker).font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
                    Text(title).font(.title.weight(.bold)).foregroundStyle(Paper.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                content
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16)
        }
        .background(Paper.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottom
                .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
                .background(Paper.background.opacity(0.96))
        }
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .navigationBarTitleDisplayMode(.inline)
        // „Sichern“ steht unten an der Stelle der Leiste.
        .dHidesBottomBar()
    }
}

/// Abschnittsüberschrift über einer Karte („Rhythmus“).
struct DRoutineSectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
            .padding(.horizontal, 16)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Auswahlzeile mit Kreis links (gewählt: Haken in Bereichsfarbe), Titel und Hinweis rechts (D11).
struct DRadioRow: View {
    let title: String
    var detail: String?
    let selected: Bool
    var area: PaperArea = .privat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    if selected {
                        Circle().fill(area.color).frame(width: 24, height: 24)
                        Image(systemName: "checkmark").font(.caption.weight(.heavy)).foregroundStyle(.white)
                    } else {
                        Circle().strokeBorder(Paper.outline, lineWidth: 2).frame(width: 24, height: 24)
                    }
                }
                .frame(width: 44)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        label
                        Spacer(minLength: 8)
                        detailText
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        label
                        detailText
                    }
                }
            }
            .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var label: some View {
        Text(title).fontWeight(selected ? .semibold : .regular).foregroundStyle(Paper.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var detailText: some View {
        if let detail {
            Text(detail).font(.footnote).foregroundStyle(Paper.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
