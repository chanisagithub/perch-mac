import AppKit

/// Tiny pure-AppKit transparent sensor panel placed strictly inside the hardware notch
/// (or the centered resting pill on notchless screens) while the island is collapsed.
///
/// Keeping this panel separate from `IslandWindow` allows `IslandWindow` to keep
/// `ignoresMouseEvents = true` whenever collapsed/peeking, guaranteeing 100% click-through
/// for all menu bar items and windows outside the compact trigger zone with zero polling.
@MainActor
final class HoverTriggerWindow: NSPanel {
    private let triggerView: HoverTriggerView

    var onHoverChanged: (@MainActor (Bool) -> Void)? {
        get { triggerView.onHoverChanged }
        set { triggerView.onHoverChanged = newValue }
    }

    init(contentRect: NSRect, allowInFullScreen: Bool = false) {
        self.triggerView = HoverTriggerView(frame: NSRect(origin: .zero, size: contentRect.size))
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        hidesOnDeactivate = false
        canHide = false
        becomesKeyOnlyIfNeeded = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        animationBehavior = .none

        // One layer above IslandWindow so hover detection is never occluded when collapsed.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 4)
        setAllowedInFullScreen(allowInFullScreen)

        contentView = triggerView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func setAllowedInFullScreen(_ allowed: Bool) {
        var behavior: NSWindow.CollectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
        ]
        if allowed {
            behavior.insert(.fullScreenAuxiliary)
        }
        if collectionBehavior != behavior {
            collectionBehavior = behavior
        }
    }

    func updateTrigger(frame: NSRect, active: Bool) {
        if self.frame != frame, !frame.isEmpty {
            setFrame(frame, display: false, animate: false)
            triggerView.frame = NSRect(origin: .zero, size: frame.size)
        }

        ignoresMouseEvents = !active
        triggerView.setTrackingEnabled(active)

        if active, !frame.isEmpty {
            if !isVisible {
                orderFrontRegardless()
            }
        } else if isVisible {
            orderOut(nil)
        }
    }
}

@MainActor
private final class HoverTriggerView: NSView {
    private var trackingArea: NSTrackingArea?
    var onHoverChanged: (@MainActor (Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        // Minimal non-zero alpha ensures WindowServer delivers mouseEntered reliably
        // while remaining completely invisible over the physical notch or dark pill.
        layer?.backgroundColor = NSColor(white: 0, alpha: 0.005).cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not implemented")
    }

    func setTrackingEnabled(_ enabled: Bool) {
        if let existing = trackingArea {
            removeTrackingArea(existing)
            trackingArea = nil
        }

        guard enabled, !bounds.isEmpty else { return }

        var options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways]
        if let window {
            let mouseInWindow = window.mouseLocationOutsideOfEventStream
            let mouseInView = convert(mouseInWindow, from: nil)
            if bounds.contains(mouseInView) {
                options.insert(.assumeInside)
            }
        }

        let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }
}
