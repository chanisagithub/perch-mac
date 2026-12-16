import AppKit

/// Pure AppKit `NSDraggingDestination` view hosted inside `PassthroughContainerView`.
///
/// Activated and registered for dragged types strictly while `.dropMode` is active;
/// unregistered and hidden immediately on drop, exit, cancel, or error so click-through
/// is never compromised.
@MainActor
final class DropDestinationView: NSView {
    struct Callbacks {
        var onDragEntered: @MainActor (DropTarget?) -> Void
        var onDragUpdated: @MainActor (DropTarget?) -> Void
        var onDragExited: @MainActor () -> Void
        var onDragEnded: @MainActor () -> Void
        var onPerformDrop: @MainActor (NSPasteboard, DropTarget) -> Bool
    }

    var callbacks: Callbacks?
    private(set) var isDropRegistered: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    func activate(frame: NSRect) {
        if self.frame != frame {
            self.frame = frame
        }
        isHidden = false
        if !isDropRegistered {
            registerForDraggedTypes(DropPayloadNormalizer.acceptedDraggedTypes)
            isDropRegistered = true
        }
    }

    func deactivate() {
        if isDropRegistered {
            unregisterDraggedTypes()
            isDropRegistered = false
        }
        isHidden = true
        if !frame.isEmpty {
            frame = .zero
        }
    }

    // MARK: - NSDraggingDestination

    override func wantsPeriodicDraggingUpdates() -> Bool {
        false
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !isHidden, isDropRegistered else { return [] }
        let target = resolvedTarget(for: sender)
        callbacks?.onDragEntered(target)
        return target != nil ? .copy : []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !isHidden, isDropRegistered else { return [] }
        let target = resolvedTarget(for: sender)
        callbacks?.onDragUpdated(target)
        return target != nil ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        callbacks?.onDragExited()
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        !isHidden && isDropRegistered
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard !isHidden, isDropRegistered else { return false }
        let target = resolvedTarget(for: sender) ?? .airDrop
        let accepted = callbacks?.onPerformDrop(sender.draggingPasteboard, target) ?? false
        // Always ensure dragged types are unregistered immediately after drop, including failure paths.
        deactivate()
        return accepted
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        callbacks?.onDragEnded()
    }

    private func resolvedTarget(for sender: any NSDraggingInfo) -> DropTarget? {
        let localPoint = convert(sender.draggingLocation, from: nil)
        return DropZoneGeometry.target(atLocalPoint: localPoint, in: bounds)
    }
}
