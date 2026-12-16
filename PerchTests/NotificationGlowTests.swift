import CoreGraphics
import Foundation
import XCTest
@testable import Perch

final class NotificationGlowTests: XCTestCase {
    // MARK: - Banner Parsing & App Matching

    func testBannerParserExtractsAppFromDescriptionStacksAndImageFallback() {
        let standardBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "Messages, John Doe, Are we still on for lunch?",
            title: nil,
            staticTexts: ["John Doe", "Are we still on for lunch?"],
            imageDescriptions: ["Messages"],
            fingerprint: "f1"
        )
        XCTAssertEqual(NotificationBannerParser.extractCandidateAppNames(from: standardBanner).first, "Messages")

        let stackBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBannerStack",
            description: "3 notifications from Slack, #engineering, Build succeeded",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "f2"
        )
        XCTAssertEqual(NotificationBannerParser.extractCandidateAppNames(from: stackBanner).first, "Slack")

        let imageFallbackBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterAlert",
            description: nil,
            title: nil,
            staticTexts: ["New message"],
            imageDescriptions: ["App Icon", "WhatsApp icon"],
            fingerprint: "f3"
        )
        XCTAssertEqual(NotificationBannerParser.extractCandidateAppNames(from: imageFallbackBanner).first, "WhatsApp")
    }

    func testResolveMatchHonorsSelectedAppsScopeDisabledMuteAndCustomColors() {
        let customSlackColor = GlowRGBColor(red: 0.9, green: 0.1, blue: 0.4)
        let watched = [
            WatchedNotificationApp(
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                displayName: "Slack",
                isEnabled: true,
                customColor: customSlackColor
            ),
            WatchedNotificationApp(
                bundleIdentifier: "net.whatsapp.WhatsApp",
                displayName: "WhatsApp",
                isEnabled: false,
                customColor: nil
            ),
        ]

        let installed = [
            InstalledAppDescriptor(
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                displayName: "Slack",
                aliases: ["Slack"],
                appURL: nil
            ),
            InstalledAppDescriptor(
                bundleIdentifier: "net.whatsapp.WhatsApp",
                displayName: "WhatsApp",
                aliases: ["WhatsApp", "WhatsApp Messenger"],
                appURL: nil
            ),
            InstalledAppDescriptor(
                bundleIdentifier: "com.apple.mail",
                displayName: "Mail",
                aliases: ["Mail"],
                appURL: nil
            ),
        ]

        let slackBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "Slack, #general, Hello team",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "slack-1"
        )
        let whatsappBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "WhatsApp, Alice, Photo",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "wa-1"
        )
        let mailBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "Mail, Receipt, Order confirmed",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "mail-1"
        )
        let selfBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "Perch, Diagnostic, Test",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "perch-1"
        )

        // Selected apps mode: enabled Slack matches with custom color; disabled WhatsApp and unlisted Mail do not.
        let slackMatch = NotificationBannerParser.resolveMatch(
            banner: slackBanner,
            watchedApps: watched,
            scope: .selectedApps,
            installedApps: installed
        )
        XCTAssertEqual(slackMatch?.bundleIdentifier, "com.tinyspeck.slackmacgap")
        XCTAssertEqual(slackMatch?.customColor, customSlackColor)

        XCTAssertNil(NotificationBannerParser.resolveMatch(
            banner: whatsappBanner,
            watchedApps: watched,
            scope: .selectedApps,
            installedApps: installed
        ))
        XCTAssertNil(NotificationBannerParser.resolveMatch(
            banner: mailBanner,
            watchedApps: watched,
            scope: .selectedApps,
            installedApps: installed
        ))

        // All apps mode: unlisted Mail resolves cleanly to installed bundle ID; disabled WhatsApp remains muted; Perch itself is ignored.
        let mailMatch = NotificationBannerParser.resolveMatch(
            banner: mailBanner,
            watchedApps: watched,
            scope: .allApps,
            installedApps: installed
        )
        XCTAssertEqual(mailMatch?.bundleIdentifier, "com.apple.mail")
        XCTAssertNil(mailMatch?.customColor)

        XCTAssertNil(NotificationBannerParser.resolveMatch(
            banner: whatsappBanner,
            watchedApps: watched,
            scope: .allApps,
            installedApps: installed
        ), "Disabled app rule must remain muted even in allApps scope")

        XCTAssertNil(NotificationBannerParser.resolveMatch(
            banner: selfBanner,
            watchedApps: watched,
            scope: .allApps,
            installedApps: installed
        ), "Perch should never self-trigger glow on its own notifications")
    }

    func testResolveMatchHandlesTeamsAndChromeDisplayAliases() {
        let watched = [
            WatchedNotificationApp(bundleIdentifier: "com.microsoft.teams2", displayName: "Microsoft Teams"),
            WatchedNotificationApp(bundleIdentifier: "com.google.Chrome", displayName: "Google Chrome"),
        ]

        let teamsBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "Microsoft Teams (work or school), Standup, Starting now",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "teams-1"
        )
        let chromeBanner = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "Chrome, Calendar, Reminder",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "chrome-1"
        )

        XCTAssertEqual(
            NotificationBannerParser.resolveMatch(banner: teamsBanner, watchedApps: watched, scope: .selectedApps, installedApps: [])?.bundleIdentifier,
            "com.microsoft.teams2"
        )
        XCTAssertEqual(
            NotificationBannerParser.resolveMatch(banner: chromeBanner, watchedApps: watched, scope: .selectedApps, installedApps: [])?.bundleIdentifier,
            "com.google.Chrome"
        )
    }

    // MARK: - Deduplicator

    func testDeduplicatorSeedsInitialBannersAndRetriggersAfterDismissal() {
        var dedup = NotificationBannerDeduplicator(perAppCooldown: 0.8)
        let bannerA = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "Slack, #ops, Alert",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "fp-a"
        )
        let bannerB = ExtractedNotificationBanner(
            subrole: "AXNotificationCenterBanner",
            description: "Messages, Sam, Ping",
            title: nil,
            staticTexts: [],
            imageDescriptions: [],
            fingerprint: "fp-b"
        )

        // Pre-existing banner at launch must not emit.
        dedup.seedInitialVisible([bannerA])
        XCTAssertTrue(dedup.ingestVisible([bannerA]).isEmpty)

        // New banner arrives alongside bannerA.
        let firstNew = dedup.ingestVisible([bannerA, bannerB])
        XCTAssertEqual(firstNew, [bannerB])

        // Repeated layout event while still visible must not re-emit.
        XCTAssertTrue(dedup.ingestVisible([bannerA, bannerB]).isEmpty)

        // Once bannerB disappears, a future identical bannerB can trigger again.
        XCTAssertTrue(dedup.ingestVisible([bannerA]).isEmpty)
        XCTAssertEqual(dedup.ingestVisible([bannerA, bannerB]), [bannerB])

        // Cooldown prevents rapid double emission for the same bundle ID.
        let t0 = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(dedup.recordAndCheckCooldown(forBundleIdentifier: "com.apple.MobileSMS", now: t0))
        XCTAssertFalse(dedup.recordAndCheckCooldown(forBundleIdentifier: "com.apple.MobileSMS", now: t0.addingTimeInterval(0.3)))
        XCTAssertTrue(dedup.recordAndCheckCooldown(forBundleIdentifier: "com.apple.MobileSMS", now: t0.addingTimeInterval(0.9)))
    }

    // MARK: - State Tracker Lifecycle

    func testStateTrackerTransitionsPulsingToLingeringToClearedAndPromotesStack() {
        var tracker = NotificationGlowStateTracker()
        let t0 = Date(timeIntervalSince1970: 2_000)

        let d1 = tracker.recordNotification(
            bundleIdentifier: "net.whatsapp.WhatsApp",
            appName: "WhatsApp",
            color: GlowRGBColor(palette: .whatsapp),
            now: t0,
            pulseDuration: 5.0,
            keepUntilOpened: true,
            lingerMaxDuration: 600
        )
        XCTAssertEqual(tracker.phase, .pulsing)
        XCTAssertEqual(tracker.items.count, 1)
        XCTAssertEqual(tracker.items.first?.count, 1)
        XCTAssertEqual(d1, t0.addingTimeInterval(5.0))

        // Second notification from same app increments count and refreshes pulse.
        _ = tracker.recordNotification(
            bundleIdentifier: "net.whatsapp.WhatsApp",
            appName: "WhatsApp",
            color: GlowRGBColor(palette: .whatsapp),
            now: t0.addingTimeInterval(2.0),
            pulseDuration: 5.0,
            keepUntilOpened: true,
            lingerMaxDuration: 600
        )
        XCTAssertEqual(tracker.items.count, 1)
        XCTAssertEqual(tracker.items.first?.count, 2)

        // Second app arrives and becomes primary; WhatsApp stays stacked behind it.
        _ = tracker.recordNotification(
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            appName: "Slack",
            color: GlowRGBColor(palette: .slack),
            now: t0.addingTimeInterval(3.0),
            pulseDuration: 5.0,
            keepUntilOpened: true,
            lingerMaxDuration: 600
        )
        XCTAssertEqual(tracker.items.map(\.appName), ["Slack", "WhatsApp"])

        // After all pulse windows elapse (t0 + 8.5), transitions to static zero-CPU lingering phase.
        let changedToLinger = tracker.advance(now: t0.addingTimeInterval(8.5))
        XCTAssertTrue(changedToLinger)
        XCTAssertEqual(tracker.phase, .lingering)
        XCTAssertEqual(tracker.items.count, 2)

        // Activating Slack auto-clears Slack and promotes WhatsApp back to primary.
        let clearedSlack = tracker.clearApp(bundleIdentifier: "com.tinyspeck.slackmacgap", now: t0.addingTimeInterval(9.0))
        XCTAssertTrue(clearedSlack)
        XCTAssertEqual(tracker.items.map(\.appName), ["WhatsApp"])

        // Expiry cleans up remaining lingering entry and returns nil deadline (zero idle wakeups).
        let expired = tracker.advance(now: t0.addingTimeInterval(700))
        XCTAssertTrue(expired)
        XCTAssertTrue(tracker.items.isEmpty)
        XCTAssertNil(tracker.nextDeadline(after: t0.addingTimeInterval(700)))
        XCTAssertNil(tracker.viewState(style: .pulse, intensity: .balanced))
    }

    func testStateTrackerWithoutLingerClearsImmediatelyAfterPulse() {
        var tracker = NotificationGlowStateTracker()
        let t0 = Date(timeIntervalSince1970: 3_000)

        let deadline = tracker.recordNotification(
            bundleIdentifier: "com.apple.MobileSMS",
            appName: "Messages",
            color: GlowRGBColor(palette: .messages),
            now: t0,
            pulseDuration: 4.0,
            keepUntilOpened: false
        )
        XCTAssertEqual(deadline, t0.addingTimeInterval(4.0))
        XCTAssertEqual(tracker.phase, .pulsing)

        XCTAssertTrue(tracker.advance(now: t0.addingTimeInterval(4.1)))
        XCTAssertTrue(tracker.items.isEmpty)
        XCTAssertNil(tracker.nextDeadline(after: t0.addingTimeInterval(4.1)))
    }

    // MARK: - Dominant Icon Color Extraction & Brand Palettes

    func testMessagingBrandPalettesAndIconColorExtraction() {
        XCTAssertEqual(AppAppearanceResolver.knownPalette(forBundleIdentifier: "com.apple.MobileSMS"), .messages)
        XCTAssertEqual(AppAppearanceResolver.knownPalette(forBundleIdentifier: "net.whatsapp.WhatsApp"), .whatsapp)
        XCTAssertEqual(AppAppearanceResolver.knownPalette(forBundleIdentifier: "com.tinyspeck.slackmacgap"), .slack)
        XCTAssertEqual(AppAppearanceResolver.knownPalette(forBundleIdentifier: "com.hnc.Discord"), .discord)
        XCTAssertNil(AppAppearanceResolver.knownPalette(forBundleIdentifier: "com.unknown.customapp"))

        // Synthesize a solid vibrant teal 16x16 CGImage and verify dominant color extraction.
        let width = 16
        let height = 16
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return XCTFail("Failed to allocate synthetic CGContext")
        }
        ctx.setFillColor(red: 0.12, green: 0.82, blue: 0.68, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage() else {
            return XCTFail("Failed to create synthetic CGImage")
        }

        let extracted = AppIconColorExtractor.extractDominantColor(from: image)
        XCTAssertNotNil(extracted)
        if let rgb = extracted {
            XCTAssertGreaterThan(rgb.green, rgb.red, "Extracted teal should have strong green channel")
            XCTAssertGreaterThan(rgb.blue, rgb.red, "Extracted teal should have strong blue channel")
        }
    }

    // MARK: - Settings Persistence

    @MainActor
    func testNotificationGlowSettingsPersistAndDefaultOff() {
        let suiteName = "com.perch.tests.notificationGlow.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(defaults: defaults)
        XCTAssertFalse(store.enableNotificationGlow, "Notification Glow must default to off")
        XCTAssertEqual(store.notificationGlowScope, .selectedApps)
        XCTAssertEqual(store.notificationGlowStyle, .pulse)
        XCTAssertEqual(store.notificationGlowIntensity, .balanced)
        XCTAssertEqual(store.notificationGlowDurationSeconds, 5)
        XCTAssertTrue(store.notificationGlowKeepUntilOpened)
        XCTAssertFalse(store.notificationGlowHaptic)
        XCTAssertTrue(store.watchedNotificationApps.isEmpty)

        store.enableNotificationGlow = true
        store.notificationGlowScope = .allApps
        store.notificationGlowStyle = .halo
        store.notificationGlowIntensity = .vivid
        store.notificationGlowDurationSeconds = 8
        store.notificationGlowKeepUntilOpened = false
        store.addWatchedNotificationApp(
            WatchedNotificationApp(
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                displayName: "Slack",
                isEnabled: true,
                customColor: GlowRGBColor(red: 0.85, green: 0.2, blue: 0.5)
            )
        )

        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertTrue(reloaded.enableNotificationGlow)
        XCTAssertEqual(reloaded.notificationGlowScope, .allApps)
        XCTAssertEqual(reloaded.notificationGlowStyle, .halo)
        XCTAssertEqual(reloaded.notificationGlowIntensity, .vivid)
        XCTAssertEqual(reloaded.notificationGlowDurationSeconds, 8)
        XCTAssertFalse(reloaded.notificationGlowKeepUntilOpened)
        XCTAssertEqual(reloaded.watchedNotificationApps.count, 1)
        XCTAssertEqual(reloaded.watchedNotificationApps.first?.bundleIdentifier, "com.tinyspeck.slackmacgap")
        XCTAssertEqual(reloaded.watchedNotificationApps.first?.customColor, GlowRGBColor(red: 0.85, green: 0.2, blue: 0.5))
    }
}
