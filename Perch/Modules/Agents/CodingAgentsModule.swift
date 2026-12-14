import Foundation
import OSLog

/// Coding Agent Activity `IslandModule` powered by a loopback-only (`127.0.0.1`)
/// token-authenticated listener (`AgentHookServer`) and deterministic multi-session tracker.
@MainActor
final class CodingAgentsModule: IslandModule {
    static let moduleID = "module.agents"
    static let eventID = "module.agents.active"

    let id: String = CodingAgentsModule.moduleID
    let displayName: String = "Coding Agents"

    private let server: AgentHookServer
    private var tracker = AgentSessionTracker()
    private let onSessionsChanged: @MainActor ([AgentSession]) -> Void
    private let onHealthChanged: @MainActor (AgentListenerHealth) -> Void

    private var publishAction: (@MainActor (ModuleAction) -> Void)?
    private var expiryWorkItem: DispatchWorkItem?
    private var isStarted: Bool = false

    init(
        server: AgentHookServer = AgentHookServer(),
        onSessionsChanged: @escaping @MainActor ([AgentSession]) -> Void,
        onHealthChanged: @escaping @MainActor (AgentListenerHealth) -> Void
    ) {
        self.server = server
        self.onSessionsChanged = onSessionsChanged
        self.onHealthChanged = onHealthChanged
    }

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
        guard !isStarted else { return }
        isStarted = true
        self.publishAction = publish

        // Keep helper script up to date on disk so installed Claude/Codex hooks always work.
        try? AgentHookConfigManager.ensureHookScriptInstalled()

        server.start(
            onEvent: { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleEvent(event)
                }
            },
            onHealthChanged: { [weak self] health in
                Task { @MainActor [weak self] in
                    self?.onHealthChanged(health)
                }
            }
        )
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        cancelExpiryWork()
        server.stop()
        tracker.reset()
        publishAction = nil

        onSessionsChanged([])
        onHealthChanged(.stopped)
    }

    func dismissSession(id: String) {
        guard isStarted else { return }
        let now = Date()
        let result = tracker.dismiss(sessionID: id, now: now)
        applyTrackerResult(result, now: now)
    }

    func handleEvent(_ event: AgentHookEvent, now: Date = Date()) {
        guard isStarted else { return }
        let result = tracker.apply(event, now: now)
        applyTrackerResult(result, now: now)
    }

    private func applyTrackerResult(_ result: AgentSessionTracker.UpdateResult, now: Date) {
        onSessionsChanged(result.sessions)
        scheduleNextExpiry(result.nextDeadline, now: now)

        guard let primary = result.sessions.first else {
            publishAction?(.revoke(eventID: Self.eventID))
            return
        }

        let needsInputCount = result.sessions.filter { $0.status == .needsInput }.count
        let priority: EventPriority = needsInputCount > 0 ? .agentNeedsInput : .agentActivity
        let prefersPeek = result.enteredNeedsInput || (needsInputCount == 0 && result.enteredDone)
        let peekDuration: TimeInterval = needsInputCount > 0 ? 4.0 : 2.8

        let event = IslandEvent(
            id: Self.eventID,
            moduleID: Self.moduleID,
            priority: priority,
            kind: .agent(
                sessionCount: result.sessions.count,
                needsInputCount: needsInputCount,
                primaryProject: primary.projectName,
                statusLabel: primary.status.label
            ),
            prefersPeek: prefersPeek,
            peekDuration: peekDuration,
            expiresAt: nil,
            timestamp: now
        )
        publishAction?(.publish(event))
    }

    private func scheduleNextExpiry(_ deadline: Date?, now: Date) {
        cancelExpiryWork()
        guard let deadline else { return }

        let delay = max(0.5, deadline.timeIntervalSince(now))
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isStarted else { return }
            let now = Date()
            let result = self.tracker.pruneExpired(now: now)
            self.applyTrackerResult(result, now: now)
        }
        expiryWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelExpiryWork() {
        expiryWorkItem?.cancel()
        expiryWorkItem = nil
    }
}
