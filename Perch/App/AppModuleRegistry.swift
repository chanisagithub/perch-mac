import AppKit
import Foundation

/// Central registration and visibility sync for all `IslandModule` feature descriptors.
/// Keeps `AppCoordinator` free of per-module factory boilerplate as features grow.
@MainActor
enum AppModuleRegistry {
    struct Hooks {
        var onMediaPlaybackIdentityChanged: @MainActor (String?) -> Void
        var onPrimaryAgentChanged: @MainActor (CodingAgentKind?) -> Void
        var onNotificationGlowUpdated: @MainActor (NotificationGlowViewState?) -> Void
        var onDropModeChanged: @MainActor (Bool) -> Void
        var onShelfItemsUpdated: @MainActor ([DropItem], Int) -> Void
        var onTriggerHaptic: @MainActor (IslandTransitionEffect.HapticKind) -> Void
    }

    static func registerAll(
        in moduleHost: ModuleHost,
        settings: SettingsStore,
        viewModel: IslandViewModel,
        hooks: Hooks
    ) {
        moduleHost.register(ModuleDescriptor(
            id: NowPlayingModule.moduleID,
            displayName: "Now Playing",
            isEnabled: { $0.enableNowPlaying },
            makeInstance: { [weak moduleHost, weak settings, weak viewModel] in
                NowPlayingModule(
                    provider: MediaRemoteAdapterProvider(),
                    peekOnTrackChange: { settings?.peekOnTrackChange ?? true },
                    onViewStateChanged: { mediaState in
                        viewModel?.nowPlaying = mediaState
                        moduleHost?
                            .runningModule(id: LyricsModule.moduleID, as: LyricsModule.self)?
                            .handleNowPlayingChanged(mediaState)
                        let playbackIdentity = mediaState.map { "\($0.track.bundleIdentifier)|\($0.track.isPlaying)" }
                        hooks.onMediaPlaybackIdentityChanged(playbackIdentity)
                    },
                    onHealthChanged: { health in
                        viewModel?.mediaProviderHealth = health
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: CodingAgentsModule.moduleID,
            displayName: "Coding Agents",
            isEnabled: { $0.enableCodingAgents },
            makeInstance: { [weak viewModel] in
                CodingAgentsModule(
                    server: AgentHookServer(),
                    onSessionsChanged: { sessions in
                        viewModel?.agentSessions = sessions
                        hooks.onPrimaryAgentChanged(sessions.first?.agent)
                    },
                    onHealthChanged: { health in
                        viewModel?.agentListenerHealth = health
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: PowerDevicesModule.moduleID,
            displayName: "Power & Devices",
            isEnabled: { $0.enablePowerAndDevices },
            makeInstance: { [weak settings, weak viewModel] in
                PowerDevicesModule(
                    shouldShowVolumePeek: { settings?.showVolumePeek ?? true },
                    onBatteryChanged: { battery in
                        viewModel?.battery = battery
                    },
                    onVolumeChanged: { volume in
                        viewModel?.volume = volume
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: LyricsModule.moduleID,
            displayName: "Synced Lyrics",
            isEnabled: { $0.enableLyrics },
            makeInstance: { [weak viewModel] in
                LyricsModule(
                    onActiveLyricChanged: { lyric in
                        viewModel?.activeLyric = lyric
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: WeatherModule.moduleID,
            displayName: "Weather",
            isEnabled: { $0.enableWeather },
            makeInstance: { [weak settings, weak viewModel] in
                let store = settings ?? SettingsStore()
                return WeatherModule(
                    settings: store,
                    onStatusChanged: { status in
                        viewModel?.weatherStatus = status
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: RoundedCornersModule.moduleID,
            displayName: "Rounded Bottom Corners",
            isEnabled: { $0.enableRoundedBottomCorners },
            makeInstance: { [weak settings] in
                RoundedCornersModule(
                    radiusProvider: { CGFloat(settings?.bottomCornerRadius ?? 12) }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: NotificationGlowModule.moduleID,
            displayName: "Notification Glow",
            isEnabled: { $0.enableNotificationGlow },
            makeInstance: { [weak settings, weak viewModel] in
                NotificationGlowModule(
                    configurationProvider: {
                        settings?.notificationGlowConfiguration ?? NotificationGlowModule.Configuration(
                            scope: .selectedApps,
                            watchedApps: [],
                            style: .pulse,
                            intensity: .balanced,
                            pulseDuration: 5.0,
                            keepUntilOpened: true,
                            enableHaptic: false
                        )
                    },
                    onViewStateChanged: { glowState in
                        hooks.onNotificationGlowUpdated(glowState)
                    },
                    onHealthChanged: { health in
                        viewModel?.notificationGlowHealth = health
                    },
                    onAppIconResolved: { bundleID, image in
                        viewModel?.setNotificationAppIcon(image, forBundleIdentifier: bundleID)
                    },
                    onTriggerHaptic: {
                        hooks.onTriggerHaptic(.peek)
                    }
                )
            }
        ))

        moduleHost.register(ModuleDescriptor(
            id: DropZoneModule.moduleID,
            displayName: "AirDrop Drop Zone",
            isEnabled: { $0.enableAirDropZone },
            makeInstance: { [weak settings, weak viewModel] in
                DropZoneModule(
                    layoutProvider: { viewModel?.layout },
                    triggerModeProvider: { settings?.dropZoneTriggerMode ?? .nearNotch },
                    shelfExpiryProvider: { settings?.shelfExpiryInterval ?? (24 * 3600) },
                    onDropModeChanged: hooks.onDropModeChanged,
                    onViewStateChanged: { dropState in
                        viewModel?.dropZoneState = dropState
                    },
                    onShelfItemsChanged: hooks.onShelfItemsUpdated,
                    onHealthChanged: { health in
                        viewModel?.dropZoneHealth = health
                    },
                    onTriggerTargetHaptic: {
                        hooks.onTriggerHaptic(.targetHover)
                    }
                )
            }
        ))
    }

    static func syncVisibility(
        moduleHost: ModuleHost,
        snapshot: IslandStateSnapshot,
        viewModel: IslandViewModel
    ) {
        let progressVisible = (snapshot.presentation == .expanded)
            && !snapshot.isSuppressed
            && (snapshot.activeEvent?.id == NowPlayingModule.eventID)

        moduleHost
            .runningModule(id: NowPlayingModule.moduleID, as: NowPlayingModule.self)?
            .setProgressVisible(progressVisible)

        let hideAmbientOverlays = snapshot.suppressionReasons.contains(.systemAsleep)
            || snapshot.suppressionReasons.contains(.screenLocked)
        moduleHost
            .runningModule(id: RoundedCornersModule.moduleID, as: RoundedCornersModule.self)?
            .setSuppressed(hideAmbientOverlays)
        moduleHost
            .runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self)?
            .setSuppressed(hideAmbientOverlays)

        let hardSuppressedDrop = snapshot.suppressionReasons.contains(.userHidden)
            || snapshot.suppressionReasons.contains(.systemAsleep)
            || snapshot.suppressionReasons.contains(.screenLocked)
            || snapshot.suppressionReasons.contains(.noScreen)
        let dropModule = moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)
        dropModule?.setHardSuppressed(hardSuppressedDrop)
        dropModule?.setShelfVisible(viewModel.isShelfEffectivelyVisible)
    }

    /// Binds module-specific `IslandViewModel` action closures directly to `ModuleHost`.
    static func bindModuleActions(
        viewModel: IslandViewModel,
        moduleHost: ModuleHost,
        onClearAllNotificationGlows: @escaping @MainActor () -> Void,
        onToggleShelfTab: @escaping @MainActor () -> Void,
        onOutgoingShelfDragChanged: @escaping @MainActor (Bool) -> Void
    ) {
        viewModel.onMediaCommand = { [weak moduleHost] command in
            moduleHost?.runningModule(id: NowPlayingModule.moduleID, as: NowPlayingModule.self)?.send(command)
        }
        viewModel.onDismissAgentSession = { [weak moduleHost] id in
            moduleHost?.runningModule(id: CodingAgentsModule.moduleID, as: CodingAgentsModule.self)?.dismissSession(id: id)
        }
        viewModel.onOpenNotificationApp = { [weak moduleHost] bundleID in
            if let module = moduleHost?.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self) {
                module.openApp(bundleIdentifier: bundleID)
            } else {
                onClearAllNotificationGlows()
            }
        }
        viewModel.onDismissNotificationGlow = { [weak moduleHost] bundleID in
            if let module = moduleHost?.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self) {
                module.dismissApp(bundleIdentifier: bundleID)
            } else {
                onClearAllNotificationGlows()
            }
        }
        viewModel.onClearAllNotificationGlows = onClearAllNotificationGlows
        viewModel.thumbnailProvider = { [weak moduleHost] item, scale in
            moduleHost?.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.thumbnail(for: item, scale: scale)
        }
        viewModel.onToggleShelfTab = onToggleShelfTab
        viewModel.onSendAllShelfItems = { [weak moduleHost] in
            moduleHost?.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.sendAllShelfItemsViaAirDrop()
        }
        viewModel.onSendShelfItem = { [weak moduleHost] id in
            moduleHost?.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.sendShelfItemViaAirDrop(id: id)
        }
        viewModel.onRemoveShelfItem = { [weak moduleHost] id in
            moduleHost?.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.removeShelfItem(id: id)
        }
        viewModel.onClearShelf = { [weak moduleHost] in
            moduleHost?.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.clearShelf()
        }
        viewModel.onOutgoingShelfDragChanged = onOutgoingShelfDragChanged
        viewModel.onShelfItemStaleDetected = { [weak moduleHost] _ in
            moduleHost?.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.setShelfVisible(true)
        }
    }

    /// Tracks per-module configuration snapshots and notifies only affected modules when settings change.
    @MainActor
    struct ConfigChangeTracker {
        private var weatherUseCurrentLocation: Bool
        private var weatherCity: String
        private var bottomCornerRadius: Int
        private var notificationGlowConfig: NotificationGlowModule.Configuration
        private var dropZoneTriggerMode: DropZoneTriggerMode
        private var shelfExpiryHours: Int

        init(settings: SettingsStore) {
            self.weatherUseCurrentLocation = settings.weatherUseCurrentLocation
            self.weatherCity = settings.weatherCity
            self.bottomCornerRadius = settings.bottomCornerRadius
            self.notificationGlowConfig = settings.notificationGlowConfiguration
            self.dropZoneTriggerMode = settings.dropZoneTriggerMode
            self.shelfExpiryHours = settings.shelfExpiryHours
        }

        mutating func reconcileModules(
            in moduleHost: ModuleHost,
            settings: SettingsStore,
            nowPlaying: NowPlayingViewState?
        ) {
            let weatherChanged =
                settings.weatherUseCurrentLocation != weatherUseCurrentLocation ||
                settings.weatherCity != weatherCity
            if weatherChanged {
                weatherUseCurrentLocation = settings.weatherUseCurrentLocation
                weatherCity = settings.weatherCity
            }

            let cornerRadiusChanged = settings.bottomCornerRadius != bottomCornerRadius
            if cornerRadiusChanged { bottomCornerRadius = settings.bottomCornerRadius }

            let currentGlow = settings.notificationGlowConfiguration
            let glowChanged = currentGlow != notificationGlowConfig
            if glowChanged { notificationGlowConfig = currentGlow }

            let dropZoneChanged =
                settings.dropZoneTriggerMode != dropZoneTriggerMode ||
                settings.shelfExpiryHours != shelfExpiryHours
            if dropZoneChanged {
                dropZoneTriggerMode = settings.dropZoneTriggerMode
                shelfExpiryHours = settings.shelfExpiryHours
            }

            moduleHost.reconcile(with: settings)

            moduleHost.runningModule(id: LyricsModule.moduleID, as: LyricsModule.self)?
                .handleNowPlayingChanged(nowPlaying)
            if weatherChanged {
                moduleHost.runningModule(id: WeatherModule.moduleID, as: WeatherModule.self)?.handleConfigurationChanged()
            }
            if cornerRadiusChanged {
                moduleHost.runningModule(id: RoundedCornersModule.moduleID, as: RoundedCornersModule.self)?.rebuildCorners()
            }
            if glowChanged {
                moduleHost.runningModule(id: NotificationGlowModule.moduleID, as: NotificationGlowModule.self)?.handleConfigurationChanged()
            }
            if dropZoneChanged {
                moduleHost.runningModule(id: DropZoneModule.moduleID, as: DropZoneModule.self)?.handleConfigurationChanged()
            }
        }
    }
}
