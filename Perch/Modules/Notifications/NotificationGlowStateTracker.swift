import Foundation

/// Pure, deterministic state tracker for active notification glows and lingering unread embers.
/// Keeps zero timers internally — callers schedule a single one-shot deadline from `nextDeadline(after:)`.
struct NotificationGlowStateTracker: Sendable {
    static let maxTrackedApps = 6
    static let defaultLingerMaxDuration: TimeInterval = 30 * 60 // 30 minutes safety cap

    private(set) var items: [ActiveNotificationGlow] = []
    private(set) var phase: NotificationGlowPhase = .lingering
    private(set) var pulseToken: UUID = UUID()

    init() {}

    /// Records a newly detected (or preview) notification from an application.
    /// Returns the next one-shot deadline to schedule (or `nil` if empty).
    @discardableResult
    mutating func recordNotification(
        bundleIdentifier: String,
        appName: String,
        color: GlowRGBColor,
        isPreview: Bool = false,
        now: Date,
        pulseDuration: TimeInterval,
        keepUntilOpened: Bool,
        lingerMaxDuration: TimeInterval = NotificationGlowStateTracker.defaultLingerMaxDuration
    ) -> Date? {
        advance(now: now)

        let clampedPulse = max(1.0, min(pulseDuration, 30.0))
        let pulseEndsAt = now.addingTimeInterval(clampedPulse)
        let shouldLinger = keepUntilOpened && !isPreview
        let expiresAt = shouldLinger
            ? max(pulseEndsAt, now.addingTimeInterval(max(clampedPulse, lingerMaxDuration)))
            : pulseEndsAt

        let key = bundleIdentifier.lowercased()
        let existingCount: Int
        if let idx = items.firstIndex(where: { $0.bundleIdentifier.lowercased() == key }) {
            let existing = items.remove(at: idx)
            existingCount = isPreview ? 1 : (existing.isPreview ? 1 : existing.count + 1)
        } else {
            existingCount = 1
        }

        let item = ActiveNotificationGlow(
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            color: color,
            count: existingCount,
            receivedAt: now,
            pulseEndsAt: pulseEndsAt,
            expiresAt: expiresAt,
            isPreview: isPreview
        )
        items.insert(item, at: 0)
        if items.count > Self.maxTrackedApps {
            items.removeLast(items.count - Self.maxTrackedApps)
        }

        phase = .pulsing
        pulseToken = UUID()
        return nextDeadline(after: now)
    }

    /// Clears any active/lingering glow for a specific app (e.g., when the user switches to that app).
    /// Returns `true` if the active list changed.
    @discardableResult
    mutating func clearApp(bundleIdentifier: String, now: Date) -> Bool {
        let before = items
        let beforePhase = phase
        let key = bundleIdentifier.lowercased()
        items.removeAll { $0.bundleIdentifier.lowercased() == key }
        _ = advance(now: now)
        return items != before || phase != beforePhase
    }

    /// Clears all active and lingering notification glows.
    @discardableResult
    mutating func clearAll() -> Bool {
        guard !items.isEmpty else { return false }
        items.removeAll()
        phase = .lingering
        return true
    }

    /// Updates active color for an app if the user changes its custom color live in Settings.
    @discardableResult
    mutating func updateColor(forBundleIdentifier bundleIdentifier: String, color: GlowRGBColor) -> Bool {
        let key = bundleIdentifier.lowercased()
        guard let idx = items.firstIndex(where: { $0.bundleIdentifier.lowercased() == key }) else {
            return false
        }
        let existing = items[idx]
        guard existing.color != color else { return false }
        items[idx] = ActiveNotificationGlow(
            bundleIdentifier: existing.bundleIdentifier,
            appName: existing.appName,
            color: color,
            count: existing.count,
            receivedAt: existing.receivedAt,
            pulseEndsAt: existing.pulseEndsAt,
            expiresAt: existing.expiresAt,
            isPreview: existing.isPreview
        )
        return true
    }

    /// Drops expired entries and settles `.pulsing` into static `.lingering` once all pulse windows elapse.
    @discardableResult
    mutating func advance(now: Date) -> Bool {
        let beforeItems = items
        let beforePhase = phase

        items.removeAll { $0.expiresAt <= now }
        if items.isEmpty {
            phase = .lingering
        } else {
            phase = items.contains(where: { $0.pulseEndsAt > now }) ? .pulsing : .lingering
        }

        return items != beforeItems || phase != beforePhase
    }

    /// Earliest future timestamp where either a pulse settles into static linger or an entry expires.
    /// Returns `nil` when steady-state idle (zero wake-ups required).
    func nextDeadline(after now: Date) -> Date? {
        var earliest: Date?
        for item in items {
            if item.pulseEndsAt > now {
                earliest = minDate(earliest, item.pulseEndsAt)
            }
            if item.expiresAt > now {
                earliest = minDate(earliest, item.expiresAt)
            }
        }
        return earliest
    }

    func viewState(
        style: NotificationGlowStyle,
        intensity: NotificationGlowIntensity
    ) -> NotificationGlowViewState? {
        guard !items.isEmpty else { return nil }
        return NotificationGlowViewState(
            activeItems: items,
            phase: phase,
            style: style,
            intensity: intensity,
            pulseToken: pulseToken
        )
    }

    private func minDate(_ lhs: Date?, _ rhs: Date) -> Date {
        if let lhs {
            return min(lhs, rhs)
        }
        return rhs
    }
}
