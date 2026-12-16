import AppKit
import SwiftUI

/// Dedicated `NSWindow` for the first-launch walkthrough with `⌘W` and `Esc` dismissal.
@MainActor
final class OnboardingWindow: NSWindow {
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

/// Lazily owns `OnboardingWindow` and frees its SwiftUI hierarchy immediately upon dismissal.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    struct Callbacks {
        var onToggleLaunchAtLogin: @MainActor (Bool) throws -> LaunchAtLoginSnapshot
        var onPreviewPeek: @MainActor () -> Void
        var onPreviewNotificationGlow: @MainActor () -> Void
        var onRecheckNotificationPermission: @MainActor () -> Void
        var onOpenSettings: @MainActor () -> Void
        var onCompleted: @MainActor () -> Void
    }

    private(set) var window: NSWindow?
    private var onCompletedCallback: (@MainActor () -> Void)?

    func open(
        settings: SettingsStore,
        viewModel: IslandViewModel,
        callbacks: Callbacks
    ) {
        self.onCompletedCallback = callbacks.onCompleted

        if let existing = window {
            bringToFront(existing)
            return
        }

        let content = OnboardingView(
            settings: settings,
            viewModel: viewModel,
            initialLaunchAtLogin: LaunchAtLogin.snapshot(),
            onToggleLaunchAtLogin: callbacks.onToggleLaunchAtLogin,
            onPreviewPeek: callbacks.onPreviewPeek,
            onPreviewNotificationGlow: callbacks.onPreviewNotificationGlow,
            onRecheckNotificationPermission: callbacks.onRecheckNotificationPermission,
            onOpenSettings: { [weak self] in
                self?.finishAndClose()
                callbacks.onOpenSettings()
            },
            onFinish: { [weak self] in
                self?.finishAndClose()
            }
        )

        let contentSize = NSSize(width: 520, height: 500)
        let hostingView = NSHostingView(rootView: content)
        hostingView.frame = NSRect(origin: .zero, size: contentSize)
        hostingView.autoresizingMask = [.width, .height]

        let newWindow = OnboardingWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "Welcome to Perch"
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
        onCompletedCallback = nil
    }

    private func finishAndClose() {
        let completion = onCompletedCallback
        onCompletedCallback = nil
        window?.delegate = nil
        window?.close()
        window = nil
        completion?()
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
            let completion = onCompletedCallback
            onCompletedCallback = nil
            closed.delegate = nil
            window = nil
            completion?()
        }
    }
}
