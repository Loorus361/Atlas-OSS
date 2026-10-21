// swift-tools-version: 6.4
import PackageDescription

// The same domain sources are compiled by Xcode; this package runs focused logic checks.
let package = Package(
    name: "AtlasLogic",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [.library(name: "AtlasLogic", targets: ["AtlasLogic"])],
    dependencies: [.package(url: "https://github.com/groue/GRDB.swift", exact: "7.11.1")],
    targets: [
        // iCloud-Abgleich (Issue #102): Abbildung des iCloud-Stands und nachgebildete Serverfunktionen; der CloudKit-Zugriff
        // selbst (AtlasCloud/Sync) kompiliert nur in den Apps.
        .target(name: "AtlasCloudLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasCloud", sources: ["Logic", "Storage", "Rules"]),
        .testTarget(name: "AtlasCloudLogicTests", dependencies: ["AtlasCloudLogic"], path: "Tests/AtlasCloudLogicTests"),
        // Gemeinsamer Rhythmus (Pflege, Einnahmen, Wiegen); in den Apps Teil des App-Moduls.
        .target(name: "AtlasRhythmLogic", path: "AtlasRhythm", sources: ["Logic"]),
        .testTarget(name: "AtlasRhythmLogicTests", dependencies: ["AtlasRhythmLogic"], path: "Tests/AtlasRhythmLogicTests"),
        .target(name: "AtlasPrivateLogic", dependencies: ["AtlasRhythmLogic", .product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasPrivate", sources: ["Logic", "Storage", "State", "Sync/PrivateServerTypes.swift"]),
        .testTarget(name: "AtlasPrivateLogicTests", dependencies: ["AtlasPrivateLogic", "AtlasRhythmLogic", "AtlasCloudLogic"], path: "Tests/AtlasPrivateLogicTests"),
        // Bereich Gesundheit: Rechnungen, Einreichungen, Bescheide (Issue #82, docs/GESUNDHEIT.md).
        .target(name: "AtlasHealthLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasHealth", sources: ["Logic", "Storage", "State", "Sync/HealthServerTypes.swift", "Display"]),
        .testTarget(name: "AtlasHealthLogicTests", dependencies: ["AtlasHealthLogic", "AtlasCloudLogic"], path: "Tests/AtlasHealthLogicTests"),
        .target(name: "AtlasCareLogic", dependencies: ["AtlasRhythmLogic", .product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasCare", sources: ["Logic", "Storage", "State", "Sync/CareServerTypes.swift", "Display/WeightText.swift"]),
        // Einmalige Übernahme von Gewicht und Zielgewicht (Issue #7); kein App-Bestandteil.
        .executableTarget(name: "CareImport", dependencies: ["AtlasCareLogic", .product(name: "GRDB", package: "GRDB.swift")],
                          path: "script/care-import"),
        .testTarget(name: "AtlasCareLogicTests", dependencies: ["AtlasCareLogic", "AtlasCloudLogic"], path: "Tests/AtlasCareLogicTests"),
        .target(name: "AtlasGassiLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
                path: "AtlasGassi", sources: ["Logic", "Storage", "Sync/GassiServerTypes.swift", "Display"]),
        .testTarget(name: "AtlasGassiLogicTests", dependencies: ["AtlasGassiLogic", "AtlasCloudLogic"],
                    path: "Tests/AtlasGassiLogicTests"),
        // Gemeinsamer Rosie-Kern (AtlasRosie/Logic) plus Mac-Speicher und -Abläufe.
        .target(name: "AtlasLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")], path: ".",
                // Alles außer den drei Quellordnern ausschließen, damit Build-Ausgaben und Daten nicht als Ressourcen gelten.
                exclude: ["Atlas/Assets.xcassets", "AtlasPhone", "Atlas.xcodeproj", "build", "local-data", "docs", "server", "script", "config"],
                sources: ["AtlasRosie/Logic", "AtlasRosie/Storage", "AtlasRosie/Sync/RosieServerTypes.swift", "Atlas/Infrastructure", "Atlas/State"]),
        .testTarget(name: "AtlasLogicTests", dependencies: ["AtlasLogic", "AtlasCloudLogic"], path: "Tests/AtlasLogicTests"),
        // Einmalige Übernahme der Web-App-Historie (docs/FUETTERUNG-ABGLEICH.md, Schritt 4); kein App-Bestandteil.
        .executableTarget(name: "RosieWebImport", dependencies: ["AtlasLogic", .product(name: "GRDB", package: "GRDB.swift")],
                          path: "script/rosie-web-import"),
        // Gemeinsamer Erinnerungskern (Issue #57); die Zustellung (Delivery/) kompiliert nur die iPhone-App.
        .target(name: "AtlasRemindersLogic", path: "AtlasReminders", sources: ["Logic", "Storage"]),
        .testTarget(name: "AtlasRemindersLogicTests", dependencies: ["AtlasRemindersLogic"], path: "Tests/AtlasRemindersLogicTests"),
        // Abgleichsregeln der iPhone-Notizen; dieselben Dateien kompiliert Xcode in beide Apps.
        .target(name: "AtlasNotesLogic", dependencies: [.product(name: "GRDB", package: "GRDB.swift")], path: "AtlasNotes", sources: ["Logic", "Storage"]),
        .testTarget(name: "AtlasNotesLogicTests", dependencies: ["AtlasNotesLogic"], path: "Tests/AtlasNotesLogicTests"),
        // Lokaler, rein lesender MCP-Server für Claude (Issue #88); nutzt die Fachkerne über `@testable import`,
        // deshalb nur als Debug-Build (`swift build --product AtlasMCP`). Kein App-Bestandteil.
        .executableTarget(name: "AtlasMCP", dependencies: ["AtlasLogic", "AtlasGassiLogic", "AtlasCareLogic", "AtlasPrivateLogic",
                                                          "AtlasNotesLogic", "AtlasRhythmLogic"],
                          path: "script/atlas-mcp")
    ]
)
