import Foundation

/// Visual presentation states for the island surface.
enum IslandPresentationState: String, Equatable, Sendable {
    case hidden
    case compact
    case peek
    case expanded
}

/// Reasons that suppress the island into `.hidden`.
enum IslandSuppressionReason: String, Hashable, Sendable {
    case userHidden
    case systemAsleep
    case screenLocked
    case fullScreenNotchless
    case noScreen
}

/// Immutable snapshot consumed by the UI and window controller.
struct IslandStateSnapshot: Equatable, Sendable {
    let presentation: IslandPresentationState
    let activeEvent: IslandEvent?
    let queuedEvents: [IslandEvent]
    let isHovering: Bool
    let isPinnedExpanded: Bool
    let suppressionReasons: Set<IslandSuppressionReason>

    var isSuppressed: Bool { !suppressionReasons.isEmpty }
    var activePriority: EventPriority { activeEvent?.priority ?? .idle }
}

/// Side effects requested after a state machine transition.
struct IslandTransitionEffect: Equatable, Sendable {
    var presentationChanged: Bool = false
    var activeEventChanged: Bool = false
    var triggerHaptic: HapticKind? = nil
    var nextDeadline: Date? = nil

    enum HapticKind: Equatable, Sendable {
        case expand
        case peek
    }
}

/// Pure, deterministic state machine with an internal priority queue.
/// Kept completely free of AppKit/SwiftUI dependencies for fast, deterministic unit testing.
struct IslandStateMachine: Sendable {
    private(set) var presentation: IslandPresentationState = .compact
    private(set) var isHovering: Bool = false
    private(set) var isPinnedExpanded: Bool = false
    private(set) var suppressionReasons: Set<IslandSuppressionReason> = []

    private var eventsByID: [String: IslandEvent] = [:]
    private var peekingEventID: String?
    private var peekUntil: Date?

    init() {}

    var snapshot: IslandStateSnapshot {
        let sorted = sortedEvents()
        return IslandStateSnapshot(
            presentation: presentation,
            activeEvent: sorted.first,
            queuedEvents: sorted,
            isHovering: isHovering,
            isPinnedExpanded: isPinnedExpanded,
            suppressionReasons: suppressionReasons
        )
    }

    /// Earliest future timestamp at which a peek or transient event expires.
    /// Returns `nil` when steady-state (zero wake-ups required).
    func nextDeadline(after now: Date) -> Date? {
        var earliest: Date?
        if presentation == .peek, let peekUntil, peekUntil > now {
            earliest = peekUntil
        }
        for event in eventsByID.values {
            guard let expiresAt = event.expiresAt, expiresAt > now else { continue }
            if let current = earliest {
                if expiresAt < current { earliest = expiresAt }
            } else {
                earliest = expiresAt
            }
        }
        return earliest
    }

    @discardableResult
    mutating func publish(_ event: IslandEvent, now: Date) -> IslandTransitionEffect {
        let previousPresentation = presentation
        let previousActive = sortedEvents().first

        purgeExpiredInternal(now: now)

        guard !event.isExpired(at: now) else {
            return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: nil, now: now)
        }

        eventsByID[event.id] = event
        let newActive = sortedEvents().first
        var haptic: IslandTransitionEffect.HapticKind?

        if !suppressionReasons.isEmpty {
            presentation = .hidden
            clearPeek()
        } else if presentation == .expanded {
            // Do not fight the user while expanded; priority queue still updates underneath.
            clearPeek()
        } else if event.prefersPeek, newActive?.id == event.id {
            let shouldTriggerPeek: Bool
            if let previousActive {
                shouldTriggerPeek = event.priority >= previousActive.priority
            } else {
                shouldTriggerPeek = true
            }

            if shouldTriggerPeek {
                let isFreshPeek = (previousPresentation != .peek) || (previousActive?.id != event.id)
                presentation = .peek
                peekingEventID = event.id
                let desiredEnd = now.addingTimeInterval(event.peekDuration)
                if let expiresAt = event.expiresAt {
                    peekUntil = min(desiredEnd, expiresAt)
                } else {
                    peekUntil = desiredEnd
                }
                if isFreshPeek && event.priority >= .deviceOrPower {
                    haptic = .peek
                }
            }
        } else if presentation == .peek, let peekingEventID, newActive?.id != peekingEventID {
            // A higher-priority non-peeking event preempted the peeking one.
            presentation = .compact
            clearPeek()
        }

