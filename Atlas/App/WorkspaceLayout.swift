import SwiftUI

/// Shared window frame: native sidebar, toolbar title and storage status.
/// Content and navigation actions come from the scene root.
struct WorkspaceLayout<Content: View>: View {
    let area: WorkspaceArea
    let page: WorkspacePage
    let subtitle: String
    let selectPage: (WorkspacePage) -> Void
    let selectArea: (WorkspaceArea) -> Void
    @ViewBuilder let content: Content
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            WorkspaceSidebar(area: area, page: page, selectPage: selectPage, selectArea: selectArea)
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } detail: {
            HStack(spacing: 0) {
                // Collapsed sidebar keeps a narrow symbol rail instead of disappearing.
                if columns == .detailOnly {
                    HStack(spacing: 0) {
                        WorkspaceRail(area: area, page: page, selectPage: selectPage, selectArea: selectArea)
                        Divider()
                    }
                    .transition(.move(edge: .leading))
                }
                content
            }
            // Slide the rail in step with the sidebar so the content does not jump afterwards.
            .animation(.smooth(duration: 0.25), value: columns)
                .navigationTitle(page.title)
                .navigationSubtitle(subtitle)
                .toolbar {
                    ToolbarItem(placement: .status) {
                        HStack(spacing: 14) {
                            StorageStatus()
                            MacSyncStatus()
                        }
                        .padding(.horizontal, 6)
                    }
                }
        }
        .focusedSceneValue(\.workspaceCommands, WorkspaceCommands(pages: area.pages + WorkspacePage.global, select: selectPage))
    }
}

/// Placeholder for the later sync indicator described in docs/SYNC.md.
private struct StorageStatus: View {
    private let testStore = ProcessInfo.processInfo.environment["ATLAS_TEST_STORE"] != nil
    var body: some View {
        Label(testStore ? "Prüfkopie" : "Lokal gespeichert",
              systemImage: testStore ? "testtube.2" : "internaldrive")
            .labelStyle(.titleAndIcon)
            .font(.callout)
            .foregroundStyle(testStore ? Palette.orange : Palette.muted)
            .help(testStore ? "Änderungen nur im Teststand" : "Daten liegen auf diesem Mac")
    }
}
