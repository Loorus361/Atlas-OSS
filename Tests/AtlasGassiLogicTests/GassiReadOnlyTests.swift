import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// Issue #88: Der MCP-Server öffnet die echten Datenbanken; `openReadOnly` darf weder schreiben noch migrieren.
/// Dieselbe Öffnung haben Rosie, Pflege, Privat und Notizen.
final class GassiReadOnlyTests: XCTestCase {
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "gassi-readonly-\(UUID().uuidString).sqlite")
    }

    func testReadOnlyStoreReadsButCannotWriteAndLeavesFileUnchanged() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let walk = try GassiStore(GassiDatabase.open(at: url)).startWalk(at: Date(timeIntervalSince1970: 1_790_000_000))
        let before = try Data(contentsOf: url)

        let store = GassiStore(try GassiDatabase.openReadOnly(at: url))
        XCTAssertEqual(try store.walks().map(\.id), [walk.id])
        XCTAssertThrowsError(try store.finish(walk.id, at: Date(timeIntervalSince1970: 1_790_000_600)))
        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testReadOnlyRejectsUnmigratedDatabaseWithoutMigratingIt() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try DatabaseQueue(path: url.path).write { try $0.execute(sql: "CREATE TABLE other (x INTEGER)") }
        let before = try Data(contentsOf: url)

        XCTAssertThrowsError(try GassiDatabase.openReadOnly(at: url))
        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testReadOnlyDoesNotCreateMissingFile() {
        let url = temporaryURL()
        XCTAssertThrowsError(try GassiDatabase.openReadOnly(at: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testOpenConfiguresBusyTimeout() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try GassiDatabase.open(at: url)
        let timeout = try db.writer.read { try Int.fetchOne($0, sql: "PRAGMA busy_timeout") }
        XCTAssertEqual(timeout, 5000)
    }
}
