import SwiftUI

@main
struct AtlasLayoutsApp: App {
    @State private var workspace = FeedingWorkspace()

    var body: some Scene {
        Window("Atlas", id: "atlas") {
            AtlasRoot(workspace: workspace)
                .frame(minWidth: 720, minHeight: 520)
        }
        .defaultSize(width: 1240, height: 860)
        .windowResizability(.contentMinSize)
        .commands { AtlasCommands() }

        Settings {
            AtlasSettings(workspace: workspace)
        }
    }
}
