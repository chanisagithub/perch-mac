import XCTest
@testable import Perch

final class LyricTimingTests: XCTestCase {
    func testLRCParserParsesStandardMultiTimestampAndOffsetTags() {
        let lrc = """
        [ti:Sample Track]
        [ar:Sample Artist]
        [offset:500]
        [00:10.50]First line
        [00:15.250][01:02.00]Repeated chorus
        [00:20]No fractional seconds
        [00:25.00]
        """

        let synced = LRCParser.parse(lrc)
        XCTAssertFalse(synced.isInstrumental)
        // Offset +500 ms shifts timestamps 0.5 s earlier; sorted chronologically.
        XCTAssertEqual(synced.lines.count, 4)
        XCTAssertEqual(synced.lines[0].time, 10.0, accuracy: 0.001)
        XCTAssertEqual(synced.lines[0].text, "First line")
        XCTAssertEqual(synced.lines[1].time, 14.75, accuracy: 0.001)
        XCTAssertEqual(synced.lines[1].text, "Repeated chorus")
        XCTAssertEqual(synced.lines[2].time, 19.5, accuracy: 0.001)
        XCTAssertEqual(synced.lines[2].text, "No fractional seconds")
        XCTAssertEqual(synced.lines[3].time, 61.5, accuracy: 0.001)
        XCTAssertEqual(synced.lines[3].text, "Repeated chorus")
    }

    func testSyncedLyricsBinarySearchLookupAcrossTimeline() {
        let lrc = """
        [00:05.00]Line one
        [00:12.50]Line two
        [00:30.00]Final line
        """
        let synced = LRCParser.parse(lrc)

        // Before first timestamp
        XCTAssertNil(synced.activeLine(at: 0.0))
        XCTAssertNil(synced.activeLine(at: 4.99))

        // Exact hit on first line
        let hit1 = synced.activeLine(at: 5.0)
        XCTAssertEqual(hit1?.index, 0)
        XCTAssertEqual(hit1?.current.text, "Line one")
        XCTAssertEqual(hit1?.next?.text, "Line two")

        // Mid-way through second line
        let hit2 = synced.activeLine(at: 20.0)
        XCTAssertEqual(hit2?.index, 1)
        XCTAssertEqual(hit2?.current.text, "Line two")
        XCTAssertEqual(hit2?.next?.text, "Final line")

        // Past final line
        let hit3 = synced.activeLine(at: 180.0)
        XCTAssertEqual(hit3?.index, 2)
        XCTAssertEqual(hit3?.current.text, "Final line")
        XCTAssertNil(hit3?.next)

        // Instrumental tracks always return nil
        let instrumental = LRCParser.parse(lrc, instrumental: true)
        XCTAssertTrue(instrumental.isInstrumental)
        XCTAssertNil(instrumental.activeLine(at: 15.0))
    }

    func testLRCLIBRequestSendsOnlyTrackMetadata() throws {
        let url = try XCTUnwrap(LRCLIBClient.buildRequestURL(
            title: "Bohemian Rhapsody",
            artist: "Queen",
            album: "A Night at the Opera",
            duration: 354.7
        ))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "lrclib.net")
        XCTAssertEqual(components.path, "/api/get")

        let queryNames = Set((components.queryItems ?? []).map(\.name))
        XCTAssertEqual(queryNames, ["track_name", "artist_name", "album_name", "duration"])
    }

    func testWeatherRefreshPolicyEnforces30MinuteMinimumInterval() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let cached = WeatherSnapshot(
            locationKey: "city:colombo",
            locationName: "Colombo",
            latitude: 6.9271,
            longitude: 79.8612,
            temperatureC: 27.4,
            apparentTemperatureC: 31.0,
            weatherCode: 2,
            isDay: true,
            fetchedAt: t0
        )

        // 29m59s later -> do NOT refresh
        XCTAssertFalse(WeatherRefreshPolicy.shouldRefresh(
            cached: cached,
            expectedLocationKey: "city:colombo",
            now: t0.addingTimeInterval(29 * 60 + 59)
        ))

        // 30m00s later -> allow refresh on next view
        XCTAssertTrue(WeatherRefreshPolicy.shouldRefresh(
            cached: cached,
            expectedLocationKey: "city:colombo",
            now: t0.addingTimeInterval(30 * 60)
        ))

        // Location changed -> allow refresh immediately on next view
        XCTAssertTrue(WeatherRefreshPolicy.shouldRefresh(
            cached: cached,
            expectedLocationKey: "city:london",
            now: t0.addingTimeInterval(60)
        ))

        XCTAssertEqual(TemperatureUnit.celsius.format(24.6), "25°C")
        XCTAssertEqual(TemperatureUnit.fahrenheit.format(0.0), "32°F")
        XCTAssertEqual(WeatherCondition.from(wmoCode: 0, isDay: true).symbolName, "sun.max.fill")
        XCTAssertEqual(WeatherCondition.from(wmoCode: 0, isDay: false).symbolName, "moon.stars.fill")
        XCTAssertEqual(WeatherCondition.from(wmoCode: 95, isDay: true).label, "Thunderstorm")
    }

    @MainActor
    func testAllM5ExtrasDefaultToOff() {
        let suiteName = "com.perch.tests.m5.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        XCTAssertFalse(settings.enableLyrics, "Lyrics extra must default to off")
        XCTAssertFalse(settings.enableWeather, "Weather extra must default to off")
        XCTAssertFalse(settings.enableRoundedBottomCorners, "Rounded bottom corners extra must default to off")
    }
}
