import Foundation

/// Gegenstelle des Abgleichs: iCloud (`CloudBackend`), das die Schreibfunktionen und Tabellen des früheren Servers
/// nachbildet (Issue #102). Die Bereiche sprechen nur diese Schnittstelle an.
@MainActor protocol SyncBackend: AnyObject {
    func call<R: Decodable>(_ rpc: String, params: some Encodable & Sendable, coding: SyncCoding) async throws -> R
    /// Zeilen einer Tabelle mit `change_seq > after`, aufsteigend.
    func changes<R: Decodable>(_ table: String, after: Int64, limit: Int, coding: SyncCoding) async throws -> [R]
    /// Höchstens eine Zeile mit dieser Kennung.
    func rows<R: Decodable>(_ table: String, id: String, coding: SyncCoding) async throws -> [R]
}

/// JSON-Kodierung einer Bereichsschnittstelle; Gassi verwendet eigene Kodierer, alle anderen die Standardform.
struct SyncCoding: @unchecked Sendable {
    let encoder: JSONEncoder
    let decoder: JSONDecoder
    static let standard = SyncCoding(encoder: standardEncoder, decoder: standardDecoder)

    /// Zeitpunkte wie der frühere Supabase-Client: ISO 8601 in UTC mit Sekundenbruchteilen, ohne Zonenangabe.
    /// Die gespeicherten iCloud-Zeilen sind so geschrieben; die Form darf sich nicht ändern.
    private static let dateStyle = Date.ISO8601FormatStyle().year().month().day().dateTimeSeparator(.standard)
    private static let standardEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(date.formatted(dateStyle.time(includingFractionalSeconds: true)))
        }
        return encoder
    }()
    private static let standardDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let string = try c.decode(String.self)
            if let date = (try? Date(string, strategy: dateStyle.time(includingFractionalSeconds: true)))
                ?? (try? Date(string, strategy: dateStyle.time(includingFractionalSeconds: false))) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Ungültiger Zeitpunkt: \(string)")
        }
        return decoder
    }()
}

extension SyncBackend {
    func call<R: Decodable>(_ rpc: String, params: some Encodable & Sendable) async throws -> R {
        try await call(rpc, params: params, coding: .standard)
    }
    func changes<R: Decodable>(_ table: String, after: Int64, limit: Int) async throws -> [R] {
        try await changes(table, after: after, limit: limit, coding: .standard)
    }
}
