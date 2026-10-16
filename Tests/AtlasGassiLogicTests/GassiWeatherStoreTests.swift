import Foundation
import GRDB
import Testing
@testable import AtlasGassiLogic

struct GassiWeatherStoreTests {
    @Test func startClaimAndSnapshotAreAtomicAndPreserveOtherEdits() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let now = Date()
        let walk = try store.startWalk(at: now)
        #expect(try store.claimWeatherStart(walk.id, now: now))
        #expect(try !store.claimWeatherStart(walk.id, now: now))
        _ = try store.updateWalk(walk.id) { $0.notes = "Zwischenzeitlich ergänzt" }
        let snapshot = WeatherSnapshot(fetchedAt: now, source: "open-meteo", locationSource: .home, location: nil,
                                       temperatureCelsius: 17, weatherCode: 3, precipitationMm: 0, windSpeedKmh: nil)
        try store.attachWeather(walk.id, snapshot: snapshot)
        let saved = try #require(try store.walk(walk.id))
        #expect(saved.notes == "Zwischenzeitlich ergänzt")
        #expect(saved.weather == snapshot)
        #expect(try store.pendingWalks().contains { $0.id == gassiKey(walk.id) })
        _ = try store.finish(walk.id, at: now.addingTimeInterval(60))
        #expect(throws: GassiWalkError.self) { try store.attachWeather(walk.id, snapshot: snapshot) }
    }
}