        return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: haptic, now: now)
    }

    @discardableResult
    mutating func revoke(eventID: String, now: Date) -> IslandTransitionEffect {
        let previousPresentation = presentation
        let previousActive = sortedEvents().first

        eventsByID.removeValue(forKey: eventID)
        purgeExpiredInternal(now: now)

        if presentation == .peek, peekingEventID == eventID {
            clearPeek()
            presentation = suppressionReasons.isEmpty ? .compact : .hidden
        }

        return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: nil, now: now)
    }

    @discardableResult
    mutating func revokeAll(moduleID: String, now: Date) -> IslandTransitionEffect {
        let previousPresentation = presentation
        let previousActive = sortedEvents().first

        let removedPeeking = peekingEventID.flatMap { eventsByID[$0]?.moduleID == moduleID } ?? false
        eventsByID = eventsByID.filter { $0.value.moduleID != moduleID }
        purgeExpiredInternal(now: now)

        if presentation == .peek, removedPeeking {
            clearPeek()
            presentation = suppressionReasons.isEmpty ? .compact : .hidden
        }

        return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: nil, now: now)
    }

    @discardableResult
    mutating func purgeExpired(now: Date) -> IslandTransitionEffect {
        let previousPresentation = presentation
        let previousActive = sortedEvents().first

        purgeExpiredInternal(now: now)

        if presentation == .peek {
            let peekExpired = peekUntil.map { $0 <= now } ?? true
            let peekingEventMissing = peekingEventID.map { eventsByID[$0] == nil } ?? true
            if peekExpired || peekingEventMissing {
                clearPeek()
                presentation = suppressionReasons.isEmpty ? .compact : .hidden
            }
        }

        return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: nil, now: now)
    }

    @discardableResult
    mutating func setHovering(_ hovering: Bool, now: Date) -> IslandTransitionEffect {
        let previousPresentation = presentation
        let previousActive = sortedEvents().first

        purgeExpiredInternal(now: now)
        isHovering = hovering

        guard suppressionReasons.isEmpty else {
            presentation = .hidden
            clearPeek()
            return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: nil, now: now)
        }

        var haptic: IslandTransitionEffect.HapticKind?
        if hovering {
            if presentation != .expanded {
                presentation = .expanded
                clearPeek()
                haptic = .expand
            }
        } else {
            if presentation == .expanded, !isPinnedExpanded {
                presentation = .compact
                clearPeek()
            }
        }

        return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: haptic, now: now)
    }

    @discardableResult
    mutating func setPinnedExpanded(_ pinned: Bool, now: Date) -> IslandTransitionEffect {
        let previousPresentation = presentation
        let previousActive = sortedEvents().first

        purgeExpiredInternal(now: now)
        isPinnedExpanded = pinned

        guard suppressionReasons.isEmpty else {
            presentation = .hidden
            clearPeek()
            return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: nil, now: now)
        }

        var haptic: IslandTransitionEffect.HapticKind?
        if pinned {
            if presentation != .expanded {
                presentation = .expanded
                clearPeek()
                haptic = .expand
            }
        } else if !isHovering, presentation == .expanded {
            presentation = .compact
            clearPeek()
        }

        return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: haptic, now: now)
    }

    @discardableResult
    mutating func addSuppression(_ reason: IslandSuppressionReason, now: Date) -> IslandTransitionEffect {
        let previousPresentation = presentation
        let previousActive = sortedEvents().first

        suppressionReasons.insert(reason)
        isHovering = false
        if reason == .systemAsleep || reason == .screenLocked {
            isPinnedExpanded = false
        }
        clearPeek()
        presentation = .hidden

        return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: nil, now: now)
    }

    @discardableResult
    mutating func removeSuppression(_ reason: IslandSuppressionReason, now: Date) -> IslandTransitionEffect {
        let previousPresentation = presentation
        let previousActive = sortedEvents().first

        suppressionReasons.remove(reason)
        purgeExpiredInternal(now: now)

        if suppressionReasons.isEmpty, presentation == .hidden {
            presentation = isPinnedExpanded ? .expanded : .compact
        }

        return finishTransition(previousPresentation: previousPresentation, previousActive: previousActive, haptic: nil, now: now)
    }

    // MARK: - Helpers

    private mutating func purgeExpiredInternal(now: Date) {
        eventsByID = eventsByID.filter { !$0.value.isExpired(at: now) }
    }

    private mutating func clearPeek() {
        peekingEventID = nil
        peekUntil = nil
    }

    private func sortedEvents() -> [IslandEvent] {
        eventsByID.values.sorted { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp > rhs.timestamp
            }
            return lhs.id < rhs.id
        }
    }

    private func finishTransition(
        previousPresentation: IslandPresentationState,
        previousActive: IslandEvent?,
        haptic: IslandTransitionEffect.HapticKind?,
        now: Date
    ) -> IslandTransitionEffect {
        let currentActive = sortedEvents().first
        return IslandTransitionEffect(
            presentationChanged: previousPresentation != presentation,
            activeEventChanged: previousActive != currentActive,
            triggerHaptic: haptic,
            nextDeadline: nextDeadline(after: now)
        )
    }
}
