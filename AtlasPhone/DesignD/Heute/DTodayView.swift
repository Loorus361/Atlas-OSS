import SwiftUI

/// Heute (D1): Datum, Einstellungen oben rechts, Zustandszeile des Abgleichs bei Problemen (D12) und die
/// Bereichskarten in der gewählten Reihenfolge. Zeigt nur Fälliges; Später und Erledigtes stehen eingeklappt.
struct DTodayView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(DNavigation.self) private var nav
    @AppStorage(DAreaOrder.storageKey) private var orderRaw = DAreaOrder.defaultValue

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                header
                DSyncStateRow()
                DRunningWalkTile()
                ForEach(DAreaOrder.decode(orderRaw)) { area in
                    switch area {
                    case .rosie: DRosieCard()
                    case .privat: DPrivateCard()
                    case .gesundheit: DHealthCard()
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Paper.background)
        .toolbar(.hidden, for: .navigationBar)
        .tint(Paper.ink)
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dateText).font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
                Text("Heute").font(.largeTitle.weight(.bold)).foregroundStyle(Paper.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            Button { nav.push(.settings) } label: {
                Image(systemName: "slider.horizontal.3").font(.title3).foregroundStyle(Paper.ink)
                    .frame(width: 44, height: 44)
                    .background(Paper.card, in: .circle)
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Einstellungen für alle Bereiche")
        }
        .padding(.bottom, 4)
    }

    private var dateText: String {
        DayKey.date(rosie.today).map {
            $0.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE")))
        } ?? ""
    }
}

/// Zeigt Probleme beim Abgleich direkt auf der Startseite.
struct DSyncStateRow: View {
    @Environment(SyncEngine.self) private var sync
    @Environment(DNavigation.self) private var nav

    var body: some View {
        let snapshot = sync.snapshot
        if let text = Self.text(snapshot) {
            if case .failing(let since) = snapshot.connection, Date.now.timeIntervalSince(since) < SyncHealth.failureTolerance {
                // Die Farbe wechselt nur einmal, wenn die Fehlertoleranz abläuft.
                TimelineView(.explicit([since, since.addingTimeInterval(SyncHealth.failureTolerance)])) { context in
                    row(text, health: SyncHealth.evaluate(snapshot, now: context.date))
                }
            } else {
                row(text, health: SyncHealth.evaluate(snapshot, now: .now))
            }
        }
    }

    private func row(_ text: String, health: SyncHealth) -> some View {
        Button { nav.push(.sync) } label: {
            HStack(spacing: 10) {
                Circle().fill(Self.color(health)).frame(width: 10, height: 10)
                Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Paper.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Paper.arrow)
            }
            .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(Paper.card, in: .rect(cornerRadius: 22))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abgleich öffnen")
    }

    static func text(_ s: SyncSnapshot) -> String? {
        switch s.connection {
        case .reachable, .starting: return nil
        default: return SyncHealth.label(s, now: .now)
        }
    }

    static func color(_ health: SyncHealth) -> Color {
        switch health {
        case .good: Paper.running
        case .attention: Paper.dynamic(0xB7791F, dark: 0xE0A458)
        case .problem: Paper.overdue
        }
    }
}
