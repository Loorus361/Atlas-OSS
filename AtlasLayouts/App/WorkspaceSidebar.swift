import SwiftUI

struct WorkspaceSidebar: View {
    @Binding var expanded: Bool
    let area: WorkspaceArea
    let page: WorkspacePage
    let selectPage: (WorkspacePage) -> Void
    let selectArea: (WorkspaceArea) -> Void
    var body: some View {
        VStack(alignment: expanded ? .leading : .center, spacing: 20) {
            AtlasBrand(compact: !expanded).padding(.top, 8)
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sidebar.left").frame(width: 22)
                    if expanded { Text("Einklappen").font(.system(size: 12)); Spacer() }
                }.frame(height: 34).contentShape(.rect)
            }
            .buttonStyle(.plain)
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
            Menu {
                ForEach(WorkspaceArea.allCases) { item in
                    Button { selectArea(item) } label: {
                        Label(item.rawValue, systemImage: area == item ? "checkmark" : item.symbol)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: area.symbol).font(.system(size: 19)).frame(width: 34, height: 36)
                        .background(Palette.blue.opacity(0.08), in: .circle)
                    if expanded {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(area.rawValue).font(.system(size: 12, weight: .semibold))
                            Text("Bereich wechseln").font(.system(size: 10)).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                    }
                }
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .accessibilityLabel("Bereich wechseln, aktuell \(area.rawValue)")
            .help("Bereich wechseln")
        }
        .padding(16).frame(width: expanded ? 216 : 76)
        .background(Color(red: 0.95, green: 0.96, blue: 0.975))
    }
}
