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
                    case .arbeit: DWorkCard()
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

/// Bereich Arbeit: nur sichtbar, wenn es Notizen im Bereich Arbeit gibt; öffnet die Notizen dieses Bereichs.
struct DWorkCard: View {
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav

    var body: some View {
        let count = notes.notes.filter { $0.knownArea == .arbeit }.count
        if count > 0 {
            PaperAreaCard(area: .arbeit, summary: count == 1 ? "1 Notiz" : "\(count) Notizen", hasContent: false,
                          openArea: { nav.push(.notes(.arbeit)) }) { EmptyView() }
        }
    }
}

/// Zustandszeile des Abgleichs (D12): nur bei echten Problemen (offline, gestört, abgemeldet, Konflikt).
/// „Nur lokal“ (z. B. Atlas Beta ohne Server) und kurzes Warten aufs Hochladen erscheinen hier nicht.
struct DSyncStateRow: View {
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let snapshot = notes.sync.snapshot
            if let text = Self.text(snapshot) {
                Button { nav.push(.sync) } label: {
                    HStack(spacing: 10) {
                        Circle().fill(Self.color(SyncHealth.evaluate(snapshot, now: context.date))).frame(width: 10, height: 10)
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
        }
    }

    static func text(_ s: SyncSnapshot) -> String? {
        var parts: [String] = []
        switch s.connection {
        case .offline: parts.append("Offline")
        case .failing: parts.append("Abgleich gestört")
        case .signedOut: parts.append("Nicht angemeldet")
        case .reachable, .notConfigured: break
        }
        guard !parts.isEmpty || s.conflicts > 0 else { return nil }
        if s.pending > 0 { parts.append("\(s.pending) ausstehend") }
        if s.conflicts > 0 { parts.append(s.conflicts == 1 ? "1 Konflikt" : "\(s.conflicts) Konflikte") }
        return parts.joined(separator: " · ")
    }

    static func color(_ health: SyncHealth) -> Color {
        switch health {
        case .good: Paper.running
        case .attention: Paper.dynamic(0xB7791F, dark: 0xE0A458)
        case .problem: Paper.overdue
        }
    }
}
