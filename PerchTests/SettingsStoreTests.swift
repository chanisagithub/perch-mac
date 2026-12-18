import Foundation
import Observation
import XCTest
@testable import Perch

@MainActor
final class SettingsStoreTests: XCTestCase {
    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, cleanup: () -> Void) {
        let suiteName = "com.perch.tests.settings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        return (defaults, { defaults.removePersistentDomain(forName: suiteName) })
    }

    func testDefaultsPersistenceAndRoundTripAcrossAllStorageTypes() throws {
        let (defaults, cleanup) = try makeIsolatedDefaults()
        defer { cleanup() }

        let store = SettingsStore(defaults: defaults)

        XCTAssertEqual(store.displayPreference, .builtInWithFallback)
        XCTAssertEqual(store.islandStylePreference, .automatic)
        XCTAssertEqual(store.hoverDelayMilliseconds, 180)
        XCTAssertTrue(store.enableAirDropZone)
        XCTAssertEqual(store.dropZoneTriggerMode, .nearNotch)
        XCTAssertEqual(store.shelfExpiryHours, 24)
        XCTAssertFalse(store.enableNotificationGlow)
        XCTAssertTrue(store.watchedNotificationApps.isEmpty)

        store.displayPreference = .externalWithFallback
        store.islandStylePreference = .dynamicIsland
        store.hoverDelayMilliseconds = 250
        store.enableHaptics = false
        store.weatherCity = "Colombo"
        store.weatherTemperatureUnit = .fahrenheit
        store.dropZoneTriggerMode = .onDragStart
        store.shelfExpiryHours = 12
        store.addWatchedNotificationApp(
            WatchedNotificationApp(bundleIdentifier: "com.apple.mail", displayName: "Mail", isEnabled: true)
        )
        store.setWatchedNotificationAppEnabled(bundleIdentifier: "com.apple.mail", isEnabled: false)

        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.displayPreference, .externalWithFallback)
        XCTAssertEqual(reloaded.islandStylePreference, .dynamicIsland)
        XCTAssertEqual(reloaded.hoverDelayMilliseconds, 250)
        XCTAssertFalse(reloaded.enableHaptics)
        XCTAssertEqual(reloaded.weatherCity, "Colombo")
        XCTAssertEqual(reloaded.weatherTemperatureUnit, .fahrenheit)
        XCTAssertEqual(reloaded.dropZoneTriggerMode, .onDragStart)
        XCTAssertEqual(reloaded.shelfExpiryHours, 12)
        XCTAssertEqual(reloaded.watchedNotificationApps.count, 1)
        XCTAssertEqual(reloaded.watchedNotificationApps.first?.bundleIdentifier, "com.apple.mail")
        XCTAssertEqual(reloaded.watchedNotificationApps.first?.isEnabled, false)
    }

    func testClampingAndChangeDeduplication() throws {
        let (defaults, cleanup) = try makeIsolatedDefaults()
        defer { cleanup() }

        defaults.set(5, forKey: "perch.hoverDelayMs")
        defaults.set(99, forKey: "perch.extras.roundedCorners.radius")
        defaults.set(0, forKey: "perch.module.dropZone.shelfExpiryHours")

        let store = SettingsStore(defaults: defaults)
        XCTAssertEqual(store.hoverDelayMilliseconds, 60)
        XCTAssertEqual(store.bottomCornerRadius, 20)
        XCTAssertEqual(store.shelfExpiryHours, 1)

        var changeCount = 0
        store.onChange = { changeCount += 1 }

        // Writing an identical value (or one that clamps to the current value) must NOT fire onChange.
        store.hoverDelayMilliseconds = 60
        store.hoverDelayMilliseconds = 10
        XCTAssertEqual(changeCount, 0)

        // Writing a value that clamps to a new bound fires onChange once and persists the clamped value.
        store.hoverDelayMilliseconds = 9999
        XCTAssertEqual(store.hoverDelayMilliseconds, 600)
        XCTAssertEqual(defaults.integer(forKey: "perch.hoverDelayMs"), 600)
        XCTAssertEqual(changeCount, 1)

        store.notificationGlowDurationSeconds = 50
        XCTAssertEqual(store.notificationGlowDurationSeconds, 15)
        XCTAssertEqual(changeCount, 2)
    }

    func testStoredSettingTriggersSwiftObservationTracking() throws {
        let (defaults, cleanup) = try makeIsolatedDefaults()
        defer { cleanup() }

        let store = SettingsStore(defaults: defaults)
        let changed = expectation(description: "Observation onChange invoked")

        withObservationTracking {
            _ = store.dropZoneTriggerMode
        } onChange: {
            changed.fulfill()
        }

        store.dropZoneTriggerMode = .onDragStart
        wait(for: [changed], timeout: 1.0)
    }
}
