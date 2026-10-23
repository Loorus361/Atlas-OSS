import Foundation
import Testing
@testable import Atlas

/// Der Testlauf startet die App als Wirt; sie darf dabei nur Prüfspeicher öffnen und nicht abgleichen.
struct PhoneTestHostTests {
    @Test func testlaufNutztPruefspeicherUndIstOffline() {
        let env = ProcessInfo.processInfo.environment
        #expect(PhoneTestHost.isRunning)
        #expect(env["ATLAS_NOTES_OFFLINE"] == "1")
        let store = env["ATLAS_TEST_STORE"] ?? ""
        #expect(store.hasPrefix(FileManager.default.temporaryDirectory.path))
        #expect(env["ATLAS_GASSI_STORE"] == store + ".gassi.sqlite")
    }
}
