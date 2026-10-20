import Foundation
import GRDB
import Testing
@testable import AtlasCloudLogic
@testable import AtlasHealthLogic

/// iCloud-Abgleich (Issue #102): Eine Zeile übersteht den Weg Gerät → nachgebildete Serverfunktion → Gerät unverändert.
struct HealthCloudTests {
    /// Wie der Decoder des früheren Serverzugangs: Zeitpunkte als ISO-8601-Text, mikrosekundengenau.
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let text = try d.singleValueContainer().decode(String.self)
            guard let instant = CloudCoding.instant(.string(text)) else {
                throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: text))
            }
            return Date(timeIntervalSince1970: NSDecimalNumber(decimal: instant).doubleValue)
        }
        return decoder
    }()

    struct Response<S: Decodable>: Decodable { let status: String; let record: S? }

    func roundtrip<S: HealthServerRecord, P: Encodable>(_ rpc: String, _ params: P, as: S.Type, replica: CloudReplica) async throws -> S.Row {
        let data = try await replica.call(rpc, params: try JSONEncoder().encode(params))
        let response = try Self.decoder.decode(Response<S>.self, from: data)
        #expect(response.status == "ok")
        return try #require(response.record).row()
    }

    func invoice() -> HealthInvoice {
        HealthInvoice(practice: "Prüfpraxis", invoiceDay: "2026-10-13", positions: [
            HealthPosition(code: "1", text: "Beratung", factor: Decimal(string: "2.3"), amount: Decimal(string: "81.01")!),
            HealthPosition(text: "Minderung", amount: Decimal(string: "-1.01")!),
        ])
    }

    @Test func rowsSurviveTheCloudRoundtrip() async throws {
        let replica = CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: HealthMemoryCloud(), pushes: CloudRules.all)
        let edited = 1_790_000_000.123456
        func expect<R: HealthRow>(_ back: R, _ sent: R) {
            var expected = sent; expected.server_version = 1; expected.pending = false
            #expect(abs(back.edited_at - sent.edited_at) < 0.000_001)
            expected.edited_at = back.edited_at
            #expect(back == expected)
        }
        let model = invoice()
        var invoice = try HealthInvoiceRow(model); invoice.edited_at = edited
        expect(try await roundtrip("push_health_invoice", HealthInvoiceParams(row: invoice), as: HealthServerInvoice.self, replica: replica), invoice)

        var submission = try HealthSubmissionRow(HealthSubmission(payer: .beihilfe, day: "2026-10-13", invoiceIDs: [model.id]))
        submission.edited_at = edited
        expect(try await roundtrip("push_health_submission", HealthSubmissionParams(row: submission), as: HealthServerSubmission.self, replica: replica), submission)

        var decision = try HealthDecisionRow(HealthDecision(payer: .beihilfe, day: "2026-10-13", results: [
            HealthResult(invoiceID: model.id, positionID: model.positions[0].id, reimbursed: Decimal(string: "40.51")!, reason: "Prüfung"),
            HealthResult(invoiceID: model.id, positionID: model.positions[1].id, reimbursed: Decimal(string: "-0.51")!),
        ])); decision.edited_at = edited
        expect(try await roundtrip("push_health_decision", HealthDecisionParams(row: decision), as: HealthServerDecision.self, replica: replica), decision)

        var bonus = HealthBonusYearRow(HealthBonusYear(year: 2026, amount: Decimal(string: "999999.99")!))
        bonus.edited_at = edited
        expect(try await roundtrip("push_health_bonus_year", HealthBonusYearParams(row: bonus), as: HealthServerBonusYear.self, replica: replica), bonus)

        // „Seit Cursor“ liefert dieselbe Zeile.
        let page = try Self.decoder.decode([HealthServerInvoice].self, from: try replica.changes("health_invoices", after: 0, limit: 500))
        var expected = invoice; expected.server_version = 1; expected.pending = false
        let read = try #require(page.first).row()
        expected.edited_at = read.edited_at
        #expect(page.count == 1 && read == expected)
    }

    @Test func prepareForCloudKeepsConfirmedRowsAndResetsCursors() async throws {
        let store = try HealthStore(HealthDatabase(writer: DatabaseQueue()))
        var active = try HealthInvoiceRow(invoice()); active.pending = false; active.server_version = 3
        var deleted = try HealthInvoiceRow(invoice()); deleted.pending = false; deleted.server_version = 5; deleted.deleted_at = 1_790_000_100
        let rows = (active, deleted)
        try await store.writer.write { db in
            try rows.0.insert(db); try rows.1.insert(db)
            for key in ["cursor.health_invoices", "server-ready", "rejected.health_invoices.x"] {
                try HealthStore.setMeta(key, Data("7".utf8), in: db)
            }
        }
        try await store.writer.write { try HealthStore.prepareForCloud(in: $0) }
        try await store.writer.read { db in
            let a = try HealthInvoiceRow.fetchOne(db, key: rows.0.id), d = try HealthInvoiceRow.fetchOne(db, key: rows.1.id)
            #expect(a?.pending == false && a?.server_version == 3)
            #expect(d?.pending == false && d?.server_version == 5)
            #expect(try HealthStore.meta("cursor.health_invoices", in: db) == nil && HealthStore.meta("server-ready", in: db) == nil)
            #expect(try HealthStore.meta("rejected.health_invoices.x", in: db) != nil)
        }
    }
}

/// Minimaler iCloud-Ersatz (ohne Konflikte) für den Formattest.
final class HealthMemoryCloud: CloudTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [String: CloudItem] = [:]
    private var tag = 0
    func prepare() async throws {}
    func createZone() async throws {}
    func revision() async throws -> CloudItem? {
        lock.withLock { records[CloudRevision.table + "|" + CloudRevision.id] }
    }
    func save(_ items: [CloudItem]) async throws -> CloudSaveResult {
        for item in items { _ = try CloudItem.recordName(table: item.table, id: item.id) }
        return lock.withLock {
            guard items.allSatisfy({ records[$0.table + "|" + $0.id]?.systemFields == $0.systemFields }) else { return .conflict }
            let saved = items.map { item in
                tag += 1
                let saved = CloudItem(table: item.table, id: item.id, payload: item.payload, systemFields: Data(String(tag).utf8))
                records[item.table + "|" + item.id] = saved
                return saved
            }
            return .saved(saved)
        }
    }
    func changes(since token: Data?) async throws -> CloudChangePage {
        lock.withLock {
            let after = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
            let changed = records.values.filter { Int(String(decoding: $0.systemFields!, as: UTF8.self))! > after }
            return CloudChangePage(items: Array(changed), token: Data(String(tag).utf8), moreComing: false)
        }
    }
}

