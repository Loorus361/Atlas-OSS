// swift-tools-version: 6.0
import PackageDescription

// The same domain sources are compiled by Xcode; this package runs focused logic checks.
let package = Package(
    name: "AtlasLogic",
    platforms: [.macOS(.v14)],
    products: [.library(name: "AtlasLogic", targets: ["AtlasLogic"])],
    targets: [
        .target(name: "AtlasLogic", path: "Atlas", exclude: ["App", "Design", "Features", "Assets.xcassets"], sources: ["Domain", "Infrastructure", "State"]),
        .testTarget(name: "AtlasLogicTests", dependencies: ["AtlasLogic"], path: "Tests/AtlasLogicTests"),
        // Abgleichsregeln der iPhone-Notizen; dieselben Dateien kompiliert Xcode in AtlasPhone.
        .target(name: "AtlasNotesLogic", path: "AtlasPhone/Notes/Logic"),
        .testTarget(name: "AtlasNotesLogicTests", dependencies: ["AtlasNotesLogic"], path: "Tests/AtlasNotesLogicTests")
    ]
)
