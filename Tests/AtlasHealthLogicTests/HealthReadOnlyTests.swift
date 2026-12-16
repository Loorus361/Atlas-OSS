import Foundation
import GRDB
import XCTest
@testable import AtlasHealthLogic

/// Der MCP-Server öffnet die echte Gesundheits-Datenbank nur lesend; `openReadOnly` darf weder schreiben noch migrieren.
final class HealthReadOnlyTests: XCTestCase {
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "health-readonly-\(UUID().uuidString).sqlite")
    }

    func testReadOnlyStoreReadsButCannotWriteAndLeavesFileUnchanged() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let invoice = HealthInvoice(
            practice: "Praxis Test",
            invoiceDay: "2026-10-01",
            positions: [HealthPosition(code: "1", text: "Beratung", factor: Decimal(string: "2.3"), amount: Decimal(string: "10.72")!)]
        )
        try HealthStore(HealthDatabase.open(at: url)).saveInvoice(invoice)
        let before = try Data(contentsOf: url)

        let store = HealthStore(try HealthDatabase.openReadOnly(at: url))
        XCTAssertEqual(try store.snapshot().invoices.map(\.id), [invoice.id])
        XCTAssertThrowsError(try store.setPaid(invoice.id, day: "2026-10-05"))
        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testReadOnlyRejectsUnmigratedDatabaseWithoutMigratingIt() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try DatabaseQueue(path: url.path).write { try $0.execute(sql: "CREATE TABLE other (x INTEGER)") }
        let before = try Data(contentsOf: url)

        XCTAssertThrowsError(try HealthDatabase.openReadOnly(at: url))
        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testReadOnlyDoesNotCreateMissingFile() {
        let url = temporaryURL()
        XCTAssertThrowsError(try HealthDatabase.openReadOnly(at: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
