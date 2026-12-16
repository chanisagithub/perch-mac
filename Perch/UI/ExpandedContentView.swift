import SwiftUI

/// Expanded live status shell shown on hover or when pinned open.
/// Delegates each module's body UI to its dedicated card view under `Perch/UI/Cards/`.
struct ExpandedContentView: View {
    let layout: IslandScreenLayout
    @Bindable var model: IslandViewModel

    private var snapshot: IslandStateSnapshot { model.snapshot }
    private var appPalette: AppColorPalette { model.activeAppPalette }
    private var usesLiquidGlass: Bool { model.usesLiquidGlass }
    private var reduceMotion: Bool { model.reduceMotion }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            mainBody
        }
        .padding(.top, layout.hasNotch ? max(10, (layout.hardwareNotchSize?.height ?? 32) + 4) : 12)
        .padding(.horizontal, layout.hasNotch ? 22 : 16)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Header

    private var headerBadgeText: String? {
        switch snapshot.activeEvent?.kind {
        case .nowPlaying:
            return model.nowPlaying?.track.shortAppName
        case .agent:
            let count = model.agentSessions.count
            guard count > 0 else { return nil }
            return count == 1 ? "1 session" : "\(count) sessions"
        case .power:
            return "Power"
        case .device:
            if snapshot.activeEvent?.id == PowerDevicesModule.volumeEventID {
                return model.volume?.deviceName ?? "Audio"
            }
            return "Audio"
        case .timer:
            return "Timer"
        default:
            if let glow = model.notificationGlow, let primary = glow.primary {
                let total = glow.activeItems.reduce(0) { $0 + $1.count }
                if primary.isPreview {
                    return "Glow Preview"
                }
                return total > 1 ? "\(total) notifications" : "Notification"
            }
            return nil
        }
    }

    private var waveformAccentRGB: AppIconColorExtractor.RGBTriple {
        if model.matchActiveAppAppearance, let artworkRGB = model.nowPlaying?.artworkAccent {
            return artworkRGB
        }
        return appPalette.rgbTriple
    }

    private var isNowPlayingActive: Bool {
        if case .nowPlaying = snapshot.activeEvent?.kind, model.nowPlaying != nil {
            return true
        }
        return false
    }

    private var headerRow: some View {
        let primaryGlowAccent: Color? = (snapshot.activeEvent == nil)
            ? model.notificationGlow?.primary?.color.swiftUIColor
            : nil
        let usesCustomAppAccent = (model.matchActiveAppAppearance && appPalette != .perchDefault) || primaryGlowAccent != nil
        let resolvedHeaderAccent = (model.matchActiveAppAppearance && appPalette != .perchDefault)
            ? appPalette.accent
            : (primaryGlowAccent ?? appPalette.accent)

        return GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                headerLeadingIcon

                if let badge = headerBadgeText {
                    HStack(spacing: 5) {
                        Text(badge)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(usesCustomAppAccent ? resolvedHeaderAccent : IslandTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if isNowPlayingActive, let media = model.nowPlaying {
                            DynamicIslandWaveformView(
                                isPlaying: media.track.isPlaying,
                                accentRGB: waveformAccentRGB,
                                preset: .expandedHeader,
                                reduceMotion: reduceMotion,
                                isSuppressed: snapshot.isSuppressed
                            )
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .perchGlassPill(
                        usesLiquidGlass: usesLiquidGlass,
                        tint: usesCustomAppAccent ? resolvedHeaderAccent.opacity(0.24) : nil,
                        fallbackFill: usesCustomAppAccent ? resolvedHeaderAccent.opacity(0.16) : IslandTheme.surfaceCard
                    )
                }

                Spacer(minLength: 6)

                if !model.shelfItems.isEmpty {
                    shelfHeaderBadge
                }

                if case let .ready(weather) = model.weatherStatus {
                    weatherHeaderBadge(weather)
                }

                if let battery = model.battery {
                    batteryHeaderBadge(battery)
                }

                headerIconButton(
                    systemName: snapshot.isPinnedExpanded ? "pin.fill" : "pin",
                    tint: snapshot.isPinnedExpanded ? appPalette.accent : IslandTheme.secondaryText,
                    glassTint: snapshot.isPinnedExpanded ? appPalette.accent.opacity(0.26) : nil,
                    helpText: snapshot.isPinnedExpanded ? "Unpin island" : "Keep island expanded",
                    action: { model.onTogglePin?() }
                )

                headerIconButton(
                    systemName: "gearshape",
                    tint: IslandTheme.secondaryText,
                    glassTint: nil,
                    helpText: "Open Perch Settings",
                    action: { model.onOpenSettings?() }
                )
            }
        }
    }

    @ViewBuilder
    private var headerLeadingIcon: some View {
        if model.matchActiveAppAppearance, let appIcon = resolvedHeaderAppIcon {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 18, height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                .overlay {
                    if usesLiquidGlass {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(IslandTheme.specularRimGradient(topOpacity: 0.28, bottomOpacity: 0.06), lineWidth: 0.5)
                    }
                }
        } else {
            PerchLogoBadge(size: 16)
        }
    }

    private var resolvedHeaderAppIcon: NSImage? {
        switch snapshot.activeEvent?.kind {
        case .nowPlaying:
            return model.nowPlaying?.appIcon
        case .agent:
            return model.activeAgentAppIcon
        default:
            if let primary = model.notificationGlow?.primary {
                return model.notificationAppIcons[primary.bundleIdentifier.lowercased()]
            }
            return nil
        }
    }

    private var shelfHeaderBadge: some View {
        let showing = model.isShelfEffectivelyVisible
        return Button {
            model.onToggleShelfTab?()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: showing ? "tray.full.fill" : "tray.full")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(showing ? IslandTheme.accentCoral : IslandTheme.secondaryText)
                Text("\(model.shelfItems.count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(showing ? IslandTheme.primaryText : IslandTheme.secondaryText)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .perchGlassPill(
                usesLiquidGlass: usesLiquidGlass,
                tint: showing ? IslandTheme.accentCoral.opacity(0.28) : nil,
                fallbackFill: showing ? IslandTheme.accentCoral.opacity(0.20) : IslandTheme.surfaceCard,
                interactive: true
            )
        }
        .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion, hoverScale: 1.04, pressScale: 0.94))
        .help(showing ? "Show active status" : "Show Shelf (\(model.shelfItems.count))")
        .accessibilityLabel(showing ? "Close Shelf view" : "Open Shelf with \(model.shelfItems.count) items")
    }

    private func weatherHeaderBadge(_ weather: WeatherSnapshot) -> some View {
        HStack(spacing: 4) {
            Image(systemName: weather.condition.symbolName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(IslandTheme.accentAmber)
            Text(model.temperatureUnit.format(weather.temperatureC))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(IslandTheme.secondaryText)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .perchGlassPill(usesLiquidGlass: usesLiquidGlass)
    }

    private func batteryHeaderBadge(_ battery: BatterySnapshot) -> some View {
        let tint: Color = battery.isCharging
            ? IslandTheme.accentMint
            : ((!battery.isOnACPower && battery.percentage <= 20) ? IslandTheme.accentCoral : IslandTheme.secondaryText)

        return HStack(spacing: 4) {
            Image(systemName: battery.symbolName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
            Text("\(battery.percentage)%")
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(IslandTheme.secondaryText)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .perchGlassPill(
            usesLiquidGlass: usesLiquidGlass,
            tint: battery.isCharging ? IslandTheme.accentMint.opacity(0.18) : nil
        )
    }

    private func headerIconButton(
        systemName: String,
        tint: Color,
        glassTint: Color?,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26, height: 26)
                .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass, tint: glassTint)
        }
        .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
        .help(helpText)
    }

    // MARK: - Module Card Router

    @ViewBuilder
    private var mainBody: some View {
        if let prep = model.dropZoneState.preparation {
            DropPreparationCardView(
                progress: prep,
                usesLiquidGlass: usesLiquidGlass,
                reduceMotion: reduceMotion
            )
        } else if model.isShelfEffectivelyVisible && !model.shelfItems.isEmpty {
            ShelfContentView(
                items: model.shelfItems,
                thumbnailRevision: model.shelfThumbnailRevision,
                usesLiquidGlass: usesLiquidGlass,
                reduceMotion: reduceMotion,
                thumbnailProvider: model.thumbnailProvider,
                onSendAll: { model.onSendAllShelfItems?() },
                onSendItem: { model.onSendShelfItem?($0) },
                onRemoveItem: { model.onRemoveShelfItem?($0) },
                onClear: { model.onClearShelf?() },
                onOutgoingDragChanged: { model.onOutgoingShelfDragChanged?($0) },
                onStaleDetected: { model.onShelfItemStaleDetected?($0) }
            )
        } else if let activeEvent = snapshot.activeEvent {
            activeEventBody(activeEvent)
        } else if !model.agentSessions.isEmpty {
            agentsSection
        } else if let glow = model.notificationGlow, !glow.isEmpty {
            NotificationGlowCardView(
                glow: glow,
                appIcons: model.notificationAppIcons,
                usesLiquidGlass: usesLiquidGlass,
                reduceMotion: reduceMotion,
                onOpenApp: { model.onOpenNotificationApp?($0) },
                onDismissGlow: { model.onDismissNotificationGlow?($0) }
            )
        } else {
            IdleStatusCardView(
                displayName: layout.displayName,
                weatherStatus: model.weatherStatus,
                temperatureUnit: model.temperatureUnit,
                usesLiquidGlass: usesLiquidGlass
            )
        }
    }

    @ViewBuilder
    private func activeEventBody(_ activeEvent: IslandEvent) -> some View {
        switch activeEvent.kind {
        case .agent where !model.agentSessions.isEmpty:
            agentsSection

        case .nowPlaying where model.nowPlaying != nil:
            if let media = model.nowPlaying {
                VStack(spacing: 8) {
                    NowPlayingCardView(
                        media: media,
                        activeLyric: model.activeLyric,
                        matchActiveAppAppearance: model.matchActiveAppAppearance,
                        usesLiquidGlass: usesLiquidGlass,
                        reduceMotion: reduceMotion,
                        onMediaCommand: { model.onMediaCommand?($0) }
                    )
                    if let glow = model.notificationGlow, !glow.isEmpty,
                       !model.agentSessions.contains(where: { $0.status == .needsInput }) {
                        CompactNotificationGlowFooterView(
                            glow: glow,
                            usesLiquidGlass: usesLiquidGlass,
                            onOpenApp: { model.onOpenNotificationApp?($0) },
                            onClearAll: { model.onClearAllNotificationGlows?() }
                        )
                    } else if !model.agentSessions.isEmpty {
                        CompactAgentsFooterView(
                            sessions: model.agentSessions,
                            usesLiquidGlass: usesLiquidGlass
                        )
                    }
                }
            }

        case let .power(title, detail, level, isCharging):
            PowerNoticeCardView(
                title: title,
                detail: detail,
                level: level,
                isCharging: isCharging,
                usesLiquidGlass: usesLiquidGlass,
                reduceMotion: reduceMotion,
                onDismiss: { model.onDismissEvent?(activeEvent.id) }
            )

        case .device where activeEvent.id == PowerDevicesModule.volumeEventID && model.volume != nil:
            if let vol = model.volume {
                VolumeNoticeCardView(
                    volume: vol,
                    usesLiquidGlass: usesLiquidGlass,
                    reduceMotion: reduceMotion,
                    onDismiss: { model.onDismissEvent?(activeEvent.id) }
                )
            }

        case .timer where model.activeTimer != nil:
            if let timer = model.activeTimer {
                TimerCardView(
                    timer: timer,
                    usesLiquidGlass: usesLiquidGlass,
                    isSuppressed: snapshot.isSuppressed,
                    reduceMotion: reduceMotion,
                    onTogglePause: { model.onToggleTimerPause?() },
                    onAddMinute: { model.onAddTimerMinute?() },
                    onStop: { model.onStopTimer?() }
                )
            }

        default:
            ActiveEventCardView(
                event: activeEvent,
                queuedCount: snapshot.queuedEvents.count,
                usesLiquidGlass: usesLiquidGlass,
                reduceMotion: reduceMotion,
                onDismiss: { model.onDismissEvent?(activeEvent.id) }
            )
        }
    }

    private var agentsSection: some View {
        VStack(spacing: 6) {
            CodingAgentsCardView(
                sessions: model.agentSessions,
                appPalette: appPalette,
                matchActiveAppAppearance: model.matchActiveAppAppearance,
                usesLiquidGlass: usesLiquidGlass,
                isSuppressed: snapshot.isSuppressed,
                reduceMotion: reduceMotion,
                onDismissSession: { model.onDismissAgentSession?($0) }
            )
            if let glow = model.notificationGlow, !glow.isEmpty {
                CompactNotificationGlowFooterView(
                    glow: glow,
                    usesLiquidGlass: usesLiquidGlass,
                    onOpenApp: { model.onOpenNotificationApp?($0) },
                    onClearAll: { model.onClearAllNotificationGlows?() }
                )
            }
        }
    }
}
