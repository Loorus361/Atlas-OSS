import Foundation

/// Alle nachgebildeten Schreibfunktionen (Issue #102). Jeder Bereich pflegt seine Regeln in einer eigenen Datei.
enum CloudRules {
    static var all: [CloudPush] {
        [NotesCloudRules.push] + PrivateCloudRules.all + RosieCloudRules.all + CareCloudRules.all + GassiCloudRules.all + HealthCloudRules.all
    }
}
