import Foundation
import OSLog

/// Commands delivered from `AppIntent.perform()` into the running `AppCoordinator`.
enum ShortcutsCommand: Equatable, Sendable {
    case startTimer(label: String, duration: TimeInterval)
    case stopTimer
    case showMessage(ShortcutsMessageRequest)
}

/// Process-local main-actor bridge connecting `AppIntents` (`PerchAppIntents.swift`) to `ShortcutsController`.
/// If macOS launches Perch specifically to run a Shortcut before `AppCoordinator.start()` finishes,
/// commands queue cleanly and drain immediately when the handler attaches.
@MainActor
final class ShortcutsActionBridge {
    static let shared = ShortcutsActionBridge()

    private var handler: (@MainActor (ShortcutsCommand) -> Bool)?
    private var pendingCommands: [ShortcutsCommand] = []

    init() {}

    func attach(handler: @escaping @MainActor (ShortcutsCommand) -> Bool) {
        self.handler = handler
        guard !pendingCommands.isEmpty else { return }
        let queued = pendingCommands
        pendingCommands.removeAll()
        for command in queued {
            _ = handler(command)
        }
    }

    func detach() {
        handler = nil
        pendingCommands.removeAll()
    }

    /// Executes `command` immediately if attached, or queues it until `AppCoordinator` finishes startup.
    /// Returns whether the command took immediate effect (used e.g. by `StopIslandTimerIntent`).
    @discardableResult
    func dispatch(_ command: ShortcutsCommand) -> Bool {
        if let handler {
            return handler(command)
        }
        if pendingCommands.count >= 8 {
            pendingCommands.removeFirst()
        }
        pendingCommands.append(command)
        return true
    }
}

/// Event-driven owner of Shortcuts-triggered countdown timers and island messages.
/// Zero idle timers or polling; schedules at most one one-shot `DispatchWorkItem` at `timer.endsAt`.
@MainActor
final class ShortcutsController {
    static let moduleID = "shortcuts"
    static let timerEventID = "shortcuts.timer"
    static let timerDoneEventID = "shortcuts.timer.done"
    static let messageEventID = "shortcuts.message"

    private let onPublishAction: @MainActor (ModuleAction) -> Void
    private let onTimerStateChanged: @MainActor (IslandTimerState?) -> Void

    private(set) var timerState: IslandTimerState?
    private var completionWorkItem: DispatchWorkItem?
    private var finishedCleanupWorkItem: DispatchWorkItem?

    init(
        onPublishAction: @escaping @MainActor (ModuleAction) -> Void,
        onTimerStateChanged: @escaping @MainActor (IslandTimerState?) -> Void
    ) {
        self.onPublishAction = onPublishAction
        self.onTimerStateChanged = onTimerStateChanged
    }

    @discardableResult
    func handle(_ command: ShortcutsCommand, now: Date = Date()) -> Bool {
        switch command {
        case let .startTimer(label, duration):
            startTimer(label: label, duration: duration, now: now)
            return true
        case .stopTimer:
            return stopTimer()
        case let .showMessage(request):
            showMessage(request, now: now)
            return true
        }
    }

    func startTimer(label: String, duration: TimeInterval, now: Date = Date()) {
        cancelScheduledWork()
        onPublishAction(.revoke(eventID: Self.timerDoneEventID))

        let state = IslandTimerState(label: label, duration: duration, now: now)
        timerState = state
        onTimerStateChanged(state)

        publishTimerEvent(for: state, prefersPeek: true, now: now)
        scheduleCompletion(for: state, now: now)

        PerchLog.shortcuts.info("Started Shortcuts timer (\(Int(state.totalDuration), privacy: .public)s)")
    }

    func togglePauseResume(now: Date = Date()) {
        guard var state = timerState else { return }
        if state.isRunning {
            state.pause(at: now)
            cancelCompletionWork()
        } else if state.isPaused {
            state.resume(at: now)
            scheduleCompletion(for: state, now: now)
        } else {
            return
        }

        timerState = state
        onTimerStateChanged(state)
        if state.isFinished {
            handleTimerCompleted(now: now)
        } else {
            publishTimerEvent(for: state, prefersPeek: false, now: now)
        }
    }

