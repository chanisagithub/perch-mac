import AppKit
import OSLog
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

/// Central owner connecting `ScreenGeometryMonitor`, `IslandStateMachine`, `IslandWindow`,
/// `HoverTriggerWindow`, `ModuleHost`, `MenuBarController`, and the lazily allocated Settings window.
@MainActor
final class AppCoordinator: NSObject, NSWindowDelegate {
    private let settings: SettingsStore
    private var stateMachine = IslandStateMachine()
    private let viewModel: IslandViewModel
    private var moduleHost: ModuleHost!
    private var geometryMonitor: ScreenGeometryMonitor!
    private var menuBarController: MenuBarController!

    private var islandWindow: IslandWindow?
    private var hoverTriggerWindow: HoverTriggerWindow?
    private var containerView: PassthroughContainerView<IslandRootView>?
    private(set) var settingsWindow: NSWindow?

    private var systemReduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var systemReduceTransparency: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    private var lastDisplayPreference: DisplayPreference
    private var lastHideInFullScreenOnNotchless: Bool
    private var lastWeatherUseCurrentLocation: Bool
    private var lastWeatherCity: String
    private var lastBottomCornerRadius: Int
    private var lastNotificationGlowConfig: NotificationGlowModule.Configuration
    private var lastPresentation: IslandPresentationState = .compact
    private var lastPrimaryAgentKind: CodingAgentKind?
    private var lastMediaPlaybackIdentity: String?
    private var agentIconTask: Task<Void, Never>?
    private var hoverWorkItem: DispatchWorkItem?
    private var deadlineWorkItem: DispatchWorkItem?
    private var previewGlowWorkItem: DispatchWorkItem?
    private var isStarted: Bool = false

    override init() {
        let store = SettingsStore()
        self.settings = store
        self.lastDisplayPreference = store.displayPreference
        self.lastHideInFullScreenOnNotchless = store.hideInFullScreenOnNotchless
        self.lastWeatherUseCurrentLocation = store.weatherUseCurrentLocation
        self.lastWeatherCity = store.weatherCity
        self.lastBottomCornerRadius = store.bottomCornerRadius
        self.lastNotificationGlowConfig = store.notificationGlowConfiguration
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

        viewModel.onTogglePin = { [weak self] in
            self?.togglePinnedExpanded()
        }
        viewModel.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        viewModel.onDismissEvent = { [weak self] eventID in
            self?.applyStateMutation { $0.revoke(eventID: eventID, now: Date()) }
        }
        viewModel.onMediaCommand = { [weak self] command in
            self?.dispatchMediaCommand(command)
        }
        viewModel.onDismissAgentSession = { [weak self] sessionID in
            self?.dismissAgentSession(id: sessionID)
        }
        viewModel.onOpenNotificationApp = { [weak self] bundleID in
            self?.openNotificationApp(bundleID: bundleID)
        }
        viewModel.onDismissNotificationGlow = { [weak self] bundleID in
            self?.dismissNotificationGlow(bundleID: bundleID)
        }
        viewModel.onClearAllNotificationGlows = { [weak self] in
            self?.clearAllNotificationGlows()
        }

        registerModules()

        settings.onChange = { [weak self] in
            self?.handleSettingsChanged()
        }
    }

