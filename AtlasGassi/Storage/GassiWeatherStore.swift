import Foundation
import GRDB

extension GassiStore {
    /// Geräteinterne Einmal-Markierung; ein App-Neustart oder Fortsetzen startet keinen zweiten Abruf.
    func claimWeatherStart(_ id: UUID, now: Date = Date()) throws -> Bool {
        try writer.write { db in
            let walk = try Self.editableWalk(gassiKey(id), in: db).walk()
            guard walk.isRunning, (0...30).contains(now.timeIntervalSince(walk.startedAt)) else { return false }
            let key = "weather-start." + gassiKey(id)
            guard try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [key]) == nil else { return false }
            try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES (?, ?)", arguments: [key, Data([1])])
            return true
        }
    }
    func canCaptureWeather(_ id: UUID, recordRoute: Bool) -> Bool {
        guard let walk = try? walk(id) else { return false }
        return walk.isRunning && (!recordRoute || walk.routeRequested)
    }
    func attachWeather(_ id: UUID, snapshot: WeatherSnapshot) throws {
        _ = try updateWalk(id) { try $0.attachWeather(snapshot) }
    }
}
