import SwiftUI

@main
struct AtlasLayoutsApp: App {
    var body: some Scene {
        Window("Atlas", id: "atlas") {
            AtlasRoot()
                .frame(minWidth: 1060, minHeight: 740)
                .preferredColorScheme(.light)
        }
        .defaultSize(width: 1320, height: 900)
        .windowResizability(.contentMinSize)
        Window("Atlas · Designstudien", id: "layouts") {
            LayoutGallery().frame(minWidth: 1060, minHeight: 740).preferredColorScheme(.light)
        }.defaultSize(width: 1320, height: 900)
    }
}
