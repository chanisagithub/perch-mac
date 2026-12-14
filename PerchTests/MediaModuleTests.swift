import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Perch

final class MediaModuleTests: XCTestCase {
    func testStreamParserHandlesFullSnapshotDiffAndPlayerQuitMidSong() {
        var parser = MediaStreamParser()

        let fullJSON = """
        {
          "type": "data",
          "diff": false,
          "payload": {
            "title": "Life of the Bird",
            "artist": "The Cinematic Orchestra",
            "album": "The Crimson Wing",
            "bundleIdentifier": "com.spotify.client",
            "contentItemIdentifier": "track-1",
            "playing": true,
            "playbackRate": 1,
            "durationMicros": 212307000,
            "elapsedTimeMicros": 15000000,
            "timestampEpochMicros": 1700000000000000,
            "artworkData": "QUJDRA==",
            "supportedCommands": [
              {"id": 2, "name": "TogglePlayPause", "enabled": true},
              {"id": 4, "name": "NextTrack", "enabled": true},
              {"id": 5, "name": "PreviousTrack", "enabled": false},
              {"id": 24, "name": "SeekToPlaybackPosition", "enabled": true}
            ]
          }
        }
        """

        guard case let .updated(track1, art1) = parser.parseLine(Data(fullJSON.utf8)) else {
            return XCTFail("Expected updated track for full snapshot")
        }
        XCTAssertEqual(track1.title, "Life of the Bird")
        XCTAssertEqual(track1.artist, "The Cinematic Orchestra")
        XCTAssertEqual(track1.duration, 212.307, accuracy: 0.001)
        XCTAssertEqual(track1.elapsedTime, 15.0, accuracy: 0.001)
        XCTAssertTrue(track1.isPlaying)
        XCTAssertTrue(track1.canPlayPause)
        XCTAssertTrue(track1.canNext)
        XCTAssertFalse(track1.canPrevious)
        XCTAssertTrue(track1.canSeek)
        XCTAssertEqual(art1, "QUJDRA==")

        // Incremental diff pauses playback without re-emitting artwork bytes.
        let pauseDiffJSON = """
        {
          "type": "data",
          "diff": true,
          "payload": {
            "playing": false,
            "elapsedTimeMicros": 42000000
          }
        }
        """
        guard case let .updated(track2, art2) = parser.parseLine(Data(pauseDiffJSON.utf8)) else {
            return XCTFail("Expected updated track for diff")
        }
        XCTAssertEqual(track2.title, "Life of the Bird")
        XCTAssertFalse(track2.isPlaying)
        XCTAssertEqual(track2.elapsedTime, 42.0, accuracy: 0.001)
        XCTAssertNil(art2, "Diff without artworkData should not re-emit raw base64")
        XCTAssertEqual(track2.artworkKey, track1.artworkKey)

        // Player quits mid-song -> empty payload clears playback state cleanly.
        let quitJSON = """
        {"type":"data","diff":false,"payload":{}}
        """
        if case .cleared = parser.parseLine(Data(quitJSON.utf8)) {
            // Expected
        } else {
            XCTFail("Expected .cleared when music app quits mid-song")
        }
    }

    func testStreamParserHandlesVeryLongTitlesAndMalformedInput() {
        var parser = MediaStreamParser()

        if case .ignored = parser.parseLine(Data("{not valid json".utf8)) {
            // Expected
        } else {
            XCTFail("Malformed JSON should be ignored safely")
        }

        let longTitle = String(repeating: "Symphony No. 9 in D Minor Op. 125 — ", count: 10)
        let payload = """
        {
          "type": "data",
          "diff": false,
          "payload": {
            "title": "\(longTitle)",
            "artist": "Very Long Orchestra Ensemble Name Featuring Soloists",
            "bundleIdentifier": "com.apple.Music",
            "playing": true
          }
        }
        """
        guard case let .updated(track, _) = parser.parseLine(Data(payload.utf8)) else {
            return XCTFail("Expected valid track for long title")
        }
        XCTAssertEqual(track.title, longTitle.trimmingCharacters(in: .whitespaces))
    }

