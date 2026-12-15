import XCTest
@testable import Perch

final class AppAppearanceTests: XCTestCase {
    func testAppPaletteResolutionForCommonAppsAndFallback() {
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "com.spotify.client"), .spotify)
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "com.apple.Music"), .appleMusic)
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "com.apple.Podcasts"), .applePodcasts)
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "com.apple.Safari"), .safari)
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "com.google.Chrome"), .chrome)
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "company.thebrowser.Browser"), .arc)
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "org.videolan.vlc"), .vlc)
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "com.github.th-ch.youtube-music"), .youtube)
        XCTAssertEqual(AppAppearanceResolver.palette(for: .claudeCode), .claude)
        XCTAssertEqual(AppAppearanceResolver.palette(for: .codex), .codex)
        XCTAssertEqual(AppAppearanceResolver.palette(forBundleIdentifier: "com.unknown.player"), .perchDefault)
    }

    func testEffectiveBundleIdentifierPrefersHostAppOverWebKitHelper() {
        let resolved = AppAppearanceResolver.effectiveBundleIdentifier(
            bundleID: "com.apple.WebKit.GPU",
            parentBundleID: "com.apple.Safari"
        )
        XCTAssertEqual(resolved, "com.apple.Safari")

        let direct = AppAppearanceResolver.effectiveBundleIdentifier(
            bundleID: "com.spotify.client",
            parentBundleID: "com.spotify.client"
        )
        XCTAssertEqual(direct, "com.spotify.client")

        var parser = MediaStreamParser()
        let safariJSON = """
        {
          "type": "data",
          "diff": false,
          "payload": {
            "title": "Lecture Video",
            "bundleIdentifier": "com.apple.WebKit.GPU",
            "parentApplicationBundleIdentifier": "com.apple.Safari",
            "playing": true
          }
        }
        """
        guard case let .updated(track, _) = parser.parseLine(Data(safariJSON.utf8)) else {
            return XCTFail("Expected Safari track update")
        }
        XCTAssertEqual(track.bundleIdentifier, "com.apple.Safari")
        XCTAssertEqual(track.shortAppName, "Safari")
    }

    func testAppIconResolverDownscalesInstalledAppIconAndHandlesMissingBundle() async {
        let resolver = AppIconResolver()

        let safariIcon = await resolver.icon(forBundleIdentifier: "com.apple.Safari")
        XCTAssertNotNil(safariIcon, "Installed system app should resolve native icon")
        XCTAssertEqual(safariIcon?.width, 36)
        XCTAssertEqual(safariIcon?.height, 36)

        let missingIcon = await resolver.icon(forBundleIdentifier: "com.perch.definitely.nonexistent.app")
        XCTAssertNil(missingIcon)
    }

    @MainActor
    func testLiquidGlassRespectsSettingAndReduceTransparency() {
        let model = IslandViewModel(
            snapshot: IslandStateMachine().snapshot,
            layout: nil,
            reduceMotion: false,
            showIdlePillOnNotchless: true
        )

        XCTAssertTrue(model.usesLiquidGlass, "Liquid Glass should default to enabled when Reduce Transparency is off")

        model.reduceTransparency = true
        XCTAssertFalse(model.usesLiquidGlass, "System Reduce Transparency must automatically disable Liquid Glass")

        model.reduceTransparency = false
        model.enableLiquidGlass = false
        XCTAssertFalse(model.usesLiquidGlass, "User preference off must disable Liquid Glass")

        model.enableLiquidGlass = true
        XCTAssertTrue(model.usesLiquidGlass)
    }
}
