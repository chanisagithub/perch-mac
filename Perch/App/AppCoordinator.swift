import AppKit
import OSLog
import SwiftUI

/// Central owner connecting `ScreenGeometryMonitor`, `IslandStateMachine`, `IslandWindowController`,
/// `ModuleHost`, `MenuBarController`, and `SettingsWindowController`.
@MainActor
final class AppCoordinator: NSObject {
    private let settings: SettingsStore
    private var stateMachine = IslandStateMachine()
    private let viewModel: IslandViewModel
    private let windowController = IslandWindowController()
    private let settingsWindowController = SettingsWindowController()
    private let onboardingWindowController = OnboardingWindowController()
    private let glowPreviewController = NotificationGlowPreviewController()

    private var moduleHost: ModuleHost!
    private var shortcutsController: ShortcutsController!
    private var geometryMonitor: ScreenGeometryMonitor!
    private var menuBarController: MenuBarController?

    private var systemReduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var systemReduceTransparency: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    private var lastDisplayPreference: DisplayPreference
    private var lastIslandStylePreference: IslandStylePreference
    private var lastHideInFullScreenOnNotchless: Bool
    private var moduleConfigTracker: AppModuleRegistry.ConfigChangeTracker
    private var lastPresentation: IslandPresentationState = .compact
    private var isOutgoingShelfDragActive: Bool = false
    private var standaloneAirDropService: AirDropService?
    private var lastPrimaryAgentKind: CodingAgentKind?
    private var lastMediaPlaybackIdentity: String?
    private var agentIconTask: Task<Void, Never>?
    private var hoverWorkItem: DispatchWorkItem?
    private var deadlineWorkItem: DispatchWorkItem?
    private var isStarted: Bool = false

    var settingsWindow: NSWindow? {
        settingsWindowController.window
    }

    var onboardingWindow: NSWindow? {
        onboardingWindowController.window
    }

