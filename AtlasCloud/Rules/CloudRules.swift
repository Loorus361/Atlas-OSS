import Foundation

/// Alle nachgebildeten Schreibfunktionen (Issue #102). Jeder Bereich pflegt seine Regeln in einer eigenen Datei.
enum CloudRules {
    static var all: [CloudPush] {
        [NotesRules.push] + PrivateRules.all + RosieRules.all + CareRules.all + GassiRules.all + HealthRules.all
    }
}
