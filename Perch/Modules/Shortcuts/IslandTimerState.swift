import Foundation

/// Pure formatting helpers for countdown timers displayed in compact, peek, and expanded island surfaces.
enum IslandTimerFormatter {
    static func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func spokenDuration(_ seconds: TimeInterval) -> String {
        let total = max(1, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60

        var parts: [String] = []
        if hours > 0 { parts.append(hours == 1 ? "1 hour" : "\(hours) hours") }
        if minutes > 0 { parts.append(minutes == 1 ? "1 minute" : "\(minutes) minutes") }
        if secs > 0 || parts.isEmpty { parts.append(secs == 1 ? "1 second" : "\(secs) seconds") }
        return parts.joined(separator: " ")
    }
}

/// Pure, deterministic countdown timer model for Shortcuts and island controls.
/// Uses zero background timers — completion is scheduled with a single one-shot deadline at `endsAt`.
struct IslandTimerState: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case running(startedAt: Date, endsAt: Date)
        case paused(remaining: TimeInterval)
        case finished(completedAt: Date)
    }

    static let minDurationSeconds: TimeInterval = 1
    static let maxDurationSeconds: TimeInterval = 24 * 3600

    let id: UUID
    let label: String
    private(set) var totalDuration: TimeInterval
    private(set) var phase: Phase

    init(
        id: UUID = UUID(),
        label: String,
        duration: TimeInterval,
        now: Date = Date()
    ) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let clamped = Self.clampDuration(duration)
        self.id = id
        self.label = trimmed.isEmpty ? "Timer" : String(trimmed.prefix(48))
        self.totalDuration = clamped
        self.phase = .running(startedAt: now, endsAt: now.addingTimeInterval(clamped))
    }

    static func clampDuration(_ seconds: TimeInterval) -> TimeInterval {
        min(max(seconds, minDurationSeconds), maxDurationSeconds)
    }

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    var isPaused: Bool {
        if case .paused = phase { return true }
        return false
    }

    var isFinished: Bool {
        if case .finished = phase { return true }
        return false
    }

    var endsAt: Date? {
        if case let .running(_, endsAt) = phase { return endsAt }
        return nil
    }

    var startedAt: Date? {
        if case let .running(startedAt, _) = phase { return startedAt }
        return nil
    }

    func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case let .running(_, endsAt):
            return max(0, endsAt.timeIntervalSince(now))
        case let .paused(remaining):
            return max(0, remaining)
        case .finished:
            return 0
        }
    }

    /// Fraction completed in `0.0...1.0`.
    func progress(at now: Date) -> Double {
        guard totalDuration > 0 else { return 1.0 }
        let rem = remaining(at: now)
        return min(max(1.0 - (rem / totalDuration), 0.0), 1.0)
    }

    mutating func pause(at now: Date) {
        guard case let .running(_, endsAt) = phase else { return }
        let rem = max(0, endsAt.timeIntervalSince(now))
        if rem <= 0 {
            phase = .finished(completedAt: now)
        } else {
            phase = .paused(remaining: rem)
        }
    }

    mutating func resume(at now: Date) {
        guard case let .paused(remaining) = phase else { return }
        guard remaining > 0 else {
            phase = .finished(completedAt: now)
            return
        }
        let syntheticStart = now.addingTimeInterval(-(max(0, totalDuration - remaining)))
        phase = .running(startedAt: syntheticStart, endsAt: now.addingTimeInterval(remaining))
    }

    mutating func addTime(_ delta: TimeInterval, at now: Date) {
        guard delta > 0 else { return }
        switch phase {
        case let .running(startedAt, endsAt):
            let currentRemaining = max(0, endsAt.timeIntervalSince(now))
            let newRemaining = Self.clampDuration(currentRemaining + delta)
            totalDuration = min(Self.maxDurationSeconds, max(totalDuration + delta, newRemaining))
            phase = .running(startedAt: startedAt, endsAt: now.addingTimeInterval(newRemaining))
        case let .paused(remaining):
            let newRemaining = Self.clampDuration(remaining + delta)
            totalDuration = min(Self.maxDurationSeconds, max(totalDuration + delta, newRemaining))
            phase = .paused(remaining: newRemaining)
        case .finished:
            let clamped = Self.clampDuration(delta)
            totalDuration = clamped
            phase = .running(startedAt: now, endsAt: now.addingTimeInterval(clamped))
        }
    }

    mutating func markFinishedIfElapsed(at now: Date) -> Bool {
        guard case let .running(_, endsAt) = phase, endsAt <= now else {
            return false
        }
        phase = .finished(completedAt: now)
        return true
    }
}

/// Validated message request delivered by `ShowIslandMessageIntent`.
struct ShortcutsMessageRequest: Equatable, Sendable {
    static let minDurationSeconds: TimeInterval = 1.0
    static let maxDurationSeconds: TimeInterval = 30.0

    let title: String
    let detail: String
    let symbolName: String
    let duration: TimeInterval

    init(title: String, detail: String = "", symbolName: String = "sparkles", duration: TimeInterval = 4.0) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDetail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = cleanTitle.isEmpty ? "Perch" : String(cleanTitle.prefix(80))
        self.detail = String(cleanDetail.prefix(120))
        self.symbolName = symbolName.isEmpty ? "sparkles" : symbolName
        self.duration = min(max(duration, Self.minDurationSeconds), Self.maxDurationSeconds)
    }
}