    override init() {
        let store = SettingsStore()
        self.settings = store
        self.lastDisplayPreference = store.displayPreference
        self.lastIslandStylePreference = store.islandStylePreference
        self.lastHideInFullScreenOnNotchless = store.hideInFullScreenOnNotchless
        self.moduleConfigTracker = AppModuleRegistry.ConfigChangeTracker(settings: store)

        self.viewModel = IslandViewModel(
            snapshot: IslandStateMachine().snapshot,
            layout: nil,
            reduceMotion: store.alwaysReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            showIdlePillOnNotchless: store.showIdlePillOnNotchless
        )
        self.viewModel.temperatureUnit = store.weatherTemperatureUnit
        self.viewModel.matchActiveAppAppearance = store.matchActiveAppAppearance
        self.viewModel.enableLiquidGlass = store.enableLiquidGlass
        self.viewModel.reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        super.init()

        self.moduleHost = ModuleHost { [weak self] moduleID, action in
            self?.handleModuleAction(moduleID: moduleID, action: action)
        }

        self.shortcutsController = ShortcutsController(
            onPublishAction: { [weak self] action in
                self?.handleModuleAction(moduleID: ShortcutsController.moduleID, action: action)
            },
            onTimerStateChanged: { [weak self] timerState in
                self?.viewModel.activeTimer = timerState
            }
        )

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
                onFullScreenChanged: { [weak self] suppressed in
                    self?.handleSuppression(reason: .fullScreenApp, active: suppressed)
                },
                onReduceMotionChanged: { [weak self] reduced in
                    self?.systemReduceMotion = reduced
                    self?.syncReduceMotion()
                },
                onReduceTransparencyChanged: { [weak self] reduced in
                    self?.systemReduceTransparency = reduced
                    self?.viewModel.reduceTransparency = reduced
                }
            )
        )

        bindViewModelActions()
        registerModules()

        settings.onChange = { [weak self] in
            self?.handleSettingsChanged()
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true

        PerchLog.app.info("Starting Perch coordinator")

        menuBarController = MenuBarController(
            actions: MenuBarController.Actions(
                statusLine: { [weak self] in self?.menuBarStatusLine() ?? "Perch" },
                isExpanded: { [weak self] in self?.stateMachine.presentation == .expanded },
                isUserHidden: { [weak self] in self?.stateMachine.suppressionReasons.contains(.userHidden) ?? false },
                hasActiveNotificationGlow: { [weak self] in self?.viewModel.hasActiveNotificationGlow ?? false },
                onToggleExpand: { [weak self] in self?.togglePinnedExpanded() },
                onToggleHidden: { [weak self] in self?.toggleUserHidden() },
                onSendViaAirDrop: { [weak self] in self?.openAirDropFilePicker() },
                onPreviewPeek: { [weak self] in self?.triggerPreviewPeek() },
                onPreviewNotificationGlow: { [weak self] in self?.triggerPreviewNotificationGlow() },
                onClearNotificationGlow: { [weak self] in self?.clearAllNotificationGlows() },
                onToggleLaunchAtLogin: { [weak self] in self?.toggleLaunchAtLoginFromMenu() },
                onOpenOnboarding: { [weak self] in self?.openOnboarding() },
                onOpenSettings: { [weak self] in self?.openSettings() },
                onQuit: { NSApp.terminate(nil) }
            )
        )

        geometryMonitor.start()
        moduleHost.reconcile(with: settings)
        ShortcutsActionBridge.shared.attach { [weak self] command in
            self?.shortcutsController.handle(command) ?? false
        }
        syncModuleVisibility()

        if !settings.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.isStarted, !self.settings.hasCompletedOnboarding else { return }
                self.openOnboarding()
            }
        }
    }

    func terminate() {
        guard isStarted else { return }
        isStarted = false

        PerchLog.app.info("Shutting down Perch coordinator")

        cancelHoverWork()
        cancelDeadlineWork()
        glowPreviewController.cancel()
        agentIconTask?.cancel()
        agentIconTask = nil

        ShortcutsActionBridge.shared.detach()
        shortcutsController.teardown()
        moduleHost.stopAll()
        standaloneAirDropService?.cancelPending()
        standaloneAirDropService = nil
        geometryMonitor.stop()

        onboardingWindowController.close()
        settingsWindowController.close()
        windowController.teardown()

        menuBarController?.teardown()
        menuBarController = nil
    }

    // MARK: - Registration & ViewModel Binding

    private func registerModules() {
        AppModuleRegistry.registerAll(
            in: moduleHost,
            settings: settings,
            viewModel: viewModel,
            hooks: AppModuleRegistry.Hooks(
                onMediaPlaybackIdentityChanged: { [weak self] identity in
                    guard let self, identity != self.lastMediaPlaybackIdentity else { return }
                    self.lastMediaPlaybackIdentity = identity
                    self.geometryMonitor.notifyMediaActivityChanged()
                },
                onPrimaryAgentChanged: { [weak self] agent in
                    self?.syncPrimaryAgentAppIcon(agent)
                },
                onNotificationGlowUpdated: { [weak self] glowState in
                    self?.glowPreviewController.cancel()
                    self?.viewModel.notificationGlow = glowState
                },
                onDropModeChanged: { [weak self] active in
                    self?.handleDropModeChanged(active)
                },
                onShelfItemsUpdated: { [weak self] items, revision in
                    guard let self else { return }
                    self.viewModel.shelfItems = items
                    self.viewModel.shelfThumbnailRevision = revision
                    if items.isEmpty {
                        self.viewModel.shelfTabOverride = nil
                    }
                    self.syncModuleVisibility()
                },
                onTriggerHaptic: { [weak self] kind in
                    self?.performHaptic(kind)
                }
            )
        )
    }

    private func bindViewModelActions() {
        viewModel.onTogglePin = { [weak self] in self?.togglePinnedExpanded() }
        viewModel.onOpenSettings = { [weak self] in self?.openSettings() }
        viewModel.onDismissEvent = { [weak self] id in
            self?.applyStateMutation { $0.revoke(eventID: id, now: Date()) }
        }
        viewModel.onToggleTimerPause = { [weak self] in
            self?.shortcutsController.togglePauseResume()
        }
        viewModel.onAddTimerMinute = { [weak self] in
            self?.shortcutsController.addOneMinute()
        }
        viewModel.onStopTimer = { [weak self] in
            _ = self?.shortcutsController.stopTimer()
        }
        AppModuleRegistry.bindModuleActions(
            viewModel: viewModel,
            moduleHost: moduleHost,
            onClearAllNotificationGlows: { [weak self] in self?.clearAllNotificationGlows() },
            onToggleShelfTab: { [weak self] in self?.toggleShelfTab() },
            onOutgoingShelfDragChanged: { [weak self] active in self?.handleOutgoingShelfDragChanged(active) }
        )
    }

    // MARK: - Window & Layout

    private func handleLayoutChanged(_ layout: IslandScreenLayout?) {
        viewModel.layout = layout
        moduleHost
            .runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?
            .handleLayoutChanged(layout)

        guard let layout else {
            applyStateMutation { $0.addSuppression(.noScreen, now: Date()) }
            windowController.hideForMissingScreen()
            return
        }

        windowController.ensureWindows(
            for: layout,
            viewModel: viewModel,
            allowInFullScreen: !settings.hideInFullScreenOnNotchless,
            callbacks: IslandWindowController.Callbacks(
                onCompactHoverChanged: { [weak self] hovering in
                    self?.handleCompactHoverSignal(hovering)
                },
                onExpandedHoverChanged: { [weak self] hovering in
                    self?.handleExpandedHoverSignal(hovering)
                },
                dropDestination: DropDestinationView.Callbacks(
                    onDragEntered: { [weak self] target in
                        self?.moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.handleWindowDragEntered(target: target)
                    },
                    onDragUpdated: { [weak self] target in
                        self?.moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.handleWindowDragUpdated(target: target)
                    },
                    onDragExited: { [weak self] in
                        self?.moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.handleWindowDragExited()
                    },
                    onDragEnded: { [weak self] in
                        self?.moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.handleWindowDragEnded()
                    },
                    onPerformDrop: { [weak self] pasteboard, target in
                        self?.moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.handlePerformDrop(pasteboard: pasteboard, target: target) ?? false
                    }
                )
            )
        )
        applyStateMutation { $0.removeSuppression(.noScreen, now: Date()) }
        syncWindowVisibilityAndTracking()
    }

    private func syncWindowVisibilityAndTracking() {
        windowController.sync(
            layout: viewModel.layout,
            snapshot: stateMachine.snapshot,
            defaultAllowInFullScreen: !settings.hideInFullScreenOnNotchless
        )
    }

    // MARK: - State Machine & Hover Transitions

    private func handleCompactHoverSignal(_ hovering: Bool) {
        cancelHoverWork()
        guard hovering,
              stateMachine.presentation != .expanded,
              stateMachine.presentation != .dropMode,
              !isOutgoingShelfDragActive else { return }

        let work = DispatchWorkItem { [weak self] in
            self?.applyStateMutation { $0.setHovering(true, now: Date()) }
        }
        hoverWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.hoverDelay, execute: work)
    }

    private func handleExpandedHoverSignal(_ hovering: Bool) {
        cancelHoverWork()
        if hovering { return }
        guard stateMachine.presentation == .expanded, !isOutgoingShelfDragActive else { return }

        let work = DispatchWorkItem { [weak self] in
            self?.applyStateMutation { $0.setHovering(false, now: Date()) }
        }
        hoverWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
    }

    private func handleDropModeChanged(_ active: Bool) {
        if active { cancelHoverWork() }
        applyStateMutation { $0.setDropMode(active, now: Date()) }
    }

    private func handleOutgoingShelfDragChanged(_ active: Bool) {
        isOutgoingShelfDragActive = active
        moduleHost
            .runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?
            .setOutgoingShelfDragActive(active)

        if !active, stateMachine.presentation == .expanded, !stateMachine.isPinnedExpanded,
           let layout = viewModel.layout {
            let expandedScreenRect = layout
                .islandRectInWindow(for: .expanded, hasActiveEvent: stateMachine.snapshot.activeEvent != nil)
                .offsetBy(dx: layout.windowFrame.minX, dy: layout.windowFrame.minY)
            if !expandedScreenRect.insetBy(dx: -10, dy: -10).contains(NSEvent.mouseLocation) {
                applyStateMutation { $0.setHovering(false, now: Date()) }
            }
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
        let previousPresentation = lastPresentation
        lastPresentation = snapshot.presentation

        if effect.presentationChanged || effect.activeEventChanged {
            viewModel.previousPresentation = previousPresentation
            let animation = IslandMotion.transitionAnimation(
                for: snapshot.presentation,
                from: previousPresentation,
                reduceMotion: viewModel.reduceMotion
            )
            withAnimation(animation) {
                viewModel.snapshot = snapshot
            }
            if snapshot.presentation != .expanded {
                viewModel.shelfTabOverride = nil
            }
            syncWindowVisibilityAndTracking()
        } else {
            viewModel.snapshot = snapshot
        }

        if snapshot.presentation == .expanded, previousPresentation != .expanded {
            moduleHost
                .runningModule(id: WeatherModule.moduleID, as: WeatherModule.self)?
                .handleIslandViewed()
        }

        syncModuleVisibility()

        if let haptic = effect.triggerHaptic {
            performHaptic(haptic)
        }
        scheduleNextDeadline(effect.nextDeadline, now: now)
    }

    private func syncModuleVisibility() {
        AppModuleRegistry.syncVisibility(
            moduleHost: moduleHost,
            snapshot: stateMachine.snapshot,
            viewModel: viewModel
        )
    }

    private func performHaptic(_ kind: IslandTransitionEffect.HapticKind) {
        guard settings.enableHaptics else { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern = switch kind {
        case .expand: .levelChange
        case .peek: .generic
        case .targetHover: .alignment
        }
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

    private func toggleShelfTab() {
        guard !viewModel.shelfItems.isEmpty else {
            viewModel.shelfTabOverride = nil
            syncModuleVisibility()
            return
        }
        viewModel.shelfTabOverride = !viewModel.isShelfEffectivelyVisible
        syncModuleVisibility()
    }

    private func openAirDropFilePicker() {
        if let module = moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self) {
            module.openFilePickerAndSendViaAirDrop()
            return
        }

        let tempStorage = DropTempStorage()
        switch AirDropFilePicker.present(tempStorage: tempStorage, shelfExpiryInterval: settings.shelfExpiryInterval) {
        case .cancelled:
            return
        case let .failed(event):
            applyStateMutation { $0.publish(event, now: Date()) }
        case let .selected(selection):
            let service = standaloneAirDropService ?? AirDropService(tempStorage: tempStorage)
            standaloneAirDropService = service
            let sourceFrame = viewModel.layout.map { DropZoneGeometry.targetScreenFrame(for: .airDrop, in: $0) } ?? .zero
            let anchorFrame = viewModel.layout.map { DropZoneGeometry.airDropAnchorFrame(for: $0) }
            service.send(
                items: selection.items,
                sourceFrame: sourceFrame,
                anchorFrame: anchorFrame,
                previousFrontmostApp: selection.previousFrontmostApp
            ) { [weak self] outcome in
                guard let self else { return }
                self.standaloneAirDropService = nil
                if let event = AirDropFilePicker.feedbackEvent(for: outcome) {
                    self.applyStateMutation { $0.publish(event, now: Date()) }
                }
            }
        }
    }

    private func clearAllNotificationGlows() {
        glowPreviewController.cancel()
        if let module = moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self) {
            module.dismissAll()
        } else {
            viewModel.notificationGlow = nil
        }
    }

    private func triggerPreviewNotificationGlow(
        bundleIdentifier: String? = nil,
        appName: String? = nil,
        customColor: GlowRGBColor? = nil
    ) {
        glowPreviewController.triggerPreview(
            settings: settings,
            viewModel: viewModel,
            runningModule: moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self),
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            customColor: customColor
        )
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

    private func runMediaSelfTest() async -> Bool {
        if let active = moduleHost.runningModule(id: NowPlayingModule.moduleID, as: NowPlayingModule.self) {
            return await active.runSelfTest()
        }
        return await MediaRemoteAdapterProvider().runSelfTest()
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
        viewModel.temperatureUnit = settings.weatherTemperatureUnit
        viewModel.matchActiveAppAppearance = settings.matchActiveAppAppearance
        viewModel.enableLiquidGlass = settings.enableLiquidGlass
        syncReduceMotion()

        let displayChanged =
            settings.displayPreference != lastDisplayPreference ||
            settings.islandStylePreference != lastIslandStylePreference ||
            settings.hideInFullScreenOnNotchless != lastHideInFullScreenOnNotchless
        if displayChanged {
            lastDisplayPreference = settings.displayPreference
            lastIslandStylePreference = settings.islandStylePreference
            lastHideInFullScreenOnNotchless = settings.hideInFullScreenOnNotchless
            windowController.setAllowedInFullScreen(!settings.hideInFullScreenOnNotchless)
            geometryMonitor.refreshDisplayState(reason: "settingsChanged")
        }

        moduleConfigTracker.reconcileModules(
            in: moduleHost,
            settings: settings,
            nowPlaying: viewModel.nowPlaying
        )

        syncModuleVisibility()
    }

    private func syncReduceMotion() {
        viewModel.reduceMotion = settings.alwaysReduceMotion || systemReduceMotion
    }

    private func syncPrimaryAgentAppIcon(_ agent: CodingAgentKind?) {
        guard agent != lastPrimaryAgentKind else { return }
        lastPrimaryAgentKind = agent
        agentIconTask?.cancel()
        agentIconTask = nil

        guard let agent else {
            viewModel.activeAgentAppIcon = nil
            return
        }

        let bundleID = AppAppearanceResolver.preferredBundleIdentifier(for: agent)
        agentIconTask = Task { [weak self] in
            let cgIcon = await AppIconResolver.shared.icon(forBundleIdentifier: bundleID)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.lastPrimaryAgentKind == agent else { return }
                self.viewModel.activeAgentAppIcon = cgIcon.map {
                    NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height))
                }
            }
        }
    }

    private func menuBarStatusLine() -> String {
        guard let layout = viewModel.layout else {
            return "Perch · No Display"
        }
        return "Perch · \(layout.displayName) (\(layout.geometryModeLabel))"
    }

    func openSettings() {
        if stateMachine.presentation == .expanded, !stateMachine.isPinnedExpanded {
            cancelHoverWork()
            applyStateMutation { $0.setHovering(false, now: Date()) }
        }

        settingsWindowController.open(
            settings: settings,
            viewModel: viewModel,
            callbacks: SettingsWindowController.Callbacks(
                onToggleLaunchAtLogin: { enabled in
                    try LaunchAtLogin.setEnabled(enabled)
                },
                onPreviewPeek: { [weak self] in self?.triggerPreviewPeek() },
                onPreviewNotificationGlow: { [weak self] bundleID, appName, customColor in
                    self?.triggerPreviewNotificationGlow(
                        bundleIdentifier: bundleID,
                        appName: appName,
                        customColor: customColor
                    )
                },
                onClearNotificationGlow: { [weak self] in self?.clearAllNotificationGlows() },
                onRecheckNotificationPermission: { [weak self] in
                    self?.moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self)?.recheckPermission()
                },
                onSendViaAirDrop: { [weak self] in self?.openAirDropFilePicker() },
                onClearShelf: { [weak self] in
                    self?.moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.clearShelf()
                },
                onOpenOnboarding: { [weak self] in
                    self?.openOnboarding()
                },
                onRunMediaSelfTest: { [weak self] in
                    await self?.runMediaSelfTest() ?? false
                }
            )
        )
    }

    func openOnboarding() {
        if stateMachine.presentation == .expanded, !stateMachine.isPinnedExpanded {
            cancelHoverWork()
            applyStateMutation { $0.setHovering(false, now: Date()) }
        }

        onboardingWindowController.open(
            settings: settings,
            viewModel: viewModel,
            callbacks: OnboardingWindowController.Callbacks(
                onToggleLaunchAtLogin: { enabled in
                    try LaunchAtLogin.setEnabled(enabled)
                },
                onPreviewPeek: { [weak self] in self?.triggerPreviewPeek() },
                onPreviewNotificationGlow: { [weak self] in
                    self?.triggerPreviewNotificationGlow()
                },
                onRecheckNotificationPermission: { [weak self] in
                    self?.moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self)?.recheckPermission()
                },
                onOpenSettings: { [weak self] in self?.openSettings() },
                onCompleted: { [weak self] in
                    self?.settings.hasCompletedOnboarding = true
                }
            )
        )
    }
}
