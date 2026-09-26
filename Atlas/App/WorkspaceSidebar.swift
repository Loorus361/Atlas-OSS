import SwiftUI

struct WorkspaceSidebar: View {
    let area: WorkspaceArea
    let page: WorkspacePage
    let selectPage: (WorkspacePage) -> Void
    let selectArea: (WorkspaceArea) -> Void

    var body: some View {
        List(selection: Binding(get: { page }, set: { if let value = $0 { selectPage(value) } })) {
            Section {
                ForEach(WorkspacePage.global, id: \.self) { destination in
                    Label(destination.title, systemImage: destination.symbol)
                        .tag(destination)
                }
            }
            Section(area.rawValue) {
                ForEach(area.pages, id: \.self) { destination in
                    Label(destination.title, systemImage: destination.symbol)
                        .tag(destination)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider().padding(.horizontal, 12)
                WorkspaceAreaSwitcher(area: area, selectArea: selectArea)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
    }
}

/// Symbol-only navigation shown while the sidebar is collapsed.
struct WorkspaceRail: View {
    let area: WorkspaceArea
    let page: WorkspacePage
    let selectPage: (WorkspacePage) -> Void
    let selectArea: (WorkspaceArea) -> Void

    var body: some View {
        VStack(spacing: 4) {
            ForEach(WorkspacePage.global + area.pages, id: \.self) { destination in
                Button { selectPage(destination) } label: {
                    Image(systemName: destination.symbol)
                        .font(.system(size: 15))
                        .frame(width: 36, height: 32)
                        .foregroundStyle(page == destination ? Palette.blue : Palette.muted)
                        .background(page == destination ? Palette.blue.opacity(0.15) : .clear, in: .rect(cornerRadius: 8))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(destination.title)
                .accessibilityLabel(destination.title)
                .accessibilityAddTraits(page == destination ? .isSelected : [])
            }
            Spacer()
            WorkspaceAreaSwitcher(area: area, selectArea: selectArea, compact: true)
        }
        .padding(.vertical, 10)
        .frame(width: 52)
        .frame(maxHeight: .infinity)
        .background(.thinMaterial)
    }
}
