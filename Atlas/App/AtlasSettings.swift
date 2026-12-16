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
            #if ATLAS_PCC
            Tab("Belege", systemImage: "doc.viewfinder") {
                Form { HealthCloudSetting() }.formStyle(.grouped)
            }
            #endif
            Tab("KI-Zugriff", systemImage: "point.3.connected.trianglepath.dotted") {
                ScrollView {
                    MCPAccessPage().padding(24)
                }
                .background(Palette.canvas)
            }
        }
        .frame(width: 720, height: 640)
        .environment(\.locale, Locale(identifier: "de_DE"))
        .task { workspace.load() }
    }
}
