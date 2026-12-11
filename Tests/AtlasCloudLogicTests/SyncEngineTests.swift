import Foundation
import Testing
@testable import AtlasCloudLogic

@MainActor
struct SyncEngineTests {
    private final class Area: SyncParticipant {
        let name: String
        var uploadError: Error?
        var importError: Error?
        var readFails = false
        var pending = 0
        var runs = 0

        init(_ name: String) { self.name = name }
        func sync(using backend: any SyncBackend) async throws {
            runs += 1
            if let uploadError { throw uploadError }
        }
        func pendingCount() throws -> Int {
            if readFails { throw CocoaError(.fileReadUnknown) }
            return pending
        }
        func legacyCloudRows() throws -> [CloudLegacyRecord] {
            if let importError { throw importError }
            return []
        }
        func prepareForCloud(versions: [String: [String: Int]]) throws {}
    }

    private func engine(_ areas: Area...) throws -> SyncEngine {
        let backend = CloudBackend(replica: try makeReplica(), container: nil)
        let engine = SyncEngine(cloud: backend, expected: Set(areas.map(\.name)))
        for area in areas { engine.add(area) }
        return engine
    }

    @Test func invalidRowsDoNotBlockLaterAreasDuringImportOrSync() async throws {
        let first = Area("rosie"), second = Area("gassi")
        let engine = try engine(first, second)
        first.importError = CloudPushError.invalid("Test")
        await engine.syncNow()
        #expect(first.runs == 0 && second.runs == 1)
        #expect(engine.snapshot.lastSuccess == nil)
        first.importError = nil
        first.uploadError = CloudPushError.invalid("Test")
        await engine.syncNow()
        #expect(first.runs == 1 && second.runs == 2)
        #expect(engine.lastError?.contains("Rosie") == true)
        #expect(SyncHealth.evaluate(engine.snapshot, now: .now) != .good)
    }

    @Test func accountErrorsStopAllAreasAndShowTheReasonImmediately() async throws {
        let first = Area("rosie"), second = Area("gassi")
        let engine = try engine(first, second)
        for (error, label) in [(CloudAccountError.otherAccount, "Anderes iCloud-Konto"),
                               (.quotaExceeded, "iCloud-Speicher voll"), (.signedOut, "Nicht bei iCloud angemeldet")] {
            first.uploadError = error
            await engine.syncNow()
            #expect(SyncHealth.evaluate(engine.snapshot, now: .now) == .problem)
            #expect(SyncHealth.label(engine.snapshot, now: .now) == label)
            #expect(second.runs == 0)
        }
    }

    @Test func unreadableCountsInvalidateConfirmationUntilSuccessfulSync() async throws {
        let area = Area("pflege")
        let engine = try engine(area)
        await engine.syncNow()
        let confirmed = engine.snapshot.lastSuccess
        #expect(SyncHealth.evaluate(engine.snapshot, now: .now) == .good)
        area.readFails = true
        engine.refreshCounts()
        #expect(engine.snapshot.pending == nil)
        #expect(engine.lastError?.contains("Pflege") == true)
        await engine.syncNow()
        #expect(engine.snapshot.lastSuccess == confirmed)
        area.readFails = false
        engine.refreshCounts()
        #expect(SyncHealth.evaluate(engine.snapshot, now: .now) != .good)
        await engine.syncNow()
        #expect(SyncHealth.evaluate(engine.snapshot, now: .now) == .good)
        #expect(SyncHealth.evaluate(engine.snapshot, now: Date().addingTimeInterval(181)) == .attention)
        area.pending = 1
        engine.refreshCounts()
        #expect(SyncHealth.evaluate(engine.snapshot, now: .now) == .attention)
    }

    @Test func missingStoreKeepsStatusUnknownWhileAvailableAreaSyncs() async throws {
        let area = Area("rosie")
        let engine = SyncEngine(cloud: CloudBackend(replica: try makeReplica(), container: nil))
        engine.add(area)
        await engine.syncNow()
        #expect(area.runs == 1)
        #expect(engine.lastError?.contains("gassi") == true)
        #expect(engine.snapshot.pending == nil && engine.snapshot.lastSuccess == nil)
    }

    @Test func cloudSetupAndLocalReadFailuresRemainVisibleTogether() async {
        let engine = SyncEngine(cloud: nil, expected: ["pflege"], setupError: "Cloud-Startfehler")
        engine.refreshCounts()
        #expect(engine.lastError?.contains("Cloud-Startfehler") == true)
        #expect(engine.lastError?.contains("pflege") == true)
        let area = Area("pflege")
        area.readFails = true
        engine.add(area)
        await engine.syncNow()
        #expect(engine.lastError?.contains("Cloud-Startfehler") == true)
        #expect(engine.lastError?.contains("Pflege") == true)
        #expect(engine.snapshot.pending == nil)
    }

    @Test func activationDiscardsEvenFreshBackgroundConfirmation() async throws {
        let engine = try engine(Area("privat"))
        engine.becameInactive()
        await engine.syncNow()
        #expect(SyncHealth.evaluate(engine.snapshot, now: .now) == .good)
        engine.becameActive()
        #expect(engine.snapshot.connection == .starting)
        #expect(SyncHealth.evaluate(engine.snapshot, now: .now) == .attention)
        engine.becameInactive()
    }

    @Test func testStoresStayOfflineExceptForTheMacBetaDirectoryOrIsolatedBetaProbe() {
        let store = ["ATLAS_TEST_STORE": "/test"]
        #expect(SyncEngine.staysOffline(store, isBeta: true))
        #expect(!SyncEngine.staysOffline(store, betaStore: "/test", isBeta: true))
        for key in ["ATLAS_ROSIE_STORE", "ATLAS_CLOUD_STORE", "ATLAS_FUTURE_STORE", "ATLAS_NOTES_OFFLINE"] {
            var env = store
            env[key] = "1"
            #expect(SyncEngine.staysOffline(env, betaStore: "/test", isBeta: true))
        }
        let named = ["ATLAS_TEST_STORE": "/copy", "ATLAS_BETA_CLOUD_TEST": "1", "ATLAS_BETA_CLOUD_ZONE": "probe"]
        #expect(SyncEngine.staysOffline(named))
        #expect(!SyncEngine.staysOffline(named, isBeta: true))
    }
}
