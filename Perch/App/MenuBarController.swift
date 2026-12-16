import AppKit
import OSLog

/// Owns the macOS menu bar `NSStatusItem` and builds its menu dynamically on open.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    struct Actions {
        var statusLine: @MainActor () -> String
        var isExpanded: @MainActor () -> Bool
        var isUserHidden: @MainActor () -> Bool
        var hasActiveNotificationGlow: @MainActor () -> Bool
        var onToggleExpand: @MainActor () -> Void
        var onToggleHidden: @MainActor () -> Void
        var onSendViaAirDrop: @MainActor () -> Void
        var onPreviewPeek: @MainActor () -> Void
        var onPreviewNotificationGlow: @MainActor () -> Void
        var onClearNotificationGlow: @MainActor () -> Void
        var onToggleLaunchAtLogin: @MainActor () -> Void
        var onOpenOnboarding: @MainActor () -> Void
        var onOpenSettings: @MainActor () -> Void
        var onQuit: @MainActor () -> Void
    }

    private let statusItem: NSStatusItem
    private let menu: NSMenu
    private let actions: Actions

    private let statusLineItem = NSMenuItem(title: "Perch", action: nil, keyEquivalent: "")
    private let toggleExpandItem = NSMenuItem(title: "Expand Island", action: #selector(handleToggleExpand), keyEquivalent: "")
    private let toggleHideItem = NSMenuItem(title: "Hide Island", action: #selector(handleToggleHidden), keyEquivalent: "")
    private let sendViaAirDropItem = NSMenuItem(title: "Send via AirDrop…", action: #selector(handleSendViaAirDrop), keyEquivalent: "")
    private let previewPeekItem = NSMenuItem(title: "Preview Peek Event", action: #selector(handlePreviewPeek), keyEquivalent: "")
    private let previewGlowItem = NSMenuItem(title: "Preview Notification Glow", action: #selector(handlePreviewGlow), keyEquivalent: "")
    private let clearGlowItem = NSMenuItem(title: "Clear Notification Glow", action: #selector(handleClearGlow), keyEquivalent: "")
    private let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: #selector(handleToggleLaunchAtLogin), keyEquivalent: "")
    private let onboardingItem = NSMenuItem(title: "Setup Walkthrough…", action: #selector(handleOpenOnboarding), keyEquivalent: "")
    private let settingsItem = NSMenuItem(title: "Settings…", action: #selector(handleOpenSettings), keyEquivalent: ",")
    private let quitItem = NSMenuItem(title: "Quit Perch", action: #selector(handleQuit), keyEquivalent: "q")

    init(actions: Actions) {
        self.actions = actions
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.menu = NSMenu()
        super.init()

        if let button = statusItem.button {
            if let icon = NSImage(named: "MenuBarIcon") {
                icon.isTemplate = true
                icon.size = NSSize(width: 18, height: 18)
                button.image = icon
            } else {
                button.title = "P"
            }
            button.toolTip = "Perch"
            button.setAccessibilityLabel("Perch")
        }

        statusLineItem.isEnabled = false

        for item in [toggleExpandItem, toggleHideItem, sendViaAirDropItem, previewPeekItem, previewGlowItem, clearGlowItem, launchAtLoginItem, onboardingItem, settingsItem, quitItem] {
            item.target = self
        }

        menu.delegate = self
        menu.addItem(statusLineItem)
        menu.addItem(.separator())
        menu.addItem(sendViaAirDropItem)
        menu.addItem(.separator())
        menu.addItem(toggleExpandItem)
        menu.addItem(toggleHideItem)
        menu.addItem(previewPeekItem)
        menu.addItem(previewGlowItem)
        menu.addItem(clearGlowItem)
        menu.addItem(.separator())
        menu.addItem(launchAtLoginItem)
        menu.addItem(onboardingItem)
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    func teardown() {
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    func menuWillOpen(_ menu: NSMenu) {
        statusLineItem.title = actions.statusLine()
        toggleExpandItem.title = actions.isExpanded() ? "Collapse Island" : "Expand Island"
        toggleExpandItem.isEnabled = !actions.isUserHidden()
        toggleHideItem.title = actions.isUserHidden() ? "Show Island" : "Hide Island"
        clearGlowItem.isHidden = !actions.hasActiveNotificationGlow()
        launchAtLoginItem.state = LaunchAtLogin.snapshot().isEnabled ? .on : .off
    }

    @objc private func handleToggleExpand() {
        actions.onToggleExpand()
    }

    @objc private func handleToggleHidden() {
        actions.onToggleHidden()
    }

    @objc private func handleSendViaAirDrop() {
        actions.onSendViaAirDrop()
    }

    @objc private func handlePreviewPeek() {
        actions.onPreviewPeek()
    }

    @objc private func handlePreviewGlow() {
        actions.onPreviewNotificationGlow()
    }

    @objc private func handleClearGlow() {
        actions.onClearNotificationGlow()
    }

    @objc private func handleToggleLaunchAtLogin() {
        actions.onToggleLaunchAtLogin()
    }

    @objc private func handleOpenOnboarding() {
        actions.onOpenOnboarding()
    }

    @objc private func handleOpenSettings() {
        actions.onOpenSettings()
    }

    @objc private func handleQuit() {
        actions.onQuit()
    }
}
