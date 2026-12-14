import AppKit
import SwiftUI

/// `NSHostingView` subclass that accepts first-mouse clicks without requiring the panel to become key.
@MainActor
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }
}

/// Transparent root container for `IslandWindow`.
/// - Returns `nil` from `hitTest(_:)` outside the active island rect so clicks pass through.
/// - Installs one bounded `NSTrackingArea` strictly over the active island rect (zero global mouse polling).
@MainActor
final class PassthroughContainerView<Content: View>: NSView {
    private let hostingView: FirstMouseHostingView<Content>
    private var trackingArea: NSTrackingArea?
    private var interactiveRect: CGRect = .zero
    private var isSuppressed: Bool = false

    var onHoverChanged: (@MainActor (Bool) -> Void)?

    init(rootView: Content, frame: NSRect) {
        self.hostingView = FirstMouseHostingView(rootView: rootView)
        super.init(frame: frame)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]
        addSubview(hostingView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isSuppressed, !interactiveRect.isEmpty else { return nil }
        let localPoint = convert(point, from: superview)
        guard interactiveRect.contains(localPoint) else { return nil }
        return super.hitTest(point)
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    /// Updates the hit-test and hover-tracking bounds when the island state or screen geometry changes.
    func updateInteractiveArea(
        interactiveRect: CGRect,
        trackingRect: CGRect,
        isSuppressed: Bool
    ) {
        self.interactiveRect = interactiveRect
        self.isSuppressed = isSuppressed
        window?.ignoresMouseEvents = isSuppressed

        if let existing = trackingArea {
            removeTrackingArea(existing)
            trackingArea = nil
        }

        guard !isSuppressed, !trackingRect.isEmpty else { return }

        let clampedRect = trackingRect.intersection(bounds)
        guard !clampedRect.isEmpty else { return }

        var options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways]
        if let window {
            let mouseInWindow = window.mouseLocationOutsideOfEventStream
            let mouseInView = convert(mouseInWindow, from: nil)
            if clampedRect.contains(mouseInView) {
                options.insert(.assumeInside)
            }
        }

        let area = NSTrackingArea(rect: clampedRect, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }
}
