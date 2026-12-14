import AppKit

/// Non-activating borderless floating `NSPanel` sitting above the menu bar on all Spaces.
/// Keeps a fixed transparent frame per display; the island animates strictly inside it.
@MainActor
final class IslandWindow: NSPanel {
    init(contentRect: NSRect) {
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
        ignoresMouseEvents = true

        // Sit cleanly above the menu bar without blocking system alerts or the screen saver.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .fullScreenAuxiliary,
        ]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func applyScreenFrame(_ frame: NSRect) {
        guard self.frame != frame else { return }
        setFrame(frame, display: false, animate: false)
    }
}
