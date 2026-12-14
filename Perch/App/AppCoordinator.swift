import AppKit
import OSLog
import SwiftUI

/// Central owner connecting `ScreenGeometryMonitor`, `IslandStateMachine`, `IslandWindow`,
/// `ModuleHost`, `MenuBarController`, and the lazily allocated Settings window.
@MainActor
final class AppCoordinator: NSObject, NSWindowDelegate {
    private let settings: SettingsStore
    private var stateMachine = IslandStateMachine()
    private let viewModel: IslandViewModel
    private var moduleHost: ModuleHost!
    private var geometryMonitor: ScreenGeometryMonitor!
    private var menuBarController: MenuBarController!

    private var islandWindow: IslandWindow?
    private var containerView: PassthroughContainerView<IslandRootView>?
    private var settingsWindow: NSWindow?

    private var systemReduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var hoverWorkItem: DispatchWorkItem?
    private var deadlineWorkItem: DispatchWorkItem?
    private var isStarted: Bool = false

    override init() {
        let store = SettingsStore()
        self.settings = store
        self.viewModel = IslandViewModel(
            snapshot: IslandStateMachine().snapshot,
            layout: nil,
            reduceMotion: store.alwaysReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            showIdlePillOnNotchless: store.showIdlePillOnNotchless
        )
        super.init()

        self.moduleHost = ModuleHost { [weak self] moduleID, action in
            self?.handleModuleAction(moduleID: moduleID, action: action)
        }

        self.geometryMonitor = ScreenGeometryMonitor(
            settings: store,
            callbacks: ScreenGeometryMonitor.Callbacks(
                onLayoutChanged: { [weak self] layout in
                    self?.handleLayoutChanged(layout)
                },
                onSystemSleepChanged: { [weak self] asleep in
                    self?.handleSuppression(reason: .systemAsleep, active: asleep)
                },
                onScreenLockChanged: { [weak self] locked in
                    self?.handleSuppression(reason: .screenLocked, active: locked)
                },
                onFullScreenNotchlessChanged: { [weak self] suppressed in
                    self?.handleSuppression(reason: .fullScreenNotchless, active: suppressed)
                },
                onReduceMotionChanged: { [weak self] reduced in
                    self?.systemReduceMotion = reduced
                    self?.syncReduceMotion()
                }
            )
        )

        viewModel.onTogglePin = { [weak self] in
            self?.togglePinnedExpanded()
        }
        viewModel.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        viewModel.onDismissEvent = { [weak self] eventID in
            self?.applyStateMutation { $0.revoke(eventID: eventID, now: Date()) }
        }

        settings.onChange = { [weak self] in
            self?.handleSettingsChanged()
        }
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        PerchLog.app.info("Starting Perch coordinator")

        menuBarController = MenuBarController(
            actions: MenuBarController.Actions(
                statusLine: { [weak self] in self?.menuBarStatusLine() ?? "Perch" },
                isExpanded: { [weak self] in self?.stateMachine.presentation == .expanded },
                isUserHidden: { [weak self] in self?.stateMachine.suppressionReasons.contains(.userHidden) ?? false },
                onToggleExpand: { [weak self] in self?.togglePinnedExpanded() },
                onToggleHidden: { [weak self] in self?.toggleUserHidden() },
                onPreviewPeek: { [weak self] in self?.triggerPreviewPeek() },
                onToggleLaunchAtLogin: { [weak self] in self?.toggleLaunchAtLoginFromMenu() },
                onOpenSettings: { [weak self] in self?.openSettings() },
                onQuit: { NSApp.terminate(nil) }
            )
        )

        geometryMonitor.start()
        moduleHost.reconcile(with: settings)
    }

    func terminate() {
        guard isStarted else { return }
        isStarted = false

        PerchLog.app.info("Shutting down Perch coordinator")

        cancelHoverWork()
        cancelDeadlineWork()
        moduleHost.stopAll()
        geometryMonitor.stop()

        settingsWindow?.close()
        settingsWindow = nil

        islandWindow?.orderOut(nil)
        islandWindow = nil
        containerView = nil

        menuBarController?.teardown()
        menuBarController = nil
    }

    // MARK: - Window & Layout

