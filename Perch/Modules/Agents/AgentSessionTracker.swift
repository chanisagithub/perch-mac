import Foundation

/// Pure multi-session coding agent tracker with deterministic one-shot expiry deadlines.
struct AgentSessionTracker: Sendable {
    struct UpdateResult: Equatable, Sendable {
        let sessions: [AgentSession]
        let enteredNeedsInput: Bool
        let enteredDone: Bool
        let nextDeadline: Date?
    }

    /// Completed `.done` sessions stay visible for 3 minutes before auto-clearing.
    let doneRetention: TimeInterval
    /// Stale `.working` / `.needsInput` sessions auto-clear after 45 minutes if a terminal exits abruptly.
    let staleRetention: TimeInterval

    private var sessionsByID: [String: AgentSession] = [:]

    init(doneRetention: TimeInterval = 180, staleRetention: TimeInterval = 2700) {
        self.doneRetention = doneRetention
        self.staleRetention = staleRetention
    }

    var sortedSessions: [AgentSession] {
        sessionsByID.values.sorted { lhs, rhs in
            if lhs.status != rhs.status {
                return lhs.status > rhs.status
            }
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id < rhs.id
        }
    }

    @discardableResult
    mutating func apply(_ event: AgentHookEvent, now: Date) -> UpdateResult {
        pruneExpiredInternal(now: now)

        let key = "\(event.agent.rawValue):\(event.sessionID)"
        let previous = sessionsByID[key]

        var enteredNeedsInput = false
        var enteredDone = false

        switch event.transition {
        case .ended:
            sessionsByID.removeValue(forKey: key)

        case .working:
            let project = resolveProjectName(incoming: event.projectName, previous: previous?.projectName)
            sessionsByID[key] = AgentSession(
                id: key,
                agent: event.agent,
                projectName: project,
                status: .working,
                updatedAt: now
            )

        case .needsInput:
            let project = resolveProjectName(incoming: event.projectName, previous: previous?.projectName)
            enteredNeedsInput = previous?.status != .needsInput
            sessionsByID[key] = AgentSession(
                id: key,
                agent: event.agent,
                projectName: project,
                status: .needsInput,
                updatedAt: now
            )

        case .done:
            let project = resolveProjectName(incoming: event.projectName, previous: previous?.projectName)
            enteredDone = previous?.status == .working || previous?.status == .needsInput
            sessionsByID[key] = AgentSession(
                id: key,
                agent: event.agent,
                projectName: project,
                status: .done,
                updatedAt: now
            )
        }

        return UpdateResult(
            sessions: sortedSessions,
            enteredNeedsInput: enteredNeedsInput,
            enteredDone: enteredDone,
            nextDeadline: nextDeadline(after: now)
        )
    }

    @discardableResult
    mutating func dismiss(sessionID: String, now: Date) -> UpdateResult {
        sessionsByID.removeValue(forKey: sessionID)
        pruneExpiredInternal(now: now)
        return UpdateResult(
            sessions: sortedSessions,
            enteredNeedsInput: false,
            enteredDone: false,
            nextDeadline: nextDeadline(after: now)
        )
    }

    @discardableResult
    mutating func pruneExpired(now: Date) -> UpdateResult {
        pruneExpiredInternal(now: now)
        return UpdateResult(
            sessions: sortedSessions,
            enteredNeedsInput: false,
            enteredDone: false,
            nextDeadline: nextDeadline(after: now)
        )
    }

    mutating func reset() {
        sessionsByID.removeAll()
    }

    func nextDeadline(after now: Date) -> Date? {
        var earliest: Date?
        for session in sessionsByID.values {
            let expiry = expiryDate(for: session)
            guard expiry > now else { continue }
            if let current = earliest {
                if expiry < current { earliest = expiry }
            } else {
                earliest = expiry
            }
        }
        return earliest
    }

    private mutating func pruneExpiredInternal(now: Date) {
        sessionsByID = sessionsByID.filter { expiryDate(for: $0.value) > now }
    }

    private func expiryDate(for session: AgentSession) -> Date {
        let ttl = (session.status == .done) ? doneRetention : staleRetention
        return session.updatedAt.addingTimeInterval(ttl)
    }

    private func resolveProjectName(incoming: String, previous: String?) -> String {
        if incoming != "Session" {
            return incoming
        }
        return previous ?? incoming
    }
}
