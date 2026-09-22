// swift-tools-version: 6.0
import PackageDescription

// The same domain sources are compiled by Xcode; this package runs focused logic checks.
let package = Package(
    name: "AtlasLogic",
    platforms: [.macOS(.v14)],
    products: [.library(name: "AtlasLogic", targets: ["AtlasLogic"])],
    targets: [
        .target(name: "AtlasLogic", path: "AtlasLayouts", exclude: ["App", "Design", "Features", "Layouts", "PreviewData", "Assets.xcassets"], sources: ["Domain", "Infrastructure", "State"]),
        .testTarget(name: "AtlasLogicTests", dependencies: ["AtlasLogic"], path: "Tests/AtlasLogicTests")
    ]
)
