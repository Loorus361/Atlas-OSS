import SwiftUI

struct WorkspaceSidebar: View {
    @Binding var expanded: Bool
    let area: WorkspaceArea
    let page: WorkspacePage
    let selectPage: (WorkspacePage) -> Void
    let selectArea: (WorkspaceArea) -> Void
    var body: some View {
        VStack(alignment: expanded ? .leading : .center, spacing: 20) {
            Button {
                expanded.toggle()
            } label: {
                AtlasBrand(compact: !expanded).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .accessibilityLabel(expanded ? "Seitenleiste einklappen" : "Seitenleiste ausklappen")
            .help(expanded ? "Seitenleiste einklappen" : "Seitenleiste ausklappen")
            .keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
            VStack(spacing: 7) {
                ForEach(area.pages, id: \.self) { destination in
                    Button { selectPage(destination) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: destination.symbol).font(.system(size: 17)).frame(width: 22)
                            if expanded { Text(destination.title).font(.system(size: 12, weight: .medium)); Spacer() }
                        }
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .padding(.horizontal, expanded ? 10 : 0)
                        .foregroundStyle(page == destination ? Palette.blue : Palette.muted)
                        .background(page == destination ? Palette.blue.opacity(0.10) : .clear, in: .rect(cornerRadius: 9))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).help(destination.title).accessibilityLabel(destination.title)
                    .accessibilityAddTraits(page == destination ? .isSelected : [])
                }
            }
            Spacer()
            Button { selectPage(.settings) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "gearshape").font(.system(size: 17)).frame(width: 22)
                    if expanded { Text("Einstellungen").font(.system(size: 12, weight: .medium)); Spacer() }
                }
                .frame(maxWidth: .infinity).frame(height: 38)
                .foregroundStyle(page == .settings ? Palette.blue : Palette.muted)
                .contentShape(.rect)
            }
            .buttonStyle(.plain).help("Einstellungen · ⌘,").accessibilityLabel("Einstellungen")
            .keyboardShortcut(",", modifiers: .command)
            Divider()
            WorkspaceAreaSwitcher(expanded: expanded, area: area, selectArea: selectArea)
        }
        .padding(16).frame(width: expanded ? 216 : 76)
        .background(Color(red: 0.95, green: 0.96, blue: 0.975))
    }
}
