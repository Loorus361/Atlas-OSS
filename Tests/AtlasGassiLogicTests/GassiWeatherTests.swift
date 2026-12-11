import Foundation
import Testing
@testable import AtlasGassiLogic

@MainActor
struct GassiWeatherTests {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let home = WeatherCoordinate(latitude: 52, longitude: 13)

    func snapshot() -> WeatherSnapshot {
        .init(fetchedAt: date, source: "open-meteo", locationSource: .home, location: home,
              temperatureCelsius: 18, weatherCode: 3, precipitationMm: 0, windSpeedKmh: 12)
    }

    @Test func historicalSnapshotAndUnknownFieldsSurvive() throws {
        var walk = GassiWalk(startedAt: date)
        walk.extra = #"{"unknown":{"value":17}}"#
        try walk.attachWeather(snapshot())
        let original = walk.extra
        #expect(walk.weather == snapshot())
        var changed = snapshot(); changed.temperatureCelsius = 99
        #expect(throws: WeatherError.self) { try walk.attachWeather(changed) }
        changed.temperatureCelsius = 21
        try walk.attachWeather(changed)
        #expect(walk.extra == original)
        #expect(walk.extra.contains(#""unknown":{"value":17}"#))
        try walk.finish(at: date.addingTimeInterval(60))
        #expect(throws: GassiWalkError.self) { try walk.attachWeather(snapshot()) }
        #expect(walk.weather == snapshot())
    }

    @Test func unknownWeatherIsNeverOverwritten() throws {
        var walk = GassiWalk(startedAt: date)
        walk.extra = #"{"weather":{"future-format":true}}"#
        let original = walk.extra
        try walk.attachWeather(snapshot())
        #expect(walk.extra == original)
        #expect(walk.weather == nil)
    }

    @Test func noConsentNeverFetchesAndStartIsClaimed() async {
        var claims = 0
        var calls = 0
        let engine = WeatherCaptureEngine(claim: { _ in claims += 1; return true },
            active: { _, _ in true }, attach: { _, _ in Issue.record("No attachment expected") },
            fetch: { _, _ in calls += 1; return snapshot() })
        engine.capture(UUID(), recordRoute: false, home: home)
        await engine.wait()
        #expect(claims == 1)
        #expect(calls == 0)
    }

    @Test func withdrawalRejectsLateResponseAndSecondAttempt() async {
        var claimed = false
        var attached = 0
        var calls = 0
        var response: CheckedContinuation<WeatherSnapshot, Never>?
        let engine = WeatherCaptureEngine(claim: { _ in
            guard !claimed else { return false }; claimed = true; return true
        }, active: { _, _ in true }, attach: { _, _ in attached += 1 },
           fetch: { _, _ in calls += 1; return await withCheckedContinuation { response = $0 } })
        engine.consent = true
        let id = UUID()
        engine.capture(id, recordRoute: false, home: home)
        while response == nil { await Task.yield() }
        engine.consent = false
        response?.resume(returning: snapshot())
        await engine.wait()
        engine.consent = true
        engine.capture(id, recordRoute: false, home: home)
        await engine.wait()
        #expect(attached == 0)
        #expect(calls == 1)
    }

    @Test func repeatedStartAndUnclaimedWalkKeepRunningRequest() async {
        let id = UUID()
        var claims = 0
        var calls = 0
        var attached: [UUID] = []
        var commits: [[UUID]] = []
        var response: CheckedContinuation<WeatherSnapshot, Never>?
        let engine = WeatherCaptureEngine(claim: { candidate in
            claims += 1; return candidate == id && claims == 1
        }, active: { _, _ in true }, attach: { id, _ in attached.append(id) },
           fetch: { _, _ in calls += 1; return await withCheckedContinuation { response = $0 } })
        engine.onCommit = { commits.append(attached) }
        engine.consent = true
        engine.capture(id, recordRoute: false, home: home)
        while response == nil { await Task.yield() }
        #expect(commits.isEmpty)
        let message = engine.message
        engine.capture(id, recordRoute: true, home: nil)
        #expect(claims == 1 && engine.message == message)
        engine.capture(UUID(), recordRoute: false, home: home)
        #expect(engine.walkID == id && engine.message == message)
        response?.resume(returning: snapshot())
        await engine.wait()
        #expect(calls == 1 && attached == [id])
        #expect(commits == [[id]])
    }

