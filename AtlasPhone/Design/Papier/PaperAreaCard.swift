#if ATLAS_BETA
import SwiftUI

/// Bereichskarte in Heute (D1): Kopf mit Symbol in Bereichsfarbe, Titel (öffnet den Bereich), „n offen“ und
/// Einklappknopf. Der Einklappzustand wird je Bereich auf diesem Gerät gemerkt. Ohne Inhalt entfällt der Einklappknopf.
struct PaperAreaCard<Content: View>: View {
    let area: PaperArea
    /// Kurzer Zustand rechts im Kopf, z. B. „3 offen“.
    var summary: String?
    var hasContent = true
    let openArea: () -> Void
    @ViewBuilder let content: Content
    @AppStorage private var collapsed: Bool

    init(area: PaperArea, summary: String? = nil, hasContent: Bool = true, collapsedByDefault: Bool = false,
         openArea: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.area = area; self.summary = summary; self.hasContent = hasContent; self.openArea = openArea
        self.content = content()
        _collapsed = AppStorage(wrappedValue: collapsedByDefault, "paper.card.\(area.rawValue).collapsed")
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if hasContent && !collapsed { content }
        }
        .background(Paper.card, in: .rect(cornerRadius: 22))
        .clipShape(.rect(cornerRadius: 22))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: openArea) {
                HStack(spacing: 10) {
                    Image(systemName: area.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(area.color, in: .rect(cornerRadius: 9))
                    Text(area.title).font(.body.weight(.semibold)).foregroundStyle(Paper.ink)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Paper.arrow)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 52).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bereich \(area.title) öffnen")
            if let summary {
                Text(summary).font(.subheadline).foregroundStyle(Paper.secondary).monospacedDigit()
            }
            if hasContent {
                Button { withAnimation(.snappy) { collapsed.toggle() } } label: {
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up").font(.caption.weight(.heavy))
                        .foregroundStyle(Paper.ink)
                        .frame(width: 28, height: 28).background(Paper.surface, in: .circle)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(collapsed ? "\(area.title) ausklappen" : "\(area.title) einklappen")
            }
        }
        .padding(.leading, 16).padding(.trailing, hasContent ? 4 : 16)
    }
}
#endif
