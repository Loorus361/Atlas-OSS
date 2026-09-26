import SwiftUI

@main
struct AtlasApp: App {
    @State private var workspace = FeedingWorkspace()
    @State private var notes = NotesModel.makeDefault()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        Window("Atlas", id: "atlas") {
            AtlasRoot(workspace: workspace)
                .frame(minWidth: 720, minHeight: 520)
                .environment(notes)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { notes.sync.becameActive() } else { notes.sync.becameInactive() }
        }
        .defaultSize(width: 1240, height: 860)
        .windowResizability(.contentMinSize)
        .commands { AtlasCommands() }

        Settings {
            AtlasSettings(workspace: workspace)
        }
    }
}
