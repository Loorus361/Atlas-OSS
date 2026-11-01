import SwiftUI

/// Standard settings window (Atlas → Einstellungen …, ⌘,).
struct AtlasSettings: View {
    let workspace: FeedingWorkspace
    var body: some View {
        TabView {
            Tab("Daten & Sicherung", systemImage: "externaldrive") {
                ScrollView {
                    FeedingDataPage(workspace: workspace).padding(24)
                }
                .background(Palette.canvas)
            }
            Tab("KI-Zugriff", systemImage: "point.3.connected.trianglepath.dotted") {
                ScrollView {
                    MCPAccessPage().padding(24)
                }
                .background(Palette.canvas)
            }
        }
        .frame(width: 640, height: 600)
        .environment(\.locale, Locale(identifier: "de_DE"))
        .task { workspace.load() }
    }
}
