// swift-tools-version: 6.4
import PackageDescription

// The same domain sources are compiled by Xcode; this package runs focused logic checks.
let package = Package(
    name: "AtlasLogic",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [.library(name: "AtlasLogic", targets: ["AtlasLogic"])],
    dependencies: [.package(url: "https://github.com/groue/GRDB.swift", exact: "7.11.1")],
    targets: [
        // Tests verwenden einen lokalen Ersatz für iCloud.
        .target(name: "AtlasCloudLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasCloud", sources: ["Logic", "Storage", "Rules", "Sync"]),
        .testTarget(name: "AtlasCloudLogicTests", dependencies: ["AtlasCloudLogic", "AtlasLogic", "AtlasCareLogic",
                     "AtlasPrivateLogic", "AtlasHealthLogic", "AtlasGassiLogic"], path: "Tests/AtlasCloudLogicTests"),
        // Gemeinsamer Rhythmus (Pflege, Einnahmen, Wiegen); in den Apps Teil des App-Moduls.
        .target(name: "AtlasRhythmLogic", path: "AtlasRhythm", sources: ["Logic"]),
        .testTarget(name: "AtlasRhythmLogicTests", dependencies: ["AtlasRhythmLogic"], path: "Tests/AtlasRhythmLogicTests"),
        .target(name: "AtlasPrivateLogic", dependencies: ["AtlasRhythmLogic", .product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasPrivate", sources: ["Logic", "Storage", "State", "Sync/PrivateServerTypes.swift"]),
        .testTarget(name: "AtlasPrivateLogicTests", dependencies: ["AtlasPrivateLogic", "AtlasRhythmLogic"], path: "Tests/AtlasPrivateLogicTests"),
        // Bereich Gesundheit: Rechnungen, Einreichungen, Bescheide (Issue #82, docs/GESUNDHEIT.md).
        .target(name: "AtlasHealthLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
                path: ".", exclude: ["Atlas", "AtlasPhone", "AtlasPhoneWidgets", "Atlas.xcodeproj", "build", "local-data",
                                     "docs", "script", "config", "AtlasCare", "AtlasCloud", "AtlasGassi", "AtlasMCP", "AtlasPrivate",
                                     "AtlasReminders", "AtlasRhythm", "AtlasRosie", "Tests", "AtlasHealth/Resources", "AtlasHealth/Sync/HealthSync.swift"],
                sources: ["AtlasHealth/Logic", "AtlasHealth/Storage", "AtlasHealth/State", "AtlasHealth/Sync/HealthServerTypes.swift",
                          "AtlasHealth/Display", "AtlasHealth/Scan", "AtlasIntelligence"]),
        .testTarget(name: "AtlasHealthLogicTests", dependencies: ["AtlasHealthLogic"], path: "Tests/AtlasHealthLogicTests"),
        .target(name: "AtlasCareLogic", dependencies: ["AtlasRhythmLogic", .product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasCare", sources: ["Logic", "Storage", "State", "Sync/CareServerTypes.swift", "Display/WeightText.swift"]),
        .testTarget(name: "AtlasCareLogicTests", dependencies: ["AtlasCareLogic"], path: "Tests/AtlasCareLogicTests"),
        .target(name: "AtlasGassiLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasGassi", sources: ["Logic", "Storage", "Sync/GassiServerTypes.swift", "Display"]),
        .testTarget(name: "AtlasGassiLogicTests", dependencies: ["AtlasGassiLogic"],
                    path: "Tests/AtlasGassiLogicTests"),
        // Gemeinsamer Rosie-Kern (AtlasRosie/Logic) plus Mac-Speicher und -Abläufe.
        .target(name: "AtlasLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")], path: ".",
                // Alles außer den drei Quellordnern ausschließen, damit Build-Ausgaben und Daten nicht als Ressourcen gelten.
                exclude: ["Atlas/Assets.xcassets", "AtlasPhone", "Atlas.xcodeproj", "build", "local-data", "docs", "script", "config"],
                sources: ["AtlasRosie/Logic", "AtlasRosie/Storage", "AtlasRosie/Sync/RosieServerTypes.swift", "Atlas/Infrastructure", "Atlas/State"]),
        .testTarget(name: "AtlasLogicTests", dependencies: ["AtlasLogic"], path: "Tests/AtlasLogicTests"),
        // Gemeinsamer Erinnerungskern (Issue #57); die Zustellung (Delivery/) kompiliert nur die iPhone-App.
        .target(name: "AtlasRemindersLogic", path: "AtlasReminders", sources: ["Logic", "Storage"]),
        .testTarget(name: "AtlasRemindersLogicTests", dependencies: ["AtlasRemindersLogic"], path: "Tests/AtlasRemindersLogicTests"),
        // Lokaler, rein lesender MCP-Server; läuft in der Mac-App, die dieselben Dateien kompiliert. Hier nur für Tests.
        // Nutzt die Fachkerne über `@testable import` (in der App ein Modul).
        .target(name: "AtlasMCPLogic", dependencies: ["AtlasLogic", "AtlasGassiLogic", "AtlasCareLogic", "AtlasPrivateLogic",
                                                      "AtlasHealthLogic", "AtlasRhythmLogic"],
                path: "AtlasMCP"),
        .testTarget(name: "AtlasMCPTests", dependencies: ["AtlasMCPLogic"], path: "Tests/AtlasMCPTests")
    ]
)
