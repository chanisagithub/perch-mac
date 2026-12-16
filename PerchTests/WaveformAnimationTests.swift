import CoreGraphics
import XCTest
@testable import Perch

final class WaveformAnimationTests: XCTestCase {
    func testWaveformPresetsFitTargetGeometry() {
        let notch = WaveformPreset.compactNotch
        XCTAssertEqual(notch.barCount, 6)
        XCTAssertLessThanOrEqual(notch.containerSize.width, 24.0, "Notched waveform must fit cleanly inside 24 pt right wing")
        XCTAssertLessThanOrEqual(notch.containerSize.height, 20.0)

        let pill = WaveformPreset.compactPill
        XCTAssertEqual(pill.barCount, 4)
        XCTAssertLessThanOrEqual(pill.containerSize.height, 14.0, "Pill waveform must fit inside 22 pt compact pill with breathing room")

        let allPresets: [WaveformPreset] = [.compactNotch, .compactPill, .peek, .expandedHeader]
        for preset in allPresets {
            XCTAssertGreaterThan(preset.barWidth, 0)
            XCTAssertGreaterThan(preset.pausedHeight, 0)
            XCTAssertLessThanOrEqual(preset.pausedHeight, preset.minPlayingHeight)
            XCTAssertLessThan(preset.minPlayingHeight, preset.maxHeight)
        }
    }

    func testBarSpecsLoopSeamlesslyWithDistinctOrganicDurations() {
        for barCount in [4, 5, 6] {
            let specs = WaveformBarProfile.specs(for: barCount)
            XCTAssertEqual(specs.count, barCount)

            let uniqueDurations = Set(specs.map(\.cycleDuration))
            XCTAssertEqual(uniqueDurations.count, barCount, "Each bar should have a distinct cycle duration to avoid robotic repetition")

            for spec in specs {
                XCTAssertEqual(spec.normalizedHeights.count, spec.keyTimes.count)
                XCTAssertGreaterThanOrEqual(spec.normalizedHeights.count, 5)
                XCTAssertEqual(spec.normalizedHeights.first, spec.normalizedHeights.last, "Looping keyframes must start and end identically")
                XCTAssertEqual(spec.keyTimes.first ?? -1, 0.0, accuracy: 0.0001)
                XCTAssertEqual(spec.keyTimes.last ?? -1, 1.0, accuracy: 0.0001)

                for ratio in spec.normalizedHeights {
                    XCTAssertGreaterThan(ratio, 0.0)
                    XCTAssertLessThanOrEqual(ratio, 1.0)
                }
                XCTAssertGreaterThan(spec.staticHeightRatio, 0.0)
                XCTAssertLessThanOrEqual(spec.staticHeightRatio, 1.0)
            }
        }
    }

    func testSpatialEnvelopeShapesCenterTallerThanEdges() {
        let edgeLeft = WaveformBarProfile.spatialEnvelope(barIndex: 0, barCount: 6)
        let innerLeft = WaveformBarProfile.spatialEnvelope(barIndex: 2, barCount: 6)
        let innerRight = WaveformBarProfile.spatialEnvelope(barIndex: 3, barCount: 6)
        let edgeRight = WaveformBarProfile.spatialEnvelope(barIndex: 5, barCount: 6)

        XCTAssertEqual(edgeLeft, edgeRight, accuracy: 0.0001)
        XCTAssertEqual(innerLeft, innerRight, accuracy: 0.0001)
        XCTAssertGreaterThan(innerLeft, edgeLeft)
    }

    func testHarmonicBarColorGradientStaysBoundedAndDistinct() {
        let base = AppColorPalette.spotify.rgbTriple
        let colors = (0..<6).map { index in
            WaveformBarProfile.barColor(baseRGB: base, barIndex: index, barCount: 6)
        }

        for rgb in colors {
            XCTAssertGreaterThanOrEqual(rgb.red, 0.0)
            XCTAssertLessThanOrEqual(rgb.red, 1.0)
            XCTAssertGreaterThanOrEqual(rgb.green, 0.0)
            XCTAssertLessThanOrEqual(rgb.green, 1.0)
            XCTAssertGreaterThanOrEqual(rgb.blue, 0.0)
            XCTAssertLessThanOrEqual(rgb.blue, 1.0)
        }

        XCTAssertNotEqual(colors.first, colors.last, "Leading and trailing bars should form a subtle iOS-style two-tone gradient")
    }

    @MainActor
    func testNowPlayingModuleExtractsVibrantArtworkAccentColor() throws {
        final class StubProvider: MediaProvider, @unchecked Sendable {
            private var onUpdate: ((MediaUpdate) -> Void)?
            func start(
                onUpdate: @escaping @Sendable (MediaUpdate) -> Void,
                onHealthChanged: @escaping @Sendable (MediaProviderHealth) -> Void
            ) {
                self.onUpdate = onUpdate
                onHealthChanged(.streaming)
            }
            func stop() { onUpdate = nil }
            func send(_ command: MediaCommand) {}
            func runSelfTest() async -> Bool { true }
            func emit(_ update: MediaUpdate) { onUpdate?(update) }
        }

        let provider = StubProvider()
        var latestState: NowPlayingViewState?
        let module = NowPlayingModule(
            provider: provider,
            peekOnTrackChange: { false },
            onViewStateChanged: { latestState = $0 },
            onHealthChanged: { _ in }
        )
        try module.start { _ in }

        let solidPurple = try XCTUnwrap(makeSolidCGImage(red: 130, green: 60, blue: 235))
        let track = NowPlayingTrack(
            trackID: "spotify:track:1",
            title: "Midnight City",
            artist: "M83",
            album: "Hurry Up, We're Dreaming",
            bundleIdentifier: "com.spotify.client",
            isPlaying: true,
            playbackRate: 1.0,
            duration: 243,
            elapsedTime: 12,
            timestamp: Date(),
            canPlayPause: true,
            canNext: true,
            canPrevious: true,
            canSeek: true,
            artworkKey: "art-1"
        )

        provider.emit(MediaUpdate(track: track, artwork: solidPurple, artworkChanged: true))

        let exp = expectation(description: "artwork accent propagated")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)

        let accent = try XCTUnwrap(latestState?.artworkAccent)
        XCTAssertGreaterThan(accent.blue, accent.green, "Extracted purple artwork accent should remain blue-dominant")

        provider.emit(MediaUpdate(track: nil, artwork: nil, artworkChanged: true))
        let clearExp = expectation(description: "track cleared")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            clearExp.fulfill()
        }
        wait(for: [clearExp], timeout: 1.0)
        XCTAssertNil(latestState)

        module.stop()
    }

    private func makeSolidCGImage(red: UInt8, green: UInt8, blue: UInt8) -> CGImage? {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            pixels[i] = red
            pixels[i + 1] = green
            pixels[i + 2] = blue
            pixels[i + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        return pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(
                data: buf.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }
            return ctx.makeImage()
        }
    }
}
