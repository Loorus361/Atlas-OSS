import Foundation

// Servertypen für den Abgleich (server/notes-pilot/GESUNDHEIT-CONTRACT.md). Wird von Codex nach dem Muster von
// AtlasPrivate/Sync/PrivateServerTypes.swift vervollständigt.

enum HealthTable: String, CaseIterable, Sendable {
    case invoices = "health_invoices", submissions = "health_submissions", decisions = "health_decisions",
         bonusYears = "health_bonus_years"
    static let pageSize = 500
    var local: String {
        switch self {
        case .invoices: "health_invoice"
        case .submissions: "health_submission"
        case .decisions: "health_decision"
        case .bonusYears: "health_bonus_year"
        }
    }
    var rpc: String { "push_" + local }
}

/// Auch im Logikpaket prüfbar; HealthSync selbst benötigt das Supabase-App-Modul.
enum HealthServerSchema {
    static func isMissingServerSchema(code: String?) -> Bool {
        guard let code else { return false }
        return ["PGRST205", "PGRST202", "42P01", "42883"].contains(code)
    }
}