    @Test func unreliableLocationDoesNotFallBackBlindly() {
        #expect(WeatherLocationResolver.resolve(recordRoute: true, gps: nil, home: home) == nil)
        let samples = (0..<5).map { WeatherLocationSample(coordinate: home, accuracy: 200,
                                                         timestamp: date.addingTimeInterval(Double($0))) }
        #expect(WeatherLocationResolver.resolve(recordRoute: true, gps: nil, home: home,
                                                localitySamples: samples)?.source == .home)
        #expect(!WeatherLocalityPolicy.accepts(samples[0], capturedFrom: date.addingTimeInterval(1), receivedAt: date))
    }

    @Test func finishedWalkRejectsLateResponse() async {
        var active = true
        var attached = false
        var response: CheckedContinuation<WeatherSnapshot, Never>?
        let engine = WeatherCaptureEngine(claim: { _ in true }, active: { _, _ in active },
            attach: { _, _ in attached = true },
            fetch: { _, _ in await withCheckedContinuation { response = $0 } })
        engine.consent = true
        engine.capture(UUID(), recordRoute: false, home: home)
        while response == nil { await Task.yield() }
        active = false
        engine.invalidateUnlessActive(nil)
        response?.resume(returning: snapshot())
        await engine.wait()
        #expect(!attached)
    }

    @Test func hiddenHomePageRejectsLateResponse() async {
        var response: CheckedContinuation<WeatherSnapshot, Never>?
        let preview = WeatherHomePreview(fetch: { _, _ in
            await withCheckedContinuation { response = $0 }
        })
        preview.consent = true; preview.coversHomePreview = true
        preview.refresh(home: home); preview.setCardVisible(true)
        while response == nil { await Task.yield() }
        preview.setCardVisible(false)
        response?.resume(returning: snapshot())
        await preview.wait()
        #expect(preview.snapshot == nil)
    }

    @Test func homePreviewNeedsVisiblePageAndCaches() async {
        var calls = 0
        let preview = WeatherHomePreview(now: { date }, fetch: { _, _ in calls += 1; return snapshot() })
        preview.consent = true; preview.coversHomePreview = true
        preview.refresh(home: home)
        await preview.wait()
        #expect(calls == 0)
        preview.setCardVisible(true)
        await preview.wait()
        #expect(calls == 1)
        preview.setCardVisible(false)
        preview.setCardVisible(true)
        await preview.wait()
        #expect(calls == 1)
        preview.refresh(home: home, force: true)
        await preview.wait()
        #expect(calls == 2)
        preview.consent = false
        #expect(preview.snapshot == nil)
    }

    @Test func providerUnitsAndValidityAreChecked() throws {
        let valid = Data(#"{"current":{"temperature_2m":18,"weather_code":3,"precipitation":0,"time":1800000000,"interval":900}}"#.utf8)
        let result = try OpenMeteoWeatherParser.parse(valid, coordinate: home, locationSource: .gps, fetchedAt: date)
        #expect(result.observedAt == date)
        #expect(result.precipitationMm == 0)
        #expect(result.windSpeedKmh == nil)
        let wrongUnits = Data(#"{"current":{"temperature_2m":70},"current_units":{"temperature_2m":"°F"}}"#.utf8)
        #expect(throws: WeatherError.self) {
            try OpenMeteoWeatherParser.parse(wrongUnits, coordinate: home, locationSource: .gps, fetchedAt: date)
        }
    }
}
