import Foundation

/// Supported coding agent integrations.
enum CodingAgentKind: String, Codable, Sendable, CaseIterable {
    case claudeCode = "claude"
    case codex = "codex"

    var displayName: String {
        switch self {
        case .claudeCode:
            return "Claude"
        case .codex:
            return "Codex"
        }
    }
}

/// Session activity status ordered by urgency.
enum AgentSessionStatus: Int, Comparable, Codable, Sendable {
    case done = 0
    case working = 1
    case needsInput = 2

    static func < (lhs: AgentSessionStatus, rhs: AgentSessionStatus) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var label: String {
        switch self {
        case .working:
            return "Working"
        case .needsInput:
            return "Needs input"
        case .done:
            return "Done"
        }
    }
}

/// Sanitized transition derived from a coding agent hook payload.
enum AgentSessionTransition: Equatable, Sendable {
    case working
    case needsInput
    case done
    case ended
}

/// Privacy-safe hook event: contains ONLY agent kind, opaque session ID,
/// project folder basename, and lifecycle transition — never prompts or code.
struct AgentHookEvent: Equatable, Sendable {
    let agent: CodingAgentKind
    let sessionID: String
    let projectName: String
    let transition: AgentSessionTransition
}

/// Active tracked coding agent session displayed in the island.
struct AgentSession: Identifiable, Equatable, Sendable {
    let id: String
    let agent: CodingAgentKind
    let projectName: String
    let status: AgentSessionStatus
    let updatedAt: Date
}

/// Health status of the loopback hook listener.
enum AgentListenerHealth: Equatable, Sendable {
    case stopped
    case listening(port: UInt16)
    case failed(String)

    var label: String {
        switch self {
        case .stopped:
            return "Stopped"
        case let .listening(port):
            return "Listening on 127.0.0.1:\(port)"
        case let .failed(reason):
            return "Error: \(reason)"
        }
    }
}
