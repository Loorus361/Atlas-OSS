// swift-tools-version: 6.0
import PackageDescription

// The same domain sources are compiled by Xcode; this package runs focused logic checks.
let package = Package(
    name: "AtlasLogic",
    platforms: [.macOS(.v14)],
    products: [.library(name: "AtlasLogic", targets: ["AtlasLogic"])],
    targets: [
        // Gemeinsamer Rosie-Kern (AtlasRosie/Logic) plus Mac-Speicher und -Abläufe.
        .target(name: "AtlasLogic", path: ".",
                exclude: ["Atlas/Assets.xcassets", "AtlasPhone/Assets.xcassets", "Atlas.xcodeproj"],
                sources: ["AtlasRosie/Logic", "Atlas/Infrastructure", "Atlas/State"]),
        .testTarget(name: "AtlasLogicTests", dependencies: ["AtlasLogic"], path: "Tests/AtlasLogicTests"),
        // Abgleichsregeln der iPhone-Notizen; dieselben Dateien kompiliert Xcode in beide Apps.
        .target(name: "AtlasNotesLogic", path: "AtlasNotes/Logic"),
        .testTarget(name: "AtlasNotesLogicTests", dependencies: ["AtlasNotesLogic"], path: "Tests/AtlasNotesLogicTests")
    ]
)
