import XCTest
@testable import Perch

final class IslandStateTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    func testPriorityOrderingPreemptsAndRestoresQueue() {
        var machine = IslandStateMachine()

        let music = IslandEvent(
            id: "media.nowPlaying",
            moduleID: "media",
            priority: .nowPlaying,
            kind: .nowPlaying(title: "Track A", artist: "Artist A", isPlaying: true),
            prefersPeek: false,
            timestamp: baseDate
        )
        machine.publish(music, now: baseDate)
        XCTAssertEqual(machine.snapshot.activeEvent?.id, "media.nowPlaying")
        XCTAssertEqual(machine.snapshot.presentation, .compact)

        let charging = IslandEvent(
            id: "power.charging",
            moduleID: "power",
            priority: .deviceOrPower,
            kind: .power(title: "Charging", detail: "84%", level: 0.84, isCharging: true),
            prefersPeek: true,
            peekDuration: 3.0,
            expiresAt: baseDate.addingTimeInterval(3.0),
            timestamp: baseDate.addingTimeInterval(1)
        )
        let chargeEffect = machine.publish(charging, now: baseDate.addingTimeInterval(1))
        XCTAssertEqual(machine.snapshot.activeEvent?.id, "power.charging")
        XCTAssertEqual(machine.snapshot.presentation, .peek)
        XCTAssertEqual(chargeEffect.triggerHaptic, .peek)
        XCTAssertEqual(machine.snapshot.queuedEvents.map(\.id), ["power.charging", "media.nowPlaying"])

        let agent = IslandEvent(
            id: "agent.claude",
            moduleID: "agents",
            priority: .agentNeedsInput,
            kind: .agent(sessionCount: 2, needsInputCount: 1, primaryProject: "perch_mac", statusLabel: "Needs input"),
            prefersPeek: true,
            peekDuration: 4.0,
            expiresAt: nil,
            timestamp: baseDate.addingTimeInterval(2)
        )
        machine.publish(agent, now: baseDate.addingTimeInterval(2))
        XCTAssertEqual(machine.snapshot.activeEvent?.id, "agent.claude")
        XCTAssertEqual(machine.snapshot.presentation, .peek)
        XCTAssertEqual(machine.snapshot.queuedEvents.map(\.id), ["agent.claude", "power.charging", "media.nowPlaying"])

        // Revoking agent input restores charging (if not expired), then expiring charging restores music.
        machine.revoke(eventID: "agent.claude", now: baseDate.addingTimeInterval(2.5))
        XCTAssertEqual(machine.snapshot.activeEvent?.id, "power.charging")
        XCTAssertEqual(machine.snapshot.presentation, .compact)