    private func ensureWindow(frame: CGRect) {
        if let islandWindow {
            islandWindow.applyScreenFrame(frame)
            return
        }

        let panel = IslandWindow(contentRect: frame)
        let rootView = IslandRootView(model: viewModel)
        let container = PassthroughContainerView(rootView: rootView, frame: NSRect(origin: .zero, size: frame.size))
        container.onHoverChanged = { [weak self] hovering in
            self?.handleHoverSignal(hovering)
        }

        panel.contentView = container
        panel.orderFrontRegardless()

        self.islandWindow = panel
        self.containerView = container
    }

    private func handleLayoutChanged(_ layout: IslandScreenLayout?) {
        viewModel.layout = layout

        guard let layout else {
            applyStateMutation { $0.addSuppression(.noScreen, now: Date()) }
            islandWindow?.orderOut(nil)
            return
        }

        ensureWindow(frame: layout.windowFrame)
        applyStateMutation { $0.removeSuppression(.noScreen, now: Date()) }
        syncWindowVisibilityAndTracking()
    }

    private func syncWindowVisibilityAndTracking() {
        guard let layout = viewModel.layout, let islandWindow, let containerView else { return }

        let snapshot = stateMachine.snapshot
        let isHidden = snapshot.presentation == .hidden

        if isHidden {
            containerView.updateInteractiveArea(interactiveRect: .zero, trackingRect: .zero, isSuppressed: true)
            if islandWindow.isVisible {
                islandWindow.orderOut(nil)
            }
            return
        }

        if !islandWindow.isVisible {
            islandWindow.orderFrontRegardless()
        }

        let hasActiveEvent = snapshot.activeEvent != nil
        let islandRect = layout.islandRectInWindow(for: snapshot.presentation, hasActiveEvent: hasActiveEvent)
        let trackingRect = trackingRect(for: islandRect, presentation: snapshot.presentation)
        containerView.updateInteractiveArea(
            interactiveRect: islandRect,
            trackingRect: trackingRect,
            isSuppressed: false
        )
    }

    private func trackingRect(for islandRect: CGRect, presentation: IslandPresentationState) -> CGRect {
        guard !islandRect.isEmpty else { return .zero }

        switch presentation {
        case .hidden:
            return .zero
        case .compact:
            // Slight bottom lip makes approaching the notch smooth without bleeding into side menu items.
            return CGRect(
                x: islandRect.minX,
                y: islandRect.minY - 4,
                width: islandRect.width,
                height: islandRect.height + 4
            )
        case .peek:
            return CGRect(
                x: islandRect.minX - 4,
                y: islandRect.minY - 6,
                width: islandRect.width + 8,
                height: islandRect.height + 6
            )
        case .expanded:
            return CGRect(
                x: islandRect.minX - 10,
                y: islandRect.minY - 10,
                width: islandRect.width + 20,
                height: islandRect.height + 10
            )
        }
    }

    // MARK: - Hover & State Transitions

    private func handleHoverSignal(_ hovering: Bool) {
        cancelHoverWork()

        if hovering {
            guard stateMachine.presentation != .expanded else { return }
            let delay = settings.hoverDelay
            let work = DispatchWorkItem { [weak self] in
                self?.applyStateMutation { $0.setHovering(true, now: Date()) }
            }
            hoverWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            guard stateMachine.presentation == .expanded else { return }
            // Short grace delay prevents abrupt collapse if the cursor briefly brushes the edge.
            let work = DispatchWorkItem { [weak self] in
                self?.applyStateMutation { $0.setHovering(false, now: Date()) }
            }
            hoverWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
        }
    }

    private func handleSuppression(reason: IslandSuppressionReason, active: Bool) {
        if active {
            cancelHoverWork()
            cancelDeadlineWork()
            applyStateMutation { $0.addSuppression(reason, now: Date()) }
        } else {
            applyStateMutation { $0.removeSuppression(reason, now: Date()) }
        }
    }

    private func handleModuleAction(moduleID: String, action: ModuleAction) {
        switch action {
        case let .publish(event):
            applyStateMutation { $0.publish(event, now: Date()) }
        case let .revoke(eventID):
            applyStateMutation { $0.revoke(eventID: eventID, now: Date()) }
        case .revokeAll:
            applyStateMutation { $0.revokeAll(moduleID: moduleID, now: Date()) }
        }
    }

