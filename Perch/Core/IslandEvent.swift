import Foundation

/// Event priority tiers enforced by `IslandStateMachine`.
/// Priority order: agent needs input > device/charging events > now playing > idle.
enum EventPriority: Int, Comparable, Sendable, CaseIterable {
    case idle = 0
    case agentActivity = 5
    case nowPlaying = 10
    case deviceOrPower = 20
    case agentNeedsInput = 30
    case userAction = 40

    static func < (lhs: EventPriority, rhs: EventPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Typed event payloads rendered by the island surface.
enum IslandEventKind: Equatable, Sendable {
    case idle
    case nowPlaying(title: String, artist: String, isPlaying: Bool)
    case power(title: String, detail: String, level: Double?, isCharging: Bool)
    case device(title: String, detail: String, symbolName: String)
    case agent(sessionCount: Int, needsInputCount: Int, primaryProject: String, statusLabel: String)
    case systemNotice(title: String, detail: String, symbolName: String)
    case dropNotice(title: String, detail: String, symbolName: String, isError: Bool)
    case timer(label: String, endsAt: Date?, isPaused: Bool, pausedRemaining: TimeInterval)

    var primaryLabel: String {
        switch self {
        case .idle:
            return "All quiet"
        case let .nowPlaying(title, _, _):
            return title
        case let .power(title, _, _, _):
            return title
        case let .device(title, _, _):
            return title
        case let .agent(_, _, primaryProject, _):
            return primaryProject
        case let .systemNotice(title, _, _):
            return title
        case let .dropNotice(title, _, _, _):
            return title
        case let .timer(label, _, _, _):
            return label
        }
    }

    var secondaryLabel: String? {
        switch self {
        case .idle:
            return nil
        case let .nowPlaying(_, artist, _):
            return artist.isEmpty ? nil : artist
        case let .power(_, detail, _, _):
            return detail.isEmpty ? nil : detail
        case let .device(_, detail, _):
            return detail.isEmpty ? nil : detail
        case let .agent(sessionCount, needsInputCount, _, statusLabel):
            if needsInputCount > 0 {
                return needsInputCount == 1 ? "Needs input" : "\(needsInputCount) need input"
            }
            return sessionCount > 1 ? "\(statusLabel) · \(sessionCount) sessions" : statusLabel
        case let .systemNotice(_, detail, _):
            return detail.isEmpty ? nil : detail
        case let .dropNotice(_, detail, _, _):
            return detail.isEmpty ? nil : detail
        case let .timer(_, _, isPaused, pausedRemaining):
            return isPaused ? "Paused · \(IslandTimerFormatter.format(pausedRemaining))" : "Timer"
        }
    }

    var symbolName: String {
        switch self {
        case .idle:
            return "bird"
        case let .nowPlaying(_, _, isPlaying):
            return isPlaying ? "waveform" : "pause.fill"
        case let .power(_, _, _, isCharging):
            return isCharging ? "bolt.fill" : "battery.50"
        case let .device(_, _, symbolName):
            return symbolName
        case let .agent(_, needsInputCount, _, _):
            return needsInputCount > 0 ? "exclamationmark.bubble.fill" : "terminal.fill"
        case let .systemNotice(_, _, symbolName):
            return symbolName
        case let .dropNotice(_, _, symbolName, _):
            return symbolName
        case let .timer(_, _, isPaused, _):
            return isPaused ? "pause.circle.fill" : "timer"
        }
    }
}

/// A single prioritized item published by a module into the island state machine.
struct IslandEvent: Identifiable, Equatable, Sendable {
    let id: String
    let moduleID: String
    let priority: EventPriority
    let kind: IslandEventKind
    let prefersPeek: Bool
    let peekDuration: TimeInterval
    let expiresAt: Date?
    let timestamp: Date

    init(
        id: String,
        moduleID: String,
        priority: EventPriority,
        kind: IslandEventKind,
        prefersPeek: Bool = false,
        peekDuration: TimeInterval = 3.0,
        expiresAt: Date? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.moduleID = moduleID
        self.priority = priority
        self.kind = kind
        self.prefersPeek = prefersPeek
        self.peekDuration = max(0.5, peekDuration)
        self.expiresAt = expiresAt
        self.timestamp = timestamp
    }

    func isExpired(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= now
    }
}