    func testStreamLineBufferReassemblesSplitChunks() {
        var buffer = StreamLineBuffer()
        let lines1 = buffer.append(Data("{\"a\":1}".utf8))
        XCTAssertTrue(lines1.isEmpty)

        let lines2 = buffer.append(Data("\n{\"b\":2}\n{\"c\":".utf8))
        XCTAssertEqual(lines2.count, 2)
        XCTAssertEqual(String(data: lines2[0], encoding: .utf8), "{\"a\":1}")
        XCTAssertEqual(String(data: lines2[1], encoding: .utf8), "{\"b\":2}")

        let lines3 = buffer.append(Data("3}\n".utf8))
        XCTAssertEqual(lines3.count, 1)
        XCTAssertEqual(String(data: lines3[0], encoding: .utf8), "{\"c\":3}")
    }

    func testArtworkCacheDownscalesAndRetainsOnlyCurrentAndPrevious() throws {
        let cache = ArtworkCache(maxPixelSize: 128)
        let png400 = try makeSolidPNGData(size: 400).base64EncodedString()

        let img1 = try XCTUnwrap(cache.decodeAndCache(base64: png400, forKey: "track-1"))
        XCTAssertLessThanOrEqual(img1.width, 128)
        XCTAssertLessThanOrEqual(img1.height, 128)
        XCTAssertEqual(cache.cachedKeys, ["track-1"])

        _ = try XCTUnwrap(cache.decodeAndCache(base64: png400, forKey: "track-2"))
        XCTAssertEqual(cache.cachedKeys, ["track-2", "track-1"])

        _ = try XCTUnwrap(cache.decodeAndCache(base64: png400, forKey: "track-3"))
        XCTAssertEqual(cache.cachedKeys, ["track-3", "track-2"], "Must cache strictly current and previous images only")
        XCTAssertNil(cache.image(forKey: "track-1"))

        // Re-requesting track-2 promotes it back to current without evicting track-3.
        XCTAssertNotNil(cache.image(forKey: "track-2"))
        XCTAssertEqual(cache.cachedKeys, ["track-2", "track-3"])
    }

    func testTrackElapsedTimeEstimationAndBackoffSchedule() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let playingTrack = NowPlayingTrack(
            trackID: "t1",
            title: "Song",
            artist: "Artist",
            album: "",
            bundleIdentifier: "com.spotify.client",
            isPlaying: true,
            playbackRate: 1.0,
            duration: 100,
            elapsedTime: 20,
            timestamp: t0,
            canPlayPause: true,
            canNext: true,
            canPrevious: true,
            canSeek: true,
            artworkKey: nil
        )
        XCTAssertEqual(playingTrack.estimatedElapsed(at: t0.addingTimeInterval(15)), 35, accuracy: 0.01)
        XCTAssertEqual(playingTrack.estimatedElapsed(at: t0.addingTimeInterval(200)), 100, accuracy: 0.01)
        XCTAssertEqual(playingTrack.progress(at: t0.addingTimeInterval(30)), 0.5, accuracy: 0.001)

        let pausedTrack = NowPlayingTrack(
            trackID: "t1",
            title: "Song",
            artist: "Artist",
            album: "",
            bundleIdentifier: "com.spotify.client",
            isPlaying: false,
            playbackRate: 0,
            duration: 100,
            elapsedTime: 20,
            timestamp: t0,
            canPlayPause: true,
            canNext: true,
            canPrevious: true,
            canSeek: true,
            artworkKey: nil
        )
        XCTAssertEqual(pausedTrack.estimatedElapsed(at: t0.addingTimeInterval(50)), 20, accuracy: 0.01)