    func addOneMinute(now: Date = Date()) {
        guard var state = timerState else { return }
        cancelFinishedCleanupWork()
        onPublishAction(.revoke(eventID: Self.timerDoneEventID))

        state.addTime(60, at: now)
        timerState = state
        onTimerStateChanged(state)
        publishTimerEvent(for: state, prefersPeek: false, now: now)
        if state.isRunning {
            scheduleCompletion(for: state, now: now)
        }
    }

    @discardableResult
    func stopTimer() -> Bool {
        let hadTimer = (timerState != nil)
        cancelScheduledWork()
        timerState = nil
        onTimerStateChanged(nil)
        onPublishAction(.revoke(eventID: Self.timerEventID))
        onPublishAction(.revoke(eventID: Self.timerDoneEventID))
        if hadTimer {
            PerchLog.shortcuts.info("Stopped active Shortcuts timer")
        }
        return hadTimer
    }

    func showMessage(_ request: ShortcutsMessageRequest, now: Date = Date()) {
        let event = IslandEvent(
            id: Self.messageEventID,
            moduleID: Self.moduleID,
            priority: .userAction,
            kind: .systemNotice(
                title: request.title,
                detail: request.detail,
                symbolName: request.symbolName
            ),
            prefersPeek: true,
            peekDuration: request.duration,
            expiresAt: now.addingTimeInterval(request.duration),
            timestamp: now
        )
        onPublishAction(.publish(event))
        PerchLog.shortcuts.info("Published Shortcuts island message (duration=\(Int(request.duration), privacy: .public)s)")
    }

    func teardown() {
        cancelScheduledWork()
        timerState = nil
        onTimerStateChanged(nil)
    }

    // MARK: - Internal Scheduling

    private func publishTimerEvent(for state: IslandTimerState, prefersPeek: Bool, now: Date) {
        let event = IslandEvent(
            id: Self.timerEventID,
            moduleID: Self.moduleID,
            priority: .deviceOrPower,
            kind: .timer(
                label: state.label,
                endsAt: state.endsAt,
                isPaused: state.isPaused,
                pausedRemaining: state.remaining(at: now)
            ),
            prefersPeek: prefersPeek,
            peekDuration: 2.5,
            expiresAt: nil,
            timestamp: now
        )
        onPublishAction(.publish(event))
    }

    private func scheduleCompletion(for state: IslandTimerState, now: Date) {
        cancelCompletionWork()
        guard let endsAt = state.endsAt else { return }

        let delay = max(0.05, endsAt.timeIntervalSince(now))
        let work = DispatchWorkItem { [weak self] in
            self?.handleTimerCompleted(now: Date())
        }
        completionWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func handleTimerCompleted(now: Date = Date()) {
        completionWorkItem = nil
        guard var state = timerState else { return }
        _ = state.markFinishedIfElapsed(at: now)
        if !state.isFinished {
            // Clock jitter guard: reschedule if called slightly early.
            scheduleCompletion(for: state, now: now)
            return
        }

        timerState = state
        onTimerStateChanged(state)
        onPublishAction(.revoke(eventID: Self.timerEventID))

        let doneDuration: TimeInterval = 6.0
        let doneEvent = IslandEvent(
            id: Self.timerDoneEventID,
            moduleID: Self.moduleID,
            priority: .userAction,
            kind: .systemNotice(
                title: "Timer Done",
                detail: state.label,
                symbolName: "timer"
            ),
            prefersPeek: true,
            peekDuration: doneDuration,
            expiresAt: now.addingTimeInterval(doneDuration),
            timestamp: now
        )
        onPublishAction(.publish(doneEvent))
        PerchLog.shortcuts.info("Shortcuts timer finished")

        cancelFinishedCleanupWork()
        let cleanup = DispatchWorkItem { [weak self] in
            guard let self, self.timerState?.isFinished == true else { return }
            self.timerState = nil
            self.onTimerStateChanged(nil)
            self.finishedCleanupWorkItem = nil
        }
        finishedCleanupWorkItem = cleanup
        DispatchQueue.main.asyncAfter(deadline: .now() + doneDuration, execute: cleanup)
    }

    private func cancelCompletionWork() {
        completionWorkItem?.cancel()
        completionWorkItem = nil
    }

    private func cancelFinishedCleanupWork() {
        finishedCleanupWorkItem?.cancel()
        finishedCleanupWorkItem = nil
    }

    private func cancelScheduledWork() {
        cancelCompletionWork()
        cancelFinishedCleanupWork()
    }
}
