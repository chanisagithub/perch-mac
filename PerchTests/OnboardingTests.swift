import AppKit
import Foundation
import XCTest
@testable import Perch

@MainActor
final class OnboardingTests: XCTestCase {
    func testOnboardingStepOrderingAndNavigation() {
        let all = OnboardingStep.allCases
        XCTAssertEqual(all, [.welcome, .codingAgents, .notificationGlow, .ready])
        XCTAssertNil(OnboardingStep.welcome.previous)
        XCTAssertEqual(OnboardingStep.welcome.next, .codingAgents)
        XCTAssertEqual(OnboardingStep.codingAgents.next, .notificationGlow)
        XCTAssertEqual(OnboardingStep.notificationGlow.next, .ready)
        XCTAssertNil(OnboardingStep.ready.next)
        XCTAssertTrue(OnboardingStep.ready.isLast)
        XCTAssertFalse(OnboardingStep.welcome.isLast)
    }

    func testOnboardingWindowOpensPersistsCompletionAndReleasesOnClose() throws {
        let suiteName = "com.perch.tests.onboarding.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        XCTAssertFalse(settings.hasCompletedOnboarding, "Fresh install must default to showing onboarding")

        let viewModel = IslandViewModel(
            snapshot: IslandStateMachine().snapshot,
            layout: nil,
            reduceMotion: true,
            showIdlePillOnNotchless: true
        )

        let controller = OnboardingWindowController()
        var completedCount = 0

        controller.open(
            settings: settings,
            viewModel: viewModel,
            callbacks: OnboardingWindowController.Callbacks(
                onToggleLaunchAtLogin: { _ in LaunchAtLoginSnapshot(isEnabled: false, statusLabel: "Off") },
                onPreviewPeek: {},
                onPreviewNotificationGlow: {},
                onRecheckNotificationPermission: {},
                onOpenSettings: {},
                onCompleted: {
                    completedCount += 1
                    settings.hasCompletedOnboarding = true
                }
            )
        )

        let window = try XCTUnwrap(controller.window)
        XCTAssertGreaterThanOrEqual(window.frame.width, 500)
        XCTAssertGreaterThanOrEqual(window.frame.height, 480)
        XCTAssertTrue(window.styleMask.contains(.closable))

        window.performClose(nil)
        XCTAssertNil(controller.window, "Onboarding window must release immediately on close")
        XCTAssertEqual(completedCount, 1)
        XCTAssertTrue(settings.hasCompletedOnboarding)

        // Confirm completion survives into a fresh SettingsStore launch.
        let nextLaunch = SettingsStore(defaults: defaults)
        XCTAssertTrue(nextLaunch.hasCompletedOnboarding)
    }
}
