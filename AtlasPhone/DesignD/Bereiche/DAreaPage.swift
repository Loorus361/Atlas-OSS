import SwiftUI

/// Rahmen einer Bereichsseite (D4, D5): Kopf mit Symbol in Bereichsfarbe und großem Titel, Inhalt auf Papier,
/// „…“ oben rechts mit den Einstellungen des Bereichs (Bauregel 5).
struct DAreaPage<Content: View, MenuContent: View>: View {
    let area: PaperArea
    @ViewBuilder let menu: MenuContent
    @ViewBuilder let content: Content

    init(area: PaperArea, @ViewBuilder menu: () -> MenuContent, @ViewBuilder content: () -> Content) {
        self.area = area; self.menu = menu(); self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: area.symbol).font(.title3.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(area.color, in: .rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                    Text(area.title).font(.largeTitle.weight(.bold)).foregroundStyle(Paper.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                content
            }
            .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 24)
        }
        .background(Paper.background)
        .tint(Paper.ink)
        // Der Titel steht groß im Inhalt; die Leiste zeigt nur Zurück und „…“, der Name dient als Zurück-Beschriftung.
        .navigationTitle(area.title)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            if MenuContent.self != EmptyView.self {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu { menu } label: {
                        Image(systemName: "ellipsis").accessibilityLabel("Einstellungen \(area.title)")
                    }
                }
            }
        }
    }
}

extension DAreaPage where MenuContent == EmptyView {
    /// Bereich ohne eigene Einstellungen: kein „…“.
    init(area: PaperArea, @ViewBuilder content: () -> Content) {
        self.init(area: area, menu: { EmptyView() }, content: content)
    }
}

/// Statuskachel eines Moduls im Bereich (Bauregel 3): Name, Wert, kurze Angabe. Tippen öffnet das Modul.
struct DStatusTile: View {
    let label: String
    let value: String
    var detail: String?
    var status: PaperRow.Status = .normal
    /// Ziel des Tippens für VoiceOver, z. B. „Öffnet den Gassi-Verlauf“.
    var hint: String?
    let action: (() -> Void)?

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Paper.secondary)
            Text(value).font(.headline).foregroundStyle(valueColor).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(minHeight: 76)
        .background(Paper.card)

        if let action {
            Button(action: action) { content.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(hint ?? "")
        } else {
            content.accessibilityElement(children: .combine)
        }
    }

    private var valueColor: Color {
        switch status {
        case .normal: Paper.ink
        case .overdue: Paper.overdue
        case .running: Paper.running
        }
    }
}

/// Kacheln in einem Raster mit feinen Linien (Entwurf D4/D5). Spaltenzahl folgt der Schriftgröße, damit nichts
/// abgeschnitten wird: drei, ab großer Schrift zwei, bei Bedienungshilfen-Größen eine.
struct DTileGrid<Content: View>: View {
    /// Anzahl der Kacheln, um eine unvollständige letzte Reihe mit leeren Karten aufzufüllen.
    let count: Int
    var maxColumns = 3
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = typeSize.isAccessibilitySize ? 1 : (typeSize >= .xLarge ? min(2, maxColumns) : maxColumns)
        let fillers = (columns - count % columns) % columns
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: columns), spacing: 1) {
            content
            ForEach(0..<fillers, id: \.self) { _ in
                Paper.card.frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityHidden(true)
            }
        }
        .background(Paper.line)
        .clipShape(.rect(cornerRadius: 22))
    }
}

/// Warnzeile auf Papier (z. B. unlesbare Daten).
struct DWarningLine: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Paper.overdue)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6)
    }
}
