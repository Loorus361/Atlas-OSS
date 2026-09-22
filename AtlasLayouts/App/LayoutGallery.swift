import SwiftUI

struct LayoutGallery: View {
    @State private var direction = LayoutDirection.focus
    @State private var session = DemoSession()

    var body: some View {
        VStack(spacing: 0) {
            comparisonBar
            Divider()
            Group {
                switch direction {
                case .compass: WorkspaceLayout(session: session, style: .compass)
                case .journal: JournalLayout(session: session)
                case .studio: StudioLayout(session: session)
                case .focus: WorkspaceLayout(session: session, style: .focus)
                case .mosaic: MosaicLayout(session: session)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "viewfinder")
                Text(direction.assessment)
                Spacer(minLength: 8)
                Button("Beispiele zurücksetzen") { session = DemoSession() }
                    .buttonStyle(.link)
                Text("\(direction.rawValue) / 5").monospacedDigit()
            }
            .font(.system(size: 11))
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 22)
            .padding(.vertical, 11)
            .background(.white)
        }
        .environment(\.locale, Locale(identifier: "de_DE"))
        .foregroundStyle(Palette.ink)
        .tint(direction.accent)
        .sheet(item: $session.sheet) { selection in
            if selection == .newFood {
                FeedingEntrySheet(session: session)
            } else {
                DemoDetailSheet(selection: selection, session: session)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let notice = session.notice {
                HStack {
                    Label(notice, systemImage: "checkmark.circle.fill")
                    Spacer()
                    Button("Schließen", systemImage: "xmark") { session.notice = nil }
                        .labelStyle(.iconOnly)
                }
                .font(.callout)
                .padding(12)
                .background(Color.white)
            }
        }
    }

    private var comparisonBar: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ATLAS").font(.system(size: 12, weight: .bold)).tracking(3)
                Text("Designstudie").font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 5) {
                ForEach(LayoutDirection.allCases) { item in
                    Button {
                        direction = item
                    } label: {
                        HStack(spacing: 8) {
                            Text(String(format: "%02d", item.rawValue))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(direction == item ? item.accent : Palette.muted)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.system(size: 12, weight: .semibold))
                                Text(item.subtitle).font(.system(size: 9)).foregroundStyle(Palette.muted)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 11)
                        .background(direction == item ? item.accent.opacity(0.10) : Color.clear, in: .rect(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(direction == item ? item.accent.opacity(0.22) : .clear)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Layout \(item.rawValue): \(item.title)")
                    .accessibilityAddTraits(direction == item ? .isSelected : [])
                }
            }
            Text("BEISPIELDATEN")
                .font(.system(size: 9, weight: .semibold)).tracking(1)
                .foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 22).padding(.vertical, 10)
        .background(.white)
    }
}
