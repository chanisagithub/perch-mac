import CoreGraphics
import Foundation

/// Result of inspecting `NSPasteboard(name: .drag)` once at gesture start.
enum DragPasteboardProbeResult: Equatable, Sendable {
    /// Drag pasteboard changed since idle and holds at least one supported type.
    case supported
    /// Drag pasteboard changed since idle and holds no supported types.
    case unsupported
    /// Drag pasteboard `changeCount` has not changed yet (window move, selection, or pre-threshold drag).
    case unchanged
}

/// Side effects requested after a drag gesture state transition.
struct DragGestureEffect: Equatable, Sendable {
    var dropModeChanged: Bool? = nil
    var hoveredTargetChanged: DropTarget?? = nil
    var triggerTargetHaptic: Bool = false
    var exitImmediately: Bool = false

    static let none = DragGestureEffect()
}

/// Pure, deterministic, zero-allocation state machine for tracking a drag gesture across:
/// - global mouse dragged / mouse up events (when pointer is outside `IslandWindow`),
/// - window `NSDraggingDestination` callbacks (when pointer is over `IslandWindow`),
/// - Escape cancellation, drop completion, and external cancellation.
struct DragGestureStateMachine: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case awaitingThreshold(startX: CGFloat, startY: CGFloat)
        case trackingUnsupported
        case trackingOutside
        case dropModeActive(hoveredTarget: DropTarget?, pointerOverWindow: Bool)
    }

    /// Squared pointer movement threshold (8 pt) before performing the single fallback pasteboard check
    /// for apps (Finder, Safari, Photos) that populate `NSPasteboard(name: .drag)` after a few pixels.
    static let dragThresholdSquared: CGFloat = 64.0

    private(set) var phase: Phase = .idle

    init() {}

    var isDropModeActive: Bool {
        if case .dropModeActive = phase { return true }
        return false
    }

    var hoveredTarget: DropTarget? {
        if case let .dropModeActive(target, _) = phase { return target }
        return nil
    }

    var isPointerOverWindow: Bool {
        if case let .dropModeActive(_, over) = phase { return over }
        return false
    }

    /// Handles a global `.leftMouseDragged` event.
    /// Constant-time after the initial pasteboard check: one `CGRect.contains` test, zero allocations.
    mutating func handleGlobalDrag(
        at point: CGPoint,
        triggerMode: DropZoneTriggerMode,
        activationRect: CGRect,
        deactivationRect: CGRect,
        probePasteboard: () -> DragPasteboardProbeResult
    ) -> DragGestureEffect {
        switch phase {
        case .trackingUnsupported:
            return .none

        case .idle:
            switch probePasteboard() {
            case .supported:
                return enterTrackingOrDropMode(
                    at: point,
                    triggerMode: triggerMode,
                    activationRect: activationRect
                )
            case .unsupported:
                phase = .trackingUnsupported
                return .none
            case .unchanged:
                phase = .awaitingThreshold(startX: point.x, startY: point.y)
                return .none
            }

        case let .awaitingThreshold(startX, startY):
            let dx = point.x - startX
            let dy = point.y - startY
            let movedPastThreshold = ((dx * dx) + (dy * dy)) >= Self.dragThresholdSquared
            guard movedPastThreshold || activationRect.contains(point) else {
                return .none
            }
            switch probePasteboard() {
            case .supported:
                return enterTrackingOrDropMode(
                    at: point,
                    triggerMode: triggerMode,
                    activationRect: activationRect
                )
            case .unsupported, .unchanged:
                // Never touch the pasteboard again for the remainder of this mouse gesture.
                phase = .trackingUnsupported
                return .none
            }

        case .trackingOutside:
            if triggerMode == .onDragStart || activationRect.contains(point) {
                phase = .dropModeActive(hoveredTarget: nil, pointerOverWindow: false)
                return DragGestureEffect(
                    dropModeChanged: true,
                    hoveredTargetChanged: .some(nil),
                    triggerTargetHaptic: false,
                    exitImmediately: false
                )
            }
            return .none

        case let .dropModeActive(currentTarget, pointerOverWindow):
            guard triggerMode == .nearNotch, !pointerOverWindow else {
                return .none
            }
            if !deactivationRect.contains(point) {
                phase = .trackingOutside
                return DragGestureEffect(
                    dropModeChanged: false,
                    hoveredTargetChanged: currentTarget != nil ? .some(nil) : nil,
                    triggerTargetHaptic: false,
                    exitImmediately: false
                )
            }
            return .none
        }
    }

    mutating func handleGlobalMouseUp() -> DragGestureEffect {
        let wasActive = isDropModeActive
        let hadTarget = hoveredTarget != nil
        phase = .idle
        guard wasActive else { return .none }
        return DragGestureEffect(
            dropModeChanged: false,
            hoveredTargetChanged: hadTarget ? .some(nil) : nil,
            triggerTargetHaptic: false,
            exitImmediately: true
        )
    }

    mutating func handleWindowDragEntered(target: DropTarget?) -> DragGestureEffect {
        let wasActive = isDropModeActive
        let previousTarget = hoveredTarget
        phase = .dropModeActive(hoveredTarget: target, pointerOverWindow: true)

        let targetChanged = target != previousTarget
        return DragGestureEffect(
            dropModeChanged: wasActive ? nil : true,
            hoveredTargetChanged: targetChanged ? .some(target) : nil,
            triggerTargetHaptic: target != nil && targetChanged,
            exitImmediately: false
        )
    }

    mutating func handleWindowDragUpdated(target: DropTarget?) -> DragGestureEffect {
        let wasActive = isDropModeActive
        let previousTarget = hoveredTarget
        phase = .dropModeActive(hoveredTarget: target, pointerOverWindow: true)

        let targetChanged = target != previousTarget
        guard !wasActive || targetChanged else {
            return .none
        }
        return DragGestureEffect(
            dropModeChanged: wasActive ? nil : true,
            hoveredTargetChanged: targetChanged ? .some(target) : nil,
            triggerTargetHaptic: target != nil && targetChanged,
            exitImmediately: false
        )
    }

    mutating func handleWindowDragExited(triggerMode: DropZoneTriggerMode) -> DragGestureEffect {
        guard case let .dropModeActive(previousTarget, _) = phase else {
            return .none
        }
        switch triggerMode {
        case .nearNotch:
            phase = .trackingOutside
            return DragGestureEffect(
                dropModeChanged: false,
                hoveredTargetChanged: previousTarget != nil ? .some(nil) : nil,
                triggerTargetHaptic: false,
                exitImmediately: false
            )
        case .onDragStart:
            phase = .dropModeActive(hoveredTarget: nil, pointerOverWindow: false)
            return DragGestureEffect(
                dropModeChanged: nil,
                hoveredTargetChanged: previousTarget != nil ? .some(nil) : nil,
                triggerTargetHaptic: false,
                exitImmediately: false
            )
        }
    }

    mutating func handleWindowDragEnded() -> DragGestureEffect {
        let wasActive = isDropModeActive
        let hadTarget = hoveredTarget != nil
        phase = .idle
        guard wasActive else { return .none }
        return DragGestureEffect(
            dropModeChanged: false,
            hoveredTargetChanged: hadTarget ? .some(nil) : nil,
            triggerTargetHaptic: false,
            exitImmediately: true
        )
    }

    /// Cancels drop mode immediately on Escape and suppresses re-opening until the next drag gesture.
    mutating func handleEscape() -> DragGestureEffect {
        let wasActive = isDropModeActive
        let hadTarget = hoveredTarget != nil
        phase = .trackingUnsupported
        guard wasActive else { return .none }
        return DragGestureEffect(
            dropModeChanged: false,
            hoveredTargetChanged: hadTarget ? .some(nil) : nil,
            triggerTargetHaptic: false,
            exitImmediately: true
        )
    }

    mutating func handleDropAccepted() -> DragGestureEffect {
        let wasActive = isDropModeActive
        let hadTarget = hoveredTarget != nil
        phase = .idle
        guard wasActive else { return .none }
        return DragGestureEffect(
            dropModeChanged: false,
            hoveredTargetChanged: hadTarget ? .some(nil) : nil,
            triggerTargetHaptic: false,
            exitImmediately: true
        )
    }

    mutating func handleExternalCancel() -> DragGestureEffect {
        let wasActive = isDropModeActive
        let hadTarget = hoveredTarget != nil
        phase = .idle
        guard wasActive else { return .none }
        return DragGestureEffect(
            dropModeChanged: false,
            hoveredTargetChanged: hadTarget ? .some(nil) : nil,
            triggerTargetHaptic: false,
            exitImmediately: true
        )
    }

    private mutating func enterTrackingOrDropMode(
        at point: CGPoint,
        triggerMode: DropZoneTriggerMode,
        activationRect: CGRect
    ) -> DragGestureEffect {
        if triggerMode == .onDragStart || activationRect.contains(point) {
            phase = .dropModeActive(hoveredTarget: nil, pointerOverWindow: false)
            return DragGestureEffect(
                dropModeChanged: true,
                hoveredTargetChanged: .some(nil),
                triggerTargetHaptic: false,
                exitImmediately: false
            )
        }
        phase = .trackingOutside
        return .none
    }
}
