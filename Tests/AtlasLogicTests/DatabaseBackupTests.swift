import Foundation
import GRDB
import XCTest
@testable import AtlasLogic

final class DatabaseBackupTests: XCTestCase {
    func testSnapshotCanBeRestoredAndFailureDoesNotPublishPartialDay() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "atlas-backup-test-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "source.sqlite")
        let queue = try DatabaseQueue(path: source.path)
        try queue.write { db in
            try db.execute(sql: "CREATE TABLE sample (id TEXT PRIMARY KEY, value TEXT)")
            try db.execute(sql: "INSERT INTO sample VALUES ('stable-id', 'before')")
        }
        let binding = root.appending(path: "cloud.sqlite.account")
        try Data("test-account".utf8).write(to: binding)
        let backups = root.appending(path: "backups")
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try DatabaseBackup.run(sources: [source], root: backups, now: date, additionalFiles: [binding])
        try queue.write { try $0.execute(sql: "UPDATE sample SET value = 'after'") }
        let snapshot = backups.appending(path: DatabaseBackup.dateName(date))
            .appending(path: root.lastPathComponent + "-source.sqlite")
        XCTAssertEqual(try Data(contentsOf: snapshot.deletingLastPathComponent()
            .appending(path: root.lastPathComponent + "-cloud.sqlite.account")), Data("test-account".utf8))
        var config = Configuration(); config.readonly = true
        let restored = try DatabaseQueue(path: snapshot.path, configuration: config)
        XCTAssertEqual(try restored.read { try String.fetchOne($0, sql: "SELECT value FROM sample WHERE id = 'stable-id'") }, "before")
        // Same day is immutable, even after changes to the source.
        try DatabaseBackup.run(sources: [source], root: backups, now: date, additionalFiles: [binding])
        XCTAssertEqual(try restored.read { try String.fetchOne($0, sql: "SELECT value FROM sample") }, "before")
        let tomorrow = date.addingTimeInterval(86_400)
        XCTAssertThrowsError(try DatabaseBackup.run(sources: [source, root.appending(path: "missing.sqlite")], root: backups, now: tomorrow))
        XCTAssertFalse(FileManager.default.fileExists(atPath: backups.appending(path: DatabaseBackup.dateName(tomorrow)).path))
        // A retry after repairing the source creates a complete readable snapshot.
        try DatabaseBackup.run(sources: [source], root: backups, now: tomorrow)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: backups.path).count, 2)
    }
}