    private func applyStateMutation(_ mutate: (inout IslandStateMachine) -> IslandTransitionEffect) {
        let now = Date()
        let effect = mutate(&stateMachine)
        let snapshot = stateMachine.snapshot
        viewModel.snapshot = snapshot

        if effect.presentationChanged || effect.activeEventChanged {
            syncWindowVisibilityAndTracking()
        }

        if let haptic = effect.triggerHaptic {
            performHaptic(haptic)
        }

        scheduleNextDeadline(effect.nextDeadline, now: now)
    }

    private func performHaptic(_ kind: IslandTransitionEffect.HapticKind) {
        guard settings.enableHaptics else { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern = (kind == .expand) ? .alignment : .generic
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }

    private func scheduleNextDeadline(_ deadline: Date?, now: Date) {
        cancelDeadlineWork()
        guard let deadline else { return }

        let delay = max(0.05, deadline.timeIntervalSince(now))
        let work = DispatchWorkItem { [weak self] in
            self?.applyStateMutation { $0.purgeExpired(now: Date()) }
        }
        deadlineWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelHoverWork() {
        hoverWorkItem?.cancel()
        hoverWorkItem = nil
    }

    private func cancelDeadlineWork() {
        deadlineWorkItem?.cancel()
        deadlineWorkItem = nil
    }

    // MARK: - User Actions & Settings

    private func togglePinnedExpanded() {
        cancelHoverWork()
        let nextPinned = stateMachine.presentation != .expanded || !stateMachine.isPinnedExpanded
        applyStateMutation { $0.setPinnedExpanded(nextPinned, now: Date()) }
    }

    private func toggleUserHidden() {
        let currentlyHidden = stateMachine.suppressionReasons.contains(.userHidden)
        handleSuppression(reason: .userHidden, active: !currentlyHidden)
    }

    private func triggerPreviewPeek() {
        let now = Date()
        let event = IslandEvent(
            id: "diagnostic.peek",
            moduleID: "diagnostic",
            priority: .deviceOrPower,
            kind: .systemNotice(
                title: "Perch Ready",
                detail: viewModel.layout?.displayName ?? "No display",
                symbolName: "sparkles"
            ),
            prefersPeek: true,
            peekDuration: 3.0,
            expiresAt: now.addingTimeInterval(3.0),
            timestamp: now
        )
        applyStateMutation { $0.publish(event, now: now) }
    }

    private func toggleLaunchAtLoginFromMenu() {
        let target = !LaunchAtLogin.snapshot().isEnabled
        do {
            _ = try LaunchAtLogin.setEnabled(target)
        } catch {
            PerchLog.app.error("Launch at login toggle failed: \(error.localizedDescription, privacy: .public)")
            openSettings()
        }
    }

    private func handleSettingsChanged() {
        viewModel.showIdlePillOnNotchless = settings.showIdlePillOnNotchless
        syncReduceMotion()
        geometryMonitor.refreshDisplayState(reason: "settingsChanged")
        moduleHost.reconcile(with: settings)
        syncWindowVisibilityAndTracking()
    }

    private func syncReduceMotion() {
        viewModel.reduceMotion = settings.alwaysReduceMotion || systemReduceMotion
    }

    private func menuBarStatusLine() -> String {
        guard let layout = viewModel.layout else {
            return "Perch · No Display"
        }
        let mode = layout.hasNotch ? "Notch" : "Pill"
        return "Perch · \(layout.displayName) (\(mode))"
    }

    private func openSettings() {
        if let existing = settingsWindow {
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let content = SettingsView(
            settings: settings,
            initialLaunchAtLogin: LaunchAtLogin.snapshot(),
            onToggleLaunchAtLogin: { enabled in
                try LaunchAtLogin.setEnabled(enabled)
            },
            onPreviewPeek: { [weak self] in
                self?.triggerPreviewPeek()
            }
        )

        let hosting = NSHostingController(rootView: content)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Perch Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self

        self.settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let closed = notification.object as? NSWindow, closed === settingsWindow {
            // Release Settings UI immediately when dismissed to keep idle memory footprint low.
            settingsWindow = nil
        }
    }
}
