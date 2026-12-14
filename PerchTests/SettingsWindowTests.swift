import AppKit
import XCTest
@testable import Perch

@MainActor
final class SettingsWindowTests: XCTestCase {
    func testSettingsWindowOpensWithNonZeroSizeAndClosesCleanly() {
        let coordinator = AppCoordinator()
        defer { coordinator.terminate() }

        coordinator.openSettings()
        guard let window = coordinator.settingsWindow else {
            XCTFail("Settings window should be created when opened")
            return
        }

        XCTAssertGreaterThanOrEqual(window.frame.width, 468)
        XCTAssertGreaterThanOrEqual(window.frame.height, 520)
        XCTAssertTrue(window.styleMask.contains(.closable))

        window.performClose(nil)
        XCTAssertNil(coordinator.settingsWindow, "Settings window should close and release cleanly")

        // Re-opening after close should succeed with full dimensions.
        coordinator.openSettings()
        XCTAssertNotNil(coordinator.settingsWindow)
        XCTAssertGreaterThanOrEqual(coordinator.settingsWindow?.frame.width ?? 0, 468)
        coordinator.settingsWindow?.performClose(nil)
        XCTAssertNil(coordinator.settingsWindow)
    }
}
