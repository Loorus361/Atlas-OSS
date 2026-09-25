import SwiftUI

struct WorkspaceSidebar: View {
    let area: WorkspaceArea
    let page: WorkspacePage
    let selectPage: (WorkspacePage) -> Void
    let selectArea: (WorkspaceArea) -> Void

    var body: some View {
        List(selection: Binding(get: { page }, set: { if let value = $0 { selectPage(value) } })) {
            Section(area.rawValue) {
                ForEach(area.pages, id: \.self) { destination in
                    Label(destination.title, systemImage: destination.symbol)
                        .tag(destination)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            WorkspaceAreaSwitcher(area: area, selectArea: selectArea)
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
        }
    }
}
