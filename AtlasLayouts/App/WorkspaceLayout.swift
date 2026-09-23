import SwiftUI

/// Shared window frame. Content and navigation actions come from the scene root.
struct WorkspaceLayout<Content: View>: View {
    let area: WorkspaceArea
    let page: WorkspacePage
    let selectPage: (WorkspacePage) -> Void
    let selectArea: (WorkspaceArea) -> Void
    @ViewBuilder let content: Content
    @State private var expanded = false

    var body: some View {
        HStack(spacing: 0) {
            WorkspaceSidebar(expanded: $expanded, area: area, page: page,
                             selectPage: selectPage, selectArea: selectArea)
            Divider()
            NavigationStack {
                VStack(spacing: 0) {
                    HStack(spacing: 9) {
                        Text("Atlas").fontWeight(.semibold)
                        Image(systemName: "chevron.right").font(.system(size: 9))
                        Text(area.rawValue)
                        Spacer()
                        Text(ProcessInfo.processInfo.environment["ATLAS_TEST_STORE"] != nil
                             ? "Prüfkopie · Änderungen nur im Teststand" : "Lokal gespeichert")
                            .foregroundStyle(Palette.muted)
                    }
                    .font(.system(size: 12)).padding(.horizontal, 28).padding(.vertical, 15)
                    .background(.white)
                    Divider()
                    content
                }
                .background(Palette.canvas)
            }
        }
        .tint(Palette.blue)
    }
}
