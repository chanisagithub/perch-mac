import AppKit
import SwiftUI

/// Dedicated `NSWindow` for Settings with reliable close behavior, `⌘W` / `Esc` shortcuts,
/// and fixed style mask set before `NSHostingController` attaches.
@MainActor
final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
                performClose(nil)
                return true
            }
            if flags.isEmpty, event.keyCode == 53 { // Escape
                performClose(nil)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Owns the lazily allocated `SettingsWindow` and releases it immediately on close
/// so Settings SwiftUI views consume zero memory while closed.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    struct Callbacks {
        var onToggleLaunchAtLogin: @MainActor (Bool) throws -> LaunchAtLoginSnapshot
        var onPreviewPeek: @MainActor () -> Void
        var onPreviewNotificationGlow: @MainActor (String?, String?, GlowRGBColor?) -> Void
        var onClearNotificationGlow: @MainActor () -> Void
        var onRecheckNotificationPermission: @MainActor () -> Void
        var onSendViaAirDrop: @MainActor () -> Void
        var onClearShelf: @MainActor () -> Void
        var onOpenOnboarding: @MainActor () -> Void
        var onRunMediaSelfTest: @MainActor () async -> Bool
    }

    private(set) var window: NSWindow?

    func open(
        settings: SettingsStore,
        viewModel: IslandViewModel,
        callbacks: Callbacks
    ) {
        if let existing = window {
            bringToFront(existing)
            return
        }

        let content = SettingsView(
            settings: settings,
            viewModel: viewModel,
            initialLaunchAtLogin: LaunchAtLogin.snapshot(),
            systemHapticsDisabled: TrackpadHapticsStatus.isSystemHapticsDisabled(),
            onToggleLaunchAtLogin: callbacks.onToggleLaunchAtLogin,
            onPreviewPeek: callbacks.onPreviewPeek,
            onPreviewNotificationGlow: callbacks.onPreviewNotificationGlow,
            onClearNotificationGlow: callbacks.onClearNotificationGlow,
            onRecheckNotificationPermission: callbacks.onRecheckNotificationPermission,
            onSendViaAirDrop: callbacks.onSendViaAirDrop,
            onClearShelf: callbacks.onClearShelf,
            onOpenOnboarding: callbacks.onOpenOnboarding,
            onRunMediaSelfTest: callbacks.onRunMediaSelfTest
        )

        let contentSize = NSSize(width: 500, height: 600)
        let hostingView = NSHostingView(rootView: content)
        hostingView.frame = NSRect(origin: .zero, size: contentSize)
        hostingView.autoresizingMask = [.width, .height]

        let newWindow = SettingsWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "Perch Settings"
        newWindow.titlebarAppearsTransparent = true
        newWindow.contentView = hostingView
        newWindow.setContentSize(contentSize)
        newWindow.contentMinSize = contentSize
        newWindow.contentMaxSize = contentSize
        newWindow.isReleasedWhenClosed = false
        newWindow.collectionBehavior = [.moveToActiveSpace]
        newWindow.center()
        newWindow.delegate = self

        self.window = newWindow
        bringToFront(newWindow)
    }

    func close() {
        window?.delegate = nil
        window?.close()
        window = nil
    }

    private func bringToFront(_ window: NSWindow) {
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        true
    }

    func windowWillClose(_ notification: Notification) {
        if let closed = notification.object as? NSWindow, closed === window {
            closed.delegate = nil
            window = nil
        }
    }
}

private enum TrackpadHapticsStatus {
    /// One-shot check of macOS trackpad preferences when Settings opens (zero polling).
    static func isSystemHapticsDisabled() -> Bool {
        guard let trackpadPrefs = UserDefaults(suiteName: "com.apple.AppleMultitouchTrackpad") else {
            return false
        }
        let forceSuppressed = trackpadPrefs.object(forKey: "ForceSuppressed") as? Int == 1
        let actuateDetents = trackpadPrefs.object(forKey: "ActuateDetents") as? Int == 0
        return forceSuppressed || actuateDetents
    }
}
