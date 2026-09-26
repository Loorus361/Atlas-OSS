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
            // Nur echtes Verlassen pausiert; auf dem Mac ist „inactive“ schon ein anderes Fenster vorne.
            if phase == .background { notes.sync.becameInactive() } else { notes.sync.becameActive() }
        }
        .defaultSize(width: 1240, height: 860)
        .windowResizability(.contentMinSize)
        .commands { AtlasCommands() }

        Settings {
            AtlasSettings(workspace: workspace)
        }
    }
}
