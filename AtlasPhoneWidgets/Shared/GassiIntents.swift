import Foundation
import AppIntents

enum GassiIntentRequest: Sendable {
    case start(token: UUID)
    case pause(walkID: UUID, token: UUID)
    case resume(walkID: UUID, token: UUID)
    case finish(walkID: UUID, token: UUID)
}

enum GassiIntentError: LocalizedError {
    case unavailable, invalidParameter, stale, persistence(String)
    var errorDescription: String? {
        switch self {
        case .unavailable: "Gassi ist noch nicht verfügbar. Bitte Atlas öffnen."
        case .invalidParameter: "Ungültiger Gassi-Befehl."
        case .stale: "Die Runde hat sich geändert. Bitte den aktualisierten Stand verwenden."
        case .persistence(let message): message
        }
    }
}

enum GassiWidgetIntentHandler {
    @MainActor static var perform: (@MainActor (GassiIntentRequest) async throws -> Void)?
    static func send(_ request: GassiIntentRequest) async throws {
        guard let handler = await perform else { throw GassiIntentError.unavailable }
        try await handler(request)
    }
}

struct SetGassiPausedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Gassi pausieren oder fortsetzen"
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    static var openAppWhenRun: Bool { false }
    @Parameter(title: "Runde") var walkID: String
    @Parameter(title: "Aktionsmarke") var actionToken: String
    @Parameter(title: "Pausiert") var paused: Bool
    init() {}
    init(walkID: UUID, token: UUID, paused: Bool) {
        self.walkID = walkID.uuidString; self.actionToken = token.uuidString; self.paused = paused
    }
    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: walkID), let token = UUID(uuidString: actionToken) else {
            throw GassiIntentError.invalidParameter
        }
        try await GassiWidgetIntentHandler.send(paused ? .pause(walkID: id, token: token) : .resume(walkID: id, token: token))
        return .result()
    }
}

struct FinishGassiIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Gassi beenden"
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    static var openAppWhenRun: Bool { false }
    @Parameter(title: "Runde") var walkID: String
    @Parameter(title: "Aktionsmarke") var actionToken: String
    init() {}
    init(walkID: UUID, token: UUID) { self.walkID = walkID.uuidString; actionToken = token.uuidString }
    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: walkID), let token = UUID(uuidString: actionToken) else {
            throw GassiIntentError.invalidParameter
        }
        try await GassiWidgetIntentHandler.send(.finish(walkID: id, token: token))
        return .result()
    }
}

struct SetGassiControlIntent: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Gassi"
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    static var openAppWhenRun: Bool { false }
    @Parameter(title: "Runde läuft") var value: Bool
    @Parameter(title: "Runde") var walkID: String
    @Parameter(title: "Aktionsmarke") var actionToken: String
    init() {}
    init(walkID: UUID?, token: UUID) { self.walkID = walkID?.uuidString ?? ""; actionToken = token.uuidString }
    func perform() async throws -> some IntentResult {
        guard let token = UUID(uuidString: actionToken) else { throw GassiIntentError.invalidParameter }
        if value {
            guard walkID.isEmpty else { throw GassiIntentError.stale }
            try await GassiWidgetIntentHandler.send(.start(token: token))
        } else {
            guard let id = UUID(uuidString: walkID) else { throw GassiIntentError.invalidParameter }
            try await GassiWidgetIntentHandler.send(.finish(walkID: id, token: token))
        }
        return .result()
    }
}