        XCTAssertEqual(MediaRemoteAdapterProvider.backoffDelay(forAttempt: 1), 1.0)
        XCTAssertEqual(MediaRemoteAdapterProvider.backoffDelay(forAttempt: 2), 2.0)
        XCTAssertEqual(MediaRemoteAdapterProvider.backoffDelay(forAttempt: 3), 4.0)
        XCTAssertEqual(MediaRemoteAdapterProvider.backoffDelay(forAttempt: 4), 8.0)
        XCTAssertEqual(MediaRemoteAdapterProvider.backoffDelay(forAttempt: 5), 16.0)
        XCTAssertEqual(MediaRemoteAdapterProvider.backoffDelay(forAttempt: 6), 30.0)
        XCTAssertEqual(MediaRemoteAdapterProvider.backoffDelay(forAttempt: 9), 30.0)
    }

    @MainActor
    func testNowPlayingModuleRunsProgressTimerOnlyWhenExpandedAndPlaying() async throws {
        final class FakeMediaProvider: MediaProvider, @unchecked Sendable {
            var onUpdate: (@Sendable (MediaUpdate) -> Void)?
            var onHealth: (@Sendable (MediaProviderHealth) -> Void)?
            var stopCount = 0
            var sentCommands: [MediaCommand] = []

            func start(
                onUpdate: @escaping @Sendable (MediaUpdate) -> Void,
                onHealthChanged: @escaping @Sendable (MediaProviderHealth) -> Void
            ) {
                self.onUpdate = onUpdate
                self.onHealth = onHealthChanged
                onHealthChanged(.streaming)
            }

            func stop() {
                stopCount += 1
                onUpdate = nil
                onHealth = nil
            }

            func send(_ command: MediaCommand) {
                sentCommands.append(command)
            }

            func runSelfTest() async -> Bool { true }
        }

        let fake = FakeMediaProvider()
        var publishedActions: [ModuleAction] = []
        var latestViewState: NowPlayingViewState?

        let module = NowPlayingModule(
            provider: fake,
            peekOnTrackChange: { true },
            onViewStateChanged: { latestViewState = $0 },
            onHealthChanged: { _ in }
        )

        try module.start { action in
            publishedActions.append(action)
        }

        let sampleTrack = NowPlayingTrack(
            trackID: "track-a",
            title: "Track A",
            artist: "Artist A",
            album: "Album A",
            bundleIdentifier: "com.spotify.client",
            isPlaying: true,
            playbackRate: 1.0,
            duration: 180,
            elapsedTime: 10,
            timestamp: Date(),
            canPlayPause: true,
            canNext: true,
            canPrevious: true,
            canSeek: true,
            artworkKey: nil
        )

        // Emit playing track while collapsed -> zero progress timer allowed!
        fake.onUpdate?(MediaUpdate(track: sampleTrack, artwork: nil, artworkChanged: false))
        await Task.yield()

        XCTAssertNotNil(latestViewState)
        XCTAssertFalse(module.hasActiveProgressTimer, "Progress timer must stay off while collapsed")
        if case let .publish(event) = publishedActions.last {
            XCTAssertTrue(event.prefersPeek, "New playing track should request peek")
        } else {
            XCTFail("Expected publish action")
        }

        // Expanding while playing starts the progress timer.
        module.setProgressVisible(true)
        XCTAssertTrue(module.hasActiveProgressTimer)

        // Collapsing stops the progress timer immediately.
        module.setProgressVisible(false)
        XCTAssertFalse(module.hasActiveProgressTimer)

        // Re-expand, then simulate player quitting mid-song -> stops timer & revokes event.
        module.setProgressVisible(true)
        XCTAssertTrue(module.hasActiveProgressTimer)
        fake.onUpdate?(MediaUpdate(track: nil, artwork: nil, artworkChanged: true))
        await Task.yield()

        XCTAssertFalse(module.hasActiveProgressTimer)
        XCTAssertNil(latestViewState)
        if case let .revoke(eventID) = publishedActions.last {
            XCTAssertEqual(eventID, NowPlayingModule.eventID)
        } else {
            XCTFail("Expected revoke action when player quits mid-song")
        }

        module.send(.togglePlayPause)
        XCTAssertEqual(fake.sentCommands, [.togglePlayPause])

        module.stop()
        XCTAssertEqual(fake.stopCount, 1)
    }

    // MARK: - Helpers

    private func makeSolidPNGData(size: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "MediaModuleTests", code: 1)
        }
        ctx.setFillColor(red: 1.0, green: 0.48, blue: 0.27, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        guard let cgImage = ctx.makeImage() else {
            throw NSError(domain: "MediaModuleTests", code: 2)
        }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "MediaModuleTests", code: 3)
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "MediaModuleTests", code: 4)
        }
        return mutableData as Data
    }
}