        let expiryEffect = machine.purgeExpired(now: baseDate.addingTimeInterval(5.0))
        XCTAssertEqual(machine.snapshot.activeEvent?.id, "media.nowPlaying")
        XCTAssertNil(expiryEffect.nextDeadline, "Steady-state queue must schedule zero deadlines")
    }

    func testLowerPriorityPeekDoesNotInterruptHigherPriorityEvent() {
        var machine = IslandStateMachine()

        let agent = IslandEvent(
            id: "agent.needsInput",
            moduleID: "agents",
            priority: .agentNeedsInput,
            kind: .agent(sessionCount: 1, needsInputCount: 1, primaryProject: "perch_mac", statusLabel: "Needs input"),
            prefersPeek: false,
            timestamp: baseDate
        )
        machine.publish(agent, now: baseDate)
        XCTAssertEqual(machine.snapshot.presentation, .compact)

        let mediaPeek = IslandEvent(
            id: "media.change",
            moduleID: "media",
            priority: .nowPlaying,
            kind: .nowPlaying(title: "New Song", artist: "Artist", isPlaying: true),
            prefersPeek: true,
            peekDuration: 3.0,
            timestamp: baseDate.addingTimeInterval(1)
        )
        let effect = machine.publish(mediaPeek, now: baseDate.addingTimeInterval(1))
        XCTAssertEqual(machine.snapshot.activeEvent?.id, "agent.needsInput")
        XCTAssertEqual(machine.snapshot.presentation, .compact)
        XCTAssertNil(effect.triggerHaptic)
    }

    func testPeekExpiresAndLeavesZeroNextDeadline() {
        var machine = IslandStateMachine()

        let notice = IslandEvent(
            id: "device.airpods",
            moduleID: "devices",
            priority: .deviceOrPower,
            kind: .device(title: "AirPods Pro", detail: "Connected", symbolName: "airpodspro"),
            prefersPeek: true,
            peekDuration: 2.5,
            expiresAt: baseDate.addingTimeInterval(2.5),
            timestamp: baseDate
        )

        let startEffect = machine.publish(notice, now: baseDate)
        XCTAssertEqual(machine.snapshot.presentation, .peek)
        XCTAssertEqual(startEffect.nextDeadline, baseDate.addingTimeInterval(2.5))

        let endEffect = machine.purgeExpired(now: baseDate.addingTimeInterval(2.5))
        XCTAssertEqual(machine.snapshot.presentation, .compact)
        XCTAssertNil(machine.snapshot.activeEvent)
        XCTAssertNil(endEffect.nextDeadline)
    }

    func testHoverAndPinLifecycle() {
        var machine = IslandStateMachine()

        let expandEffect = machine.setHovering(true, now: baseDate)
        XCTAssertEqual(machine.snapshot.presentation, .expanded)
        XCTAssertEqual(expandEffect.triggerHaptic, .expand)

        // Pinning keeps it expanded after hover leaves.
        machine.setPinnedExpanded(true, now: baseDate.addingTimeInterval(1))
        machine.setHovering(false, now: baseDate.addingTimeInterval(2))
        XCTAssertEqual(machine.snapshot.presentation, .expanded)
        XCTAssertTrue(machine.snapshot.isPinnedExpanded)

        // Unpinning while not hovered collapses cleanly.
        machine.setPinnedExpanded(false, now: baseDate.addingTimeInterval(3))
        XCTAssertEqual(machine.snapshot.presentation, .compact)
    }

    func testMultipleSuppressionReasonsRequireAllClearedBeforeShowing() {
        var machine = IslandStateMachine()
        machine.setPinnedExpanded(true, now: baseDate)
        XCTAssertEqual(machine.snapshot.presentation, .expanded)

        machine.addSuppression(.userHidden, now: baseDate.addingTimeInterval(1))
        machine.addSuppression(.screenLocked, now: baseDate.addingTimeInterval(2))
        XCTAssertEqual(machine.snapshot.presentation, .hidden)

        // Unlocking screen while still user-hidden keeps island hidden.
        machine.removeSuppression(.screenLocked, now: baseDate.addingTimeInterval(3))
        XCTAssertEqual(machine.snapshot.presentation, .hidden)

        // Clearing userHidden restores compact (screen lock cleared pin state).
        machine.removeSuppression(.userHidden, now: baseDate.addingTimeInterval(4))
        XCTAssertEqual(machine.snapshot.presentation, .compact)
        XCTAssertFalse(machine.snapshot.isPinnedExpanded)
    }

    func testRevokeAllClearsModuleEventsAndActivePeek() {
        var machine = IslandStateMachine()
        let event = IslandEvent(
            id: "power.event",
            moduleID: "power",
            priority: .deviceOrPower,
            kind: .power(title: "Charging", detail: "90%", level: 0.9, isCharging: true),
            prefersPeek: true,
            peekDuration: 3.0,
            timestamp: baseDate
        )
        machine.publish(event, now: baseDate)
        XCTAssertEqual(machine.snapshot.presentation, .peek)

        machine.revokeAll(moduleID: "power", now: baseDate.addingTimeInterval(0.5))
        XCTAssertEqual(machine.snapshot.presentation, .compact)
        XCTAssertTrue(machine.snapshot.queuedEvents.isEmpty)
    }

    func testDropModeOutranksActiveEventsQueuesAgentInputAndRestoresAfterward() {
        var machine = IslandStateMachine()

        // Start in compact with Now Playing active.
        let music = IslandEvent(
            id: "media.nowPlaying",
            moduleID: "media",
            priority: .nowPlaying,
            kind: .nowPlaying(title: "Track A", artist: "Artist A", isPlaying: true),
            prefersPeek: false,
            timestamp: baseDate
        )
        machine.publish(music, now: baseDate)
        XCTAssertEqual(machine.snapshot.presentation, .compact)

        // Entering dropMode outranks everything.
        let enterDrop = machine.setDropMode(true, now: baseDate.addingTimeInterval(1))
        XCTAssertTrue(enterDrop.presentationChanged)
        XCTAssertEqual(machine.snapshot.presentation, .dropMode)
        XCTAssertTrue(machine.snapshot.isDropModeActive)

        // "Agent needs input" arrives mid-drag: queued, does NOT interrupt dropMode.
        let agent = IslandEvent(
            id: "agent.claude",
            moduleID: "agents",
            priority: .agentNeedsInput,
            kind: .agent(sessionCount: 1, needsInputCount: 1, primaryProject: "perch_mac", statusLabel: "Needs input"),
            prefersPeek: true,
            peekDuration: 4.0,
            timestamp: baseDate.addingTimeInterval(2)
        )
        let duringDrop = machine.publish(agent, now: baseDate.addingTimeInterval(2))
        XCTAssertEqual(machine.snapshot.presentation, .dropMode)
        XCTAssertNil(duringDrop.triggerHaptic)
        XCTAssertEqual(machine.snapshot.activeEvent?.id, "agent.claude")

        // Exiting dropMode immediately displays the queued agent-needs-input peek.
        let exitDrop = machine.setDropMode(false, now: baseDate.addingTimeInterval(3))
        XCTAssertTrue(exitDrop.presentationChanged)
        XCTAssertEqual(machine.snapshot.presentation, .peek)
        XCTAssertFalse(machine.snapshot.isDropModeActive)
        XCTAssertEqual(exitDrop.triggerHaptic, .peek)
        XCTAssertEqual(machine.snapshot.activeEvent?.id, "agent.claude")
    }

    func testDropModeRestoresPreviousExpandedOrCompactStateAndRespectsHardSuppressions() {
        var machine = IslandStateMachine()

        // Pinned expanded -> dropMode -> exit restores expanded.
        machine.setPinnedExpanded(true, now: baseDate)
        XCTAssertEqual(machine.snapshot.presentation, .expanded)

        machine.setDropMode(true, now: baseDate.addingTimeInterval(1))
        XCTAssertEqual(machine.snapshot.presentation, .dropMode)

        machine.setDropMode(false, now: baseDate.addingTimeInterval(2))
        XCTAssertEqual(machine.snapshot.presentation, .expanded)

        // Screen lock cancels dropMode immediately and hides island.
        machine.setDropMode(true, now: baseDate.addingTimeInterval(3))
        XCTAssertEqual(machine.snapshot.presentation, .dropMode)

        machine.addSuppression(.screenLocked, now: baseDate.addingTimeInterval(4))
        XCTAssertEqual(machine.snapshot.presentation, .hidden)
        XCTAssertFalse(machine.snapshot.isDropModeActive)

        // Cannot enter dropMode while screen is locked or user-hidden.
        machine.setDropMode(true, now: baseDate.addingTimeInterval(5))
        XCTAssertEqual(machine.snapshot.presentation, .hidden)
    }
}
