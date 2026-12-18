import AppIntents
import Foundation
import XCTest
@testable import Perch

@MainActor
final class ShortcutsAndTimerTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_760_000_000)

    func testIslandTimerStateLifecyclePauseResumeAddTimeAndCompletion() {
        var timer = IslandTimerState(label: "  Pomodoro  ", duration: 300, now: baseDate)
        XCTAssertEqual(timer.label, "Pomodoro")
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.remaining(at: baseDate), 300, accuracy: 0.01)
        XCTAssertEqual(timer.progress(at: baseDate), 0.0, accuracy: 0.001)

        // Advance 2 minutes -> 180s remaining, 40% progress.
        let at2m = baseDate.addingTimeInterval(120)
        XCTAssertEqual(timer.remaining(at: at2m), 180, accuracy: 0.01)
        XCTAssertEqual(timer.progress(at: at2m), 0.4, accuracy: 0.001)
        XCTAssertFalse(timer.markFinishedIfElapsed(at: at2m))

        // Pause at t+2m and verify remaining freezes across time.
        timer.pause(at: at2m)
        XCTAssertTrue(timer.isPaused)
        XCTAssertNil(timer.endsAt)
        let at10m = baseDate.addingTimeInterval(600)
        XCTAssertEqual(timer.remaining(at: at10m), 180, accuracy: 0.01)

        // Add +1m while paused -> 240s remaining.
        timer.addTime(60, at: at10m)
        XCTAssertEqual(timer.remaining(at: at10m), 240, accuracy: 0.01)

        // Resume at t+10m -> ends at t+14m.
        timer.resume(at: at10m)
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.endsAt, at10m.addingTimeInterval(240))

        // Mark finished at t+14m.
        let at14m = at10m.addingTimeInterval(240)
        XCTAssertTrue(timer.markFinishedIfElapsed(at: at14m))
        XCTAssertTrue(timer.isFinished)
        XCTAssertEqual(timer.remaining(at: at14m), 0)
        XCTAssertEqual(timer.progress(at: at14m), 1.0, accuracy: 0.001)
    }

    func testTimerFormattingAndClamping() {
        XCTAssertEqual(IslandTimerFormatter.format(0), "0:00")
        XCTAssertEqual(IslandTimerFormatter.format(59), "0:59")
        XCTAssertEqual(IslandTimerFormatter.format(305), "5:05")
        XCTAssertEqual(IslandTimerFormatter.format(3661), "1:01:01")
        XCTAssertEqual(IslandTimerFormatter.spokenDuration(1), "1 second")
        XCTAssertEqual(IslandTimerFormatter.spokenDuration(300), "5 minutes")
        XCTAssertEqual(IslandTimerFormatter.spokenDuration(3660), "1 hour 1 minute")

        // Clamps below 1s and above 24h, and defaults blank labels to "Timer".
        let tooShort = IslandTimerState(label: "   ", duration: -10, now: baseDate)
        XCTAssertEqual(tooShort.label, "Timer")
        XCTAssertEqual(tooShort.totalDuration, 1)

        let tooLong = IslandTimerState(label: "Marathon", duration: 200_000, now: baseDate)
        XCTAssertEqual(tooLong.totalDuration, IslandTimerState.maxDurationSeconds)
    }

    func testShortcutsActionBridgeQueuesBeforeAttachAndDrainsOnAttach() {
        let bridge = ShortcutsActionBridge()
        var received: [ShortcutsCommand] = []

        bridge.dispatch(.startTimer(label: "Tea", duration: 180))
        bridge.dispatch(.showMessage(ShortcutsMessageRequest(title: "Deploy Done", detail: "v1.2", symbolName: "checkmark.circle.fill", duration: 5)))
        XCTAssertTrue(received.isEmpty)

        bridge.attach { command in
            received.append(command)
            return true
        }
        XCTAssertEqual(received.count, 2)
        XCTAssertEqual(received[0], .startTimer(label: "Tea", duration: 180))

        // Subsequent dispatches execute immediately.
        XCTAssertTrue(bridge.dispatch(.stopTimer))
        XCTAssertEqual(received.count, 3)
        XCTAssertEqual(received[2], .stopTimer)
    }

    func testShortcutsControllerPublishesTimerCompletionAndMessages() {
        var actions: [ModuleAction] = []
        var latestTimer: IslandTimerState?

        let controller = ShortcutsController(
            onPublishAction: { actions.append($0) },
            onTimerStateChanged: { latestTimer = $0 }
        )
        defer { controller.teardown() }

        // Start a 2-minute timer.
        controller.startTimer(label: "Coffee", duration: 120, now: baseDate)
        XCTAssertEqual(latestTimer?.label, "Coffee")
        XCTAssertTrue(latestTimer?.isRunning == true)

        guard case let .publish(timerEvent) = actions.last else {
            return XCTFail("Expected published timer event")
        }
        XCTAssertEqual(timerEvent.id, ShortcutsController.timerEventID)
        XCTAssertEqual(timerEvent.priority, .deviceOrPower)
        XCTAssertTrue(timerEvent.prefersPeek)

        // Complete timer at t+120s -> revokes running event and publishes high-priority "Timer Done" peek.
        controller.handleTimerCompleted(now: baseDate.addingTimeInterval(120))
        XCTAssertTrue(latestTimer?.isFinished == true)
        guard case let .publish(doneEvent) = actions.last else {
            return XCTFail("Expected published completion notice")
        }
        XCTAssertEqual(doneEvent.id, ShortcutsController.timerDoneEventID)
        XCTAssertEqual(doneEvent.priority, .userAction)
        XCTAssertEqual(doneEvent.kind.primaryLabel, "Timer Done")
        XCTAssertEqual(doneEvent.kind.secondaryLabel, "Coffee")

        // Show message clamps duration and publishes userAction peek.
        let msg = ShortcutsMessageRequest(title: "Build Green", detail: "All 70 tests passed", symbolName: "checkmark.circle.fill", duration: 99)
        XCTAssertEqual(msg.duration, ShortcutsMessageRequest.maxDurationSeconds)
        controller.showMessage(msg, now: baseDate)
        guard case let .publish(msgEvent) = actions.last else {
            return XCTFail("Expected published message event")
        }
        XCTAssertEqual(msgEvent.id, ShortcutsController.messageEventID)
        XCTAssertEqual(msgEvent.priority, .userAction)
        XCTAssertEqual(msgEvent.kind.primaryLabel, "Build Green")
        XCTAssertEqual(msgEvent.kind.secondaryLabel, "All 70 tests passed")
        XCTAssertEqual(msgEvent.expiresAt, baseDate.addingTimeInterval(30))

        // Stopping clears timer state cleanly.
        XCTAssertTrue(controller.stopTimer())
        XCTAssertNil(latestTimer)
        XCTAssertFalse(controller.stopTimer())
    }

    func testAppIntentsPerformDispatchesThroughBridgeAndValidatesInputs() async throws {
        var dispatched: [ShortcutsCommand] = []
        ShortcutsActionBridge.shared.attach { command in
            dispatched.append(command)
            return command != .stopTimer ? true : true
        }
        defer { ShortcutsActionBridge.shared.detach() }

        // StartIslandTimerIntent
        let startIntent = StartIslandTimerIntent(duration: 3, unit: .minutes, label: "Standup")
        _ = try await startIntent.perform()
        XCTAssertEqual(dispatched.last, .startTimer(label: "Standup", duration: 180))

        // Invalid duration throws cleanly.
        let badTimer = StartIslandTimerIntent(duration: 0, unit: .seconds, label: "Bad")
        do {
            _ = try await badTimer.perform()
            XCTFail("Expected invalidDuration error")
        } catch let error as PerchIntentError {
            XCTAssertEqual(error, .invalidDuration)
        }

        // ShowIslandMessageIntent
        let msgIntent = ShowIslandMessageIntent(title: "Focus Mode", detail: "25m sprint", icon: .bolt, durationSeconds: 6)
        _ = try await msgIntent.perform()
        XCTAssertEqual(
            dispatched.last,
            .showMessage(ShortcutsMessageRequest(title: "Focus Mode", detail: "25m sprint", symbolName: "bolt.fill", duration: 6))
        )

        // Empty message throws cleanly.
        let emptyMsg = ShowIslandMessageIntent(title: "   ", detail: "", icon: .bell, durationSeconds: 4)
        do {
            _ = try await emptyMsg.perform()
            XCTFail("Expected emptyMessage error")
        } catch let error as PerchIntentError {
            XCTAssertEqual(error, .emptyMessage)
        }

        // StopIslandTimerIntent
        let stopIntent = StopIslandTimerIntent()
        _ = try await stopIntent.perform()
        XCTAssertEqual(dispatched.last, .stopTimer)
    }
}