    private func registerModules() {
        moduleHost.register(ModuleDescriptor(
            id: NowPlayingModule.moduleID,
            displayName: "Now Playing",
            isEnabled: { $0.enableNowPlaying },
            makeInstance: { [weak self] in
                NowPlayingModule(
                    provider: MediaRemoteAdapterProvider(),
                    peekOnTrackChange: { [weak self] in self?.settings.peekOnTrackChange ?? true },
                    onViewStateChanged: { [weak self] mediaState in
                        guard let self else { return }
                        self.viewModel.nowPlaying = mediaState
                        self.moduleHost
                            .runningModule(id: LyricsModule.moduleID, as: LyricsModule.self)?
                            .handleNowPlayingChanged(mediaState)
                        let playbackIdentity = mediaState.map { "\($0.track.bundleIdentifier)|\($0.track.isPlaying)" }
                        if playbackIdentity != self.lastMediaPlaybackIdentity {
                            self.lastMediaPlaybackIdentity = playbackIdentity
                            self.geometryMonitor.notifyMediaActivityChanged()
                        }
                    },
                    onHealthChanged: { [weak self] health in
                        self?.viewModel.mediaProviderHealth = health
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: CodingAgentsModule.moduleID,
            displayName: "Coding Agents",
            isEnabled: { $0.enableCodingAgents },
            makeInstance: { [weak self] in
                CodingAgentsModule(
                    server: AgentHookServer(),
                    onSessionsChanged: { [weak self] sessions in
                        self?.viewModel.agentSessions = sessions
                        self?.syncPrimaryAgentAppIcon(sessions.first?.agent)
                    },
                    onHealthChanged: { [weak self] health in
                        self?.viewModel.agentListenerHealth = health
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: PowerDevicesModule.moduleID,
            displayName: "Power & Devices",
            isEnabled: { $0.enablePowerAndDevices },
            makeInstance: { [weak self] in
                PowerDevicesModule(
                    shouldShowVolumePeek: { [weak self] in self?.settings.showVolumePeek ?? true },
                    onBatteryChanged: { [weak self] battery in
                        self?.viewModel.battery = battery
                    },
                    onVolumeChanged: { [weak self] volume in
                        self?.viewModel.volume = volume
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: LyricsModule.moduleID,
            displayName: "Synced Lyrics",
            isEnabled: { $0.enableLyrics },
            makeInstance: { [weak self] in
                LyricsModule(
                    onActiveLyricChanged: { [weak self] lyric in
                        self?.viewModel.activeLyric = lyric
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: WeatherModule.moduleID,
            displayName: "Weather",
            isEnabled: { $0.enableWeather },
            makeInstance: { [weak self] in
                let store = self?.settings ?? SettingsStore()
                return WeatherModule(
                    settings: store,
                    onStatusChanged: { [weak self] status in
                        self?.viewModel.weatherStatus = status
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: RoundedCornersModule.moduleID,
            displayName: "Rounded Bottom Corners",
            isEnabled: { $0.enableRoundedBottomCorners },
            makeInstance: { [weak self] in
                RoundedCornersModule(
                    radiusProvider: { [weak self] in CGFloat(self?.settings.bottomCornerRadius ?? 12) }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: NotificationGlowModule.moduleID,
            displayName: "Notification Glow",
            isEnabled: { $0.enableNotificationGlow },
            makeInstance: { [weak self] in
                NotificationGlowModule(
                    configurationProvider: { [weak self] in
                        self?.settings.notificationGlowConfiguration ?? NotificationGlowModule.Configuration(
                            scope: .selectedApps,
                            watchedApps: [],
                            style: .pulse,
                            intensity: .balanced,
                            pulseDuration: 5.0,
                            keepUntilOpened: true,
                            enableHaptic: false
                        )
                    },
                    onViewStateChanged: { [weak self] glowState in
                        self?.cancelPreviewGlowWork()
                        self?.viewModel.notificationGlow = glowState
                    },
                    onHealthChanged: { [weak self] health in
                        self?.viewModel.notificationGlowHealth = health
                    },
                    onAppIconResolved: { [weak self] bundleID, image in
                        self?.viewModel.setNotificationAppIcon(image, forBundleIdentifier: bundleID)
                    },
                    onTriggerHaptic: { [weak self] in
                        self?.performHaptic(.peek)
                    }
                )
            }
        ))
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
                hasActiveNotificationGlow: { [weak self] in self?.viewModel.hasActiveNotificationGlow ?? false },
                onToggleExpand: { [weak self] in self?.togglePinnedExpanded() },
                onToggleHidden: { [weak self] in self?.toggleUserHidden() },
                onPreviewPeek: { [weak self] in self?.triggerPreviewPeek() },
                onPreviewNotificationGlow: { [weak self] in self?.triggerPreviewNotificationGlow() },
                onClearNotificationGlow: { [weak self] in self?.clearAllNotificationGlows() },
                onToggleLaunchAtLogin: { [weak self] in self?.toggleLaunchAtLoginFromMenu() },
                onOpenSettings: { [weak self] in self?.openSettings() },
                onQuit: { NSApp.terminate(nil) }
            )
        )

        geometryMonitor.start()
        moduleHost.reconcile(with: settings)
        syncModuleVisibility()
    }

    func terminate() {
        guard isStarted else { return }
        isStarted = false

        PerchLog.app.info("Shutting down Perch coordinator")

        cancelHoverWork()
        cancelDeadlineWork()
        cancelPreviewGlowWork()
        agentIconTask?.cancel()
        agentIconTask = nil
        moduleHost.stopAll()
        geometryMonitor.stop()

        settingsWindow?.delegate = nil
        settingsWindow?.close()
        settingsWindow = nil

        hoverTriggerWindow?.orderOut(nil)
        hoverTriggerWindow = nil

        islandWindow?.orderOut(nil)
        islandWindow = nil
        containerView = nil

        menuBarController?.teardown()
        menuBarController = nil
    }

    // MARK: - Window & Layout

    private func ensureWindows(for layout: IslandScreenLayout) {
        let allowInFullScreen = !settings.hideInFullScreenOnNotchless

        if let islandWindow {
            islandWindow.setAllowedInFullScreen(allowInFullScreen)
            islandWindow.applyScreenFrame(layout.windowFrame)
        } else {
            let panel = IslandWindow(contentRect: layout.windowFrame, allowInFullScreen: allowInFullScreen)
            let rootView = IslandRootView(model: viewModel)
            let container = PassthroughContainerView(
                rootView: rootView,
                frame: NSRect(origin: .zero, size: layout.windowFrame.size)
            )
            container.onHoverChanged = { [weak self] hovering in
                self?.handleExpandedHoverSignal(hovering)
            }

            panel.contentView = container
            panel.orderFrontRegardless()

            self.islandWindow = panel
            self.containerView = container
        }

        if let hoverTriggerWindow {
            hoverTriggerWindow.setAllowedInFullScreen(allowInFullScreen)
        } else {
            let trigger = HoverTriggerWindow(contentRect: layout.hoverTriggerFrame, allowInFullScreen: allowInFullScreen)
            trigger.onHoverChanged = { [weak self] hovering in
                self?.handleCompactHoverSignal(hovering)
            }
            self.hoverTriggerWindow = trigger
        }
    }

    private func handleLayoutChanged(_ layout: IslandScreenLayout?) {
        viewModel.layout = layout

        guard let layout else {
            applyStateMutation { $0.addSuppression(.noScreen, now: Date()) }
            islandWindow?.orderOut(nil)
            hoverTriggerWindow?.updateTrigger(frame: .zero, active: false)
            return
        }

        ensureWindows(for: layout)
        applyStateMutation { $0.removeSuppression(.noScreen, now: Date()) }
        syncWindowVisibilityAndTracking()
    }

    private func syncWindowVisibilityAndTracking() {
        guard let layout = viewModel.layout,
              let islandWindow,
              let containerView,
              let hoverTriggerWindow else { return }

        let snapshot = stateMachine.snapshot

        switch snapshot.presentation {
        case .hidden:
            containerView.updateInteractiveArea(interactiveRect: .zero, trackingRect: .zero, isSuppressed: true)
            if islandWindow.isVisible {
                islandWindow.orderOut(nil)
            }
            hoverTriggerWindow.updateTrigger(frame: layout.hoverTriggerFrame, active: false)

        case .compact, .peek:
            // Keep IslandWindow completely click-through while collapsed or peeking so every
            // menu bar item and app window outside the physical notch / pill stays clickable.
            containerView.updateInteractiveArea(interactiveRect: .zero, trackingRect: .zero, isSuppressed: true)
            if !islandWindow.isVisible {
                islandWindow.orderFrontRegardless()
            }
            hoverTriggerWindow.updateTrigger(frame: layout.hoverTriggerFrame, active: true)

        case .expanded:
            hoverTriggerWindow.updateTrigger(frame: layout.hoverTriggerFrame, active: false)
            if !islandWindow.isVisible {
                islandWindow.orderFrontRegardless()
            }
            let islandRect = layout.islandRectInWindow(
                for: .expanded,
                hasActiveEvent: snapshot.activeEvent != nil
            )
            let trackingRect = CGRect(
                x: islandRect.minX - 10,
                y: islandRect.minY - 10,
                width: islandRect.width + 20,
                height: islandRect.height + 10
            )
            containerView.updateInteractiveArea(
                interactiveRect: islandRect,
                trackingRect: trackingRect,
                isSuppressed: false
            )
        }
    }

    // MARK: - Hover & State Transitions

    private func handleCompactHoverSignal(_ hovering: Bool) {
        cancelHoverWork()

        guard hovering, stateMachine.presentation != .expanded else { return }
        let delay = settings.hoverDelay
        let work = DispatchWorkItem { [weak self] in
            self?.applyStateMutation { $0.setHovering(true, now: Date()) }
        }
        hoverWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func handleExpandedHoverSignal(_ hovering: Bool) {
        cancelHoverWork()

        if hovering {
            // Cursor re-entered the expanded card before grace delay elapsed; keep open.
            return
        }

        guard stateMachine.presentation == .expanded else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.applyStateMutation { $0.setHovering(false, now: Date()) }
        }
        hoverWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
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
            let animation = IslandMotion.transitionAnimation(
                for: snapshot.presentation,
                reduceMotion: viewModel.reduceMotion
            )
            withAnimation(animation) {
                viewModel.snapshot = snapshot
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
        let snapshot = stateMachine.snapshot
        let progressVisible = (snapshot.presentation == .expanded)
            && !snapshot.isSuppressed
            && (snapshot.activeEvent?.id == NowPlayingModule.eventID)

        moduleHost
            .runningModule(id: NowPlayingModule.moduleID, as: NowPlayingModule.self)?
            .setProgressVisible(progressVisible)

        let hideCorners = snapshot.suppressionReasons.contains(.systemAsleep)
            || snapshot.suppressionReasons.contains(.screenLocked)
        moduleHost
            .runningModule(id: RoundedCornersModule.moduleID, as: RoundedCornersModule.self)?
            .setSuppressed(hideCorners)
        moduleHost
            .runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self)?
            .setSuppressed(hideCorners)
    }

    private func dispatchMediaCommand(_ command: MediaCommand) {
        moduleHost
            .runningModule(id: NowPlayingModule.moduleID, as: NowPlayingModule.self)?
            .send(command)
    }

    private func dismissAgentSession(id: String) {
        moduleHost
            .runningModule(id: CodingAgentsModule.moduleID, as: CodingAgentsModule.self)?
            .dismissSession(id: id)
    }

    private func openNotificationApp(bundleID: String) {
        if let module = moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self) {
            module.openApp(bundleIdentifier: bundleID)
            return
        }
        clearAllNotificationGlows()
    }

    private func dismissNotificationGlow(bundleID: String) {
        if let module = moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self) {
            module.dismissApp(bundleIdentifier: bundleID)
            return
        }
        clearAllNotificationGlows()
    }

    private func clearAllNotificationGlows() {
        cancelPreviewGlowWork()
        if let module = moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self) {
            module.dismissAll()
        } else {
            viewModel.notificationGlow = nil
        }
    }

    private func recheckNotificationGlowPermission() {
        moduleHost
            .runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self)?
            .recheckPermission()
    }

    private func triggerPreviewNotificationGlow(
        bundleIdentifier: String? = nil,
        appName: String? = nil,
        customColor: GlowRGBColor? = nil
    ) {
        let fallbackRule = settings.watchedNotificationApps.first(where: \.isEnabled)
            ?? settings.watchedNotificationApps.first
        let targetBundleID = bundleIdentifier ?? fallbackRule?.bundleIdentifier ?? "com.apple.MobileSMS"
        let targetAppName = appName ?? fallbackRule?.displayName ?? "Messages"
        let targetCustomColor = customColor ?? fallbackRule?.customColor

        if let module = moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self) {
            module.triggerPreview(
                bundleIdentifier: targetBundleID,
                appName: targetAppName,
                customColor: targetCustomColor
            )
            return
        }

        // Allow instant visual preview even while Notification Glow module is turned off.
        let duration = TimeInterval(settings.notificationGlowDurationSeconds)
        let style = settings.notificationGlowStyle
        let intensity = settings.notificationGlowIntensity

        Task { [weak self] in
            let resolvedColor: GlowRGBColor
            if let targetCustomColor {
                resolvedColor = targetCustomColor
            } else {
                let rgb = await AppIconResolver.shared.glowColor(forBundleIdentifier: targetBundleID)
                resolvedColor = GlowRGBColor(rgb: rgb)
            }
            let cgIcon = await AppIconResolver.shared.icon(forBundleIdentifier: targetBundleID)

            await MainActor.run {
                guard let self else { return }
                if let cgIcon {
                    let nsImage = NSImage(cgImage: cgIcon, size: NSSize(width: cgIcon.width, height: cgIcon.height))
                    self.viewModel.setNotificationAppIcon(nsImage, forBundleIdentifier: targetBundleID)
                }

                let now = Date()
                let endsAt = now.addingTimeInterval(duration)
                let previewItem = ActiveNotificationGlow(
                    bundleIdentifier: targetBundleID,
                    appName: targetAppName,
                    color: resolvedColor,
                    count: 1,
                    receivedAt: now,
                    pulseEndsAt: endsAt,
                    expiresAt: endsAt,
                    isPreview: true
                )
                self.viewModel.notificationGlow = NotificationGlowViewState(
                    activeItems: [previewItem],
                    phase: .pulsing,
                    style: style,
                    intensity: intensity,
                    pulseToken: UUID()
                )

                self.cancelPreviewGlowWork()
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    if self.viewModel.notificationGlow?.primary?.isPreview == true {
                        self.viewModel.notificationGlow = nil
                    }
                    self.previewGlowWorkItem = nil
                }
                self.previewGlowWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
            }
        }
    }

    private func cancelPreviewGlowWork() {
        previewGlowWorkItem?.cancel()
        previewGlowWorkItem = nil
    }

    private func runMediaSelfTest() async -> Bool {
        if let active = moduleHost.runningModule(id: NowPlayingModule.moduleID, as: NowPlayingModule.self) {
            return await active.runSelfTest()
        }
        let ephemeral = MediaRemoteAdapterProvider()
        return await ephemeral.runSelfTest()
    }

    private func performHaptic(_ kind: IslandTransitionEffect.HapticKind) {
        guard settings.enableHaptics else { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern = (kind == .expand) ? .levelChange : .generic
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
        viewModel.temperatureUnit = settings.weatherTemperatureUnit
        viewModel.matchActiveAppAppearance = settings.matchActiveAppAppearance
        viewModel.enableLiquidGlass = settings.enableLiquidGlass
        syncReduceMotion()

        let displaySettingsChanged =
            settings.displayPreference != lastDisplayPreference ||
            settings.hideInFullScreenOnNotchless != lastHideInFullScreenOnNotchless

        if displaySettingsChanged {
            lastDisplayPreference = settings.displayPreference
            lastHideInFullScreenOnNotchless = settings.hideInFullScreenOnNotchless
            let allowInFullScreen = !settings.hideInFullScreenOnNotchless
            islandWindow?.setAllowedInFullScreen(allowInFullScreen)
            hoverTriggerWindow?.setAllowedInFullScreen(allowInFullScreen)
            geometryMonitor.refreshDisplayState(reason: "settingsChanged")
        }

        let weatherConfigChanged =
            settings.weatherUseCurrentLocation != lastWeatherUseCurrentLocation ||
            settings.weatherCity != lastWeatherCity
        if weatherConfigChanged {
            lastWeatherUseCurrentLocation = settings.weatherUseCurrentLocation
            lastWeatherCity = settings.weatherCity
        }

        let cornerRadiusChanged = settings.bottomCornerRadius != lastBottomCornerRadius
        if cornerRadiusChanged {
            lastBottomCornerRadius = settings.bottomCornerRadius
        }

        let currentGlowConfig = settings.notificationGlowConfiguration
        let notificationGlowConfigChanged = currentGlowConfig != lastNotificationGlowConfig
        if notificationGlowConfigChanged {
            lastNotificationGlowConfig = currentGlowConfig
        }

        moduleHost.reconcile(with: settings)

        if let lyrics = moduleHost.runningModule(id: LyricsModule.moduleID, as: LyricsModule.self) {
            lyrics.handleNowPlayingChanged(viewModel.nowPlaying)
        }
        if weatherConfigChanged {
            moduleHost.runningModule(id: WeatherModule.moduleID, as: WeatherModule.self)?.handleConfigurationChanged()
        }
        if cornerRadiusChanged {
            moduleHost.runningModule(id: RoundedCornersModule.moduleID, as: RoundedCornersModule.self)?.rebuildCorners()
        }
        if notificationGlowConfigChanged {
            moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self)?.handleConfigurationChanged()
        }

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
                if let cgIcon {
                    self.viewModel.activeAgentAppIcon = NSImage(
                        cgImage: cgIcon,
                        size: NSSize(width: cgIcon.width, height: cgIcon.height)
                    )
                } else {
                    self.viewModel.activeAgentAppIcon = nil
                }
            }
        }
    }

    private func menuBarStatusLine() -> String {
        guard let layout = viewModel.layout else {
            return "Perch · No Display"
        }
        let mode = layout.hasNotch ? "Notch" : "Pill"
        return "Perch · \(layout.displayName) (\(mode))"
    }

    func openSettings() {
        // Collapse an unpinned hover expansion so IslandWindow never competes with Settings.
        if stateMachine.presentation == .expanded, !stateMachine.isPinnedExpanded {
            cancelHoverWork()
            applyStateMutation { $0.setHovering(false, now: Date()) }
        }

        if let existing = settingsWindow {
            bringSettingsWindowToFront(existing)
            return
        }

        let content = SettingsView(
            settings: settings,
            viewModel: viewModel,
            initialLaunchAtLogin: LaunchAtLogin.snapshot(),
            systemHapticsDisabled: TrackpadHapticsStatus.isSystemHapticsDisabled(),
            onToggleLaunchAtLogin: { enabled in
                try LaunchAtLogin.setEnabled(enabled)
            },
            onPreviewPeek: { [weak self] in
                self?.triggerPreviewPeek()
            },
            onPreviewNotificationGlow: { [weak self] bundleID, appName, customColor in
                self?.triggerPreviewNotificationGlow(
                    bundleIdentifier: bundleID,
                    appName: appName,
                    customColor: customColor
                )
            },
            onClearNotificationGlow: { [weak self] in
                self?.clearAllNotificationGlows()
            },
            onRecheckNotificationPermission: { [weak self] in
                self?.recheckNotificationGlowPermission()
            },
            onRunMediaSelfTest: { [weak self] in
                await self?.runMediaSelfTest() ?? false
            }
        )

        let contentSize = NSSize(width: 500, height: 600)
        let hostingView = NSHostingView(rootView: content)
        hostingView.frame = NSRect(origin: .zero, size: contentSize)
        hostingView.autoresizingMask = [.width, .height]

        let window = SettingsWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Perch Settings"
        window.titlebarAppearsTransparent = true
        window.contentView = hostingView
        window.setContentSize(contentSize)
        window.contentMinSize = contentSize
        window.contentMaxSize = contentSize
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.center()
        window.delegate = self

        self.settingsWindow = window
        bringSettingsWindowToFront(window)
    }

    private func bringSettingsWindowToFront(_ window: NSWindow) {
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        true
    }

    func windowWillClose(_ notification: Notification) {
        if let closed = notification.object as? NSWindow, closed === settingsWindow {
            // Release Settings UI immediately when dismissed to keep idle memory footprint low.
            closed.delegate = nil
            settingsWindow = nil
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
