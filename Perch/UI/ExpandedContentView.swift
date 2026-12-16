import SwiftUI

/// Expanded live status surface shown on hover or when pinned open.
struct ExpandedContentView: View {
    let layout: IslandScreenLayout
    let snapshot: IslandStateSnapshot
    let nowPlaying: NowPlayingViewState?
    let agentSessions: [AgentSession]
    let battery: BatterySnapshot?
    let volume: VolumeSnapshot?
    let activeLyric: ActiveLyric?
    let weatherStatus: WeatherStatus
    let temperatureUnit: TemperatureUnit
    let notificationGlow: NotificationGlowViewState?
    let notificationAppIcons: [String: NSImage]
    let appPalette: AppColorPalette
    let matchActiveAppAppearance: Bool
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    let activeAgentAppIcon: NSImage?
    let onTogglePin: () -> Void
    let onOpenSettings: () -> Void
    let onDismissEvent: (String) -> Void
    let onMediaCommand: (MediaCommand) -> Void
    let onDismissAgentSession: (String) -> Void
    let onOpenNotificationApp: (String) -> Void
    let onDismissNotificationGlow: (String) -> Void
    let onClearAllNotificationGlows: () -> Void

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

    private var headerBadgeText: String? {
        switch snapshot.activeEvent?.kind {
        case .nowPlaying:
            return nowPlaying?.track.shortAppName
        case .agent:
            let count = agentSessions.count
            guard count > 0 else { return nil }
            return count == 1 ? "1 session" : "\(count) sessions"
        case .power:
            return "Power"
        case .device:
            if snapshot.activeEvent?.id == PowerDevicesModule.volumeEventID {
                return volume?.deviceName ?? "Audio"
            }
            return "Audio"
        default:
            if let glow = notificationGlow, let primary = glow.primary {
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
        if matchActiveAppAppearance, let artworkRGB = nowPlaying?.artworkAccent {
            return artworkRGB
        }
        return appPalette.rgbTriple
    }

    private var isNowPlayingActive: Bool {
        if case .nowPlaying = snapshot.activeEvent?.kind, nowPlaying != nil {
            return true
        }
        return false
    }

    private var headerRow: some View {
        let primaryGlowAccent: Color? = (snapshot.activeEvent == nil)
            ? notificationGlow?.primary?.color.swiftUIColor
            : nil
        let usesCustomAppAccent = (matchActiveAppAppearance && appPalette != .perchDefault) || primaryGlowAccent != nil
        let resolvedHeaderAccent = (matchActiveAppAppearance && appPalette != .perchDefault)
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

                        if isNowPlayingActive, let media = nowPlaying {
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

                if case let .ready(weather) = weatherStatus {
                    weatherHeaderBadge(weather)
                }

                if let battery {
                    batteryHeaderBadge(battery)
                }

                headerIconButton(
                    systemName: snapshot.isPinnedExpanded ? "pin.fill" : "pin",
                    tint: snapshot.isPinnedExpanded ? appPalette.accent : IslandTheme.secondaryText,
                    glassTint: snapshot.isPinnedExpanded ? appPalette.accent.opacity(0.26) : nil,
                    helpText: snapshot.isPinnedExpanded ? "Unpin island" : "Keep island expanded",
                    action: onTogglePin
                )

                headerIconButton(
                    systemName: "gearshape",
                    tint: IslandTheme.secondaryText,
                    glassTint: nil,
                    helpText: "Open Perch Settings",
                    action: onOpenSettings
                )
            }
        }
    }

    @ViewBuilder
    private var headerLeadingIcon: some View {
        if matchActiveAppAppearance, let appIcon = resolvedHeaderAppIcon {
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
            return nowPlaying?.appIcon
        case .agent:
            return activeAgentAppIcon
        default:
            if let primary = notificationGlow?.primary {
                return notificationAppIcons[primary.bundleIdentifier.lowercased()]
            }
            return nil
        }
    }

    private func weatherHeaderBadge(_ weather: WeatherSnapshot) -> some View {
        HStack(spacing: 4) {
            Image(systemName: weather.condition.symbolName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(IslandTheme.accentAmber)
            Text(temperatureUnit.format(weather.temperatureC))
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

    @ViewBuilder
    private var mainBody: some View {
        if let activeEvent = snapshot.activeEvent {
            switch activeEvent.kind {
            case .agent where !agentSessions.isEmpty:
                VStack(spacing: 6) {
                    agentsCard(agentSessions)
                    if let glow = notificationGlow, !glow.isEmpty {
                        compactNotificationGlowFooter(glow)
                    }
                }

            case .nowPlaying where nowPlaying != nil:
                if let media = nowPlaying {
                    VStack(spacing: 8) {
                        nowPlayingCard(media)
                        if let glow = notificationGlow, !glow.isEmpty,
                           !agentSessions.contains(where: { $0.status == .needsInput }) {
                            compactNotificationGlowFooter(glow)
                        } else if !agentSessions.isEmpty {
                            compactAgentsFooter(agentSessions)
                        }
                    }
                }

            case let .power(title, detail, level, isCharging):
                powerNoticeCard(title: title, detail: detail, level: level, isCharging: isCharging, eventID: activeEvent.id)

            case .device where activeEvent.id == PowerDevicesModule.volumeEventID && volume != nil:
                if let vol = volume {
                    volumeNoticeCard(vol, eventID: activeEvent.id)
                }

            default:
                activeEventCard(activeEvent)
            }
        } else if !agentSessions.isEmpty {
            VStack(spacing: 6) {
                agentsCard(agentSessions)
                if let glow = notificationGlow, !glow.isEmpty {
                    compactNotificationGlowFooter(glow)
                }
            }
        } else if let glow = notificationGlow, !glow.isEmpty {
            notificationGlowCard(glow)
        } else {
            idleStatusCard
        }
    }

    // MARK: - Notification Glow Cards

    private func notificationGlowCard(_ glow: NotificationGlowViewState) -> some View {
        let items = glow.activeItems
        let primaryAccent = glow.primary?.color.swiftUIColor ?? IslandTheme.accentCoral

        return Group {
            if items.count == 1, let item = items.first {
                singleNotificationGlowCard(item)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(items) { item in
                            notificationGlowRow(item)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: primaryAccent, cornerRadius: 14)
            }
        }
    }

    private func singleNotificationGlowCard(_ item: ActiveNotificationGlow) -> some View {
        let accent = item.color.swiftUIColor
        let canOpenApp = !item.bundleIdentifier.lowercased().hasPrefix("notification.app.")

        return HStack(spacing: 12) {
            notificationAppIconView(item, size: 38, cornerRadius: 10)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(item.appName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if item.count > 1 {
                        Text("\(item.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(accent.opacity(0.20), in: Capsule())
                    }
                }

                Text(item.isPreview ? "Ambient notch glow preview" : "Unread notification · \(relativeTimeLabel(since: item.receivedAt))")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(IslandTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                if canOpenApp && !item.isPreview {
                    Button {
                        onOpenNotificationApp(item.bundleIdentifier)
                    } label: {
                        Text("Open")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(IslandTheme.primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .perchGlassPill(
                                usesLiquidGlass: usesLiquidGlass,
                                tint: accent.opacity(0.28),
                                fallbackFill: accent.opacity(0.22),
                                interactive: true
                            )
                    }
                    .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion, hoverScale: 1.04, pressScale: 0.94))
                    .help("Open \(item.appName) and clear glow")
                }

                Button {
                    onDismissNotificationGlow(item.bundleIdentifier)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .frame(width: 22, height: 22)
                        .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass)
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
                .help("Dismiss notification glow")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: accent, cornerRadius: 14)
    }

    private func notificationGlowRow(_ item: ActiveNotificationGlow) -> some View {
        let accent = item.color.swiftUIColor
        let canOpenApp = !item.bundleIdentifier.lowercased().hasPrefix("notification.app.")

        return HStack(spacing: 8) {
            notificationAppIconView(item, size: 22, cornerRadius: 6)

            Text(item.appName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            if item.count > 1 {
                Text("\(item.count)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(accent.opacity(0.20), in: Capsule())
            }

            Spacer(minLength: 4)

            if canOpenApp && !item.isPreview {
                Button {
                    onOpenNotificationApp(item.bundleIdentifier)
                } label: {
                    Text("Open")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .perchGlassPill(
                            usesLiquidGlass: usesLiquidGlass,
                            tint: accent.opacity(0.22),
                            fallbackFill: accent.opacity(0.16),
                            interactive: true
                        )
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion, hoverScale: 1.04, pressScale: 0.94))
            }

            Button {
                onDismissNotificationGlow(item.bundleIdentifier)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .frame(width: 18, height: 18)
                    .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass, fallbackFill: Color.white.opacity(0.06))
            }
            .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
            .help("Dismiss glow")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Color.white.opacity(usesLiquidGlass ? 0.05 : 0.03),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private func compactNotificationGlowFooter(_ glow: NotificationGlowViewState) -> some View {
        let primary = glow.activeItems[0]
        let accent = primary.color.swiftUIColor
        let extra = glow.activeItems.count > 1 ? " +\(glow.activeItems.count - 1)" : ""
        let canOpenApp = !primary.bundleIdentifier.lowercased().hasPrefix("notification.app.")

        return HStack(spacing: 7) {
            Circle()
                .fill(accent)
                .frame(width: 6, height: 6)
                .shadow(color: accent.opacity(0.75), radius: 3)

            Text("\(primary.appName)\(extra)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(primary.count > 1 ? "· \(primary.count) notifications" : "· Notification")
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(IslandTheme.secondaryText)
                .lineLimit(1)

            Spacer(minLength: 4)

            if canOpenApp && !primary.isPreview {
                Button {
                    onOpenNotificationApp(primary.bundleIdentifier)
                } label: {
                    Text("Open")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }

            Button {
                onClearAllNotificationGlows()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .help("Clear notification glow")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: accent, cornerRadius: 10)
    }

    @ViewBuilder
    private func notificationAppIconView(_ item: ActiveNotificationGlow, size: CGFloat, cornerRadius: CGFloat) -> some View {
        let accent = item.color.swiftUIColor
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            shape.fill(accent.opacity(usesLiquidGlass ? 0.22 : 0.16))
            if let icon = notificationAppIcons[item.bundleIdentifier.lowercased()] {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size * 0.72, height: size * 0.72)
                    .clipShape(RoundedRectangle(cornerRadius: max(4, cornerRadius * 0.65), style: .continuous))
            } else {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: size, height: size)
        .overlay {
            shape.strokeBorder(
                usesLiquidGlass
                    ? AnyShapeStyle(IslandTheme.specularRimGradient(accent: accent, topOpacity: 0.36, bottomOpacity: 0.08))
                    : AnyShapeStyle(accent.opacity(0.32)),
                lineWidth: 0.65
            )
        }
    }

    private func relativeTimeLabel(since date: Date) -> String {
        let elapsed = max(0, Int(Date().timeIntervalSince(date)))
        if elapsed < 60 { return "Just now" }
        let minutes = elapsed / 60
        if minutes < 60 { return "\(minutes)m ago" }
        return "\(minutes / 60)h ago"
    }

    // MARK: - Coding Agents Multi-Session Card

    private func agentsCard(_ sessions: [AgentSession]) -> some View {
        let cardAccent: Color? = (matchActiveAppAppearance && appPalette != .perchDefault) ? appPalette.accent : nil

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 6) {
                ForEach(sessions) { session in
                    agentSessionRow(session)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: cardAccent, cornerRadius: 14)
    }

    private func agentSessionRow(_ session: AgentSession) -> some View {
        let color = IslandTheme.accentColor(for: session.status)
        let shouldPulse = !reduceMotion && !snapshot.isSuppressed && (session.status == .working || session.status == .needsInput)

        return HStack(spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.system(size: 7))
                .foregroundStyle(color)
                .symbolEffect(.pulse, options: .repeating, isActive: shouldPulse)
                .frame(width: 7, height: 7)

            Text(session.projectName)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(session.agent.displayName)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(IslandTheme.tertiaryText)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.white.opacity(0.06), in: Capsule())

            Spacer(minLength: 4)

            Text(session.status.label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .perchGlassPill(
                    usesLiquidGlass: usesLiquidGlass,
                    tint: color.opacity(0.22),
                    fallbackFill: color.opacity(0.16)
                )

            Button {
                onDismissAgentSession(session.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .frame(width: 18, height: 18)
                    .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass, fallbackFill: Color.white.opacity(0.06))
            }
            .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
            .help("Dismiss session")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Color.white.opacity(session.status == .needsInput ? (usesLiquidGlass ? 0.09 : 0.06) : (usesLiquidGlass ? 0.04 : 0.02)),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            if usesLiquidGlass {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(session.status == .needsInput ? 0.14 : 0.06), lineWidth: 0.5)
            }
        }
    }

    private func compactAgentsFooter(_ sessions: [AgentSession]) -> some View {
        let primary = sessions[0]
        let color = IslandTheme.accentColor(for: primary.status)
        let extra = sessions.count > 1 ? " +\(sessions.count - 1)" : ""

        return HStack(spacing: 7) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)

            Text("\(primary.agent.displayName) · \(primary.projectName)\(extra)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            Text(primary.status.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: color, cornerRadius: 10)
    }

    // MARK: - Now Playing Card

    private func nowPlayingCard(_ media: NowPlayingViewState) -> some View {
        let track = media.track
        let palette = matchActiveAppAppearance
            ? AppAppearanceResolver.palette(forBundleIdentifier: track.bundleIdentifier)
            : .perchDefault
        let cardAccent: Color? = (matchActiveAppAppearance && palette != .perchDefault) ? palette.accent : nil
        let artworkGlowRGB = matchActiveAppAppearance ? (media.artworkAccent ?? palette.rgbTriple) : palette.rgbTriple
        let artworkGlowColor = Color(red: artworkGlowRGB.red, green: artworkGlowRGB.green, blue: artworkGlowRGB.blue)

        return VStack(spacing: 8) {
            HStack(spacing: 12) {
                CompactArtworkThumbnail(
                    artwork: media.artwork,
                    size: 50,
                    cornerRadius: 10,
                    placeholderAccent: palette.accent,
                    usesLiquidGlass: usesLiquidGlass
                )
                .id(track.trackID)
                .scaleEffect((!reduceMotion && !track.isPlaying) ? 0.90 : 1.0)
                .shadow(
                    color: artworkGlowColor.opacity(track.isPlaying ? 0.30 : 0.0),
                    radius: track.isPlaying ? 10 : 2,
                    x: 0,
                    y: track.isPlaying ? 4 : 1
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.90)))
                .animation(reduceMotion ? .none : .spring(response: 0.42, dampingFraction: 0.72), value: track.isPlaying)
                .animation(reduceMotion ? .none : .spring(response: 0.34, dampingFraction: 0.80), value: track.trackID)

                ZStack(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(IslandTheme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if !track.subtitle.isEmpty {
                            Text(track.subtitle)
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(IslandTheme.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .id(track.trackID)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .offset(y: 4)),
                                removal: .opacity.combined(with: .offset(y: -4))
                            )
                    )
                }
                .clipped()
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(reduceMotion ? .none : .spring(response: 0.32, dampingFraction: 0.84), value: track.trackID)

                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 5) {
                        MediaTransportButton(
                            systemName: "backward.fill",
                            size: 12,
                            nudgeX: -2.0,
                            enabled: track.canPrevious,
                            usesLiquidGlass: usesLiquidGlass,
                            reduceMotion: reduceMotion,
                            helpText: "Previous Track"
                        ) {
                            onMediaCommand(.previousTrack)
                        }

                        Button {
                            onMediaCommand(.togglePlayPause)
                        } label: {
                            Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(palette.buttonForeground)
                                .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                                .frame(width: 32, height: 32)
                                .perchGlassCircleButton(
                                    usesLiquidGlass: usesLiquidGlass,
                                    tint: palette.accent,
                                    prominent: true,
                                    fallbackFill: palette.accent
                                )
                        }
                        .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
                        .disabled(!track.canPlayPause)
                        .opacity(track.canPlayPause ? 1.0 : 0.4)
                        .help(track.isPlaying ? "Pause" : "Play")

                        MediaTransportButton(
                            systemName: "forward.fill",
                            size: 12,
                            nudgeX: 2.0,
                            enabled: track.canNext,
                            usesLiquidGlass: usesLiquidGlass,
                            reduceMotion: reduceMotion,
                            helpText: "Next Track"
                        ) {
                            onMediaCommand(.nextTrack)
                        }
                    }
                }
            }

            MediaProgressBar(
                elapsed: media.displayedElapsed,
                duration: track.duration,
                canSeek: track.canSeek,
                accentColor: palette.accent,
                usesLiquidGlass: usesLiquidGlass,
                reduceMotion: reduceMotion,
                onSeek: { seconds in
                    onMediaCommand(.seek(seconds))
                }
            )

            if let activeLyric {
                ZStack(alignment: .leading) {
                    Text(activeLyric.current.text)
                        .id(activeLyric.current.time)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(IslandTheme.primaryText.opacity(0.90))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity
                                        .combined(with: .offset(y: 7))
                                        .combined(with: .scale(scale: 0.97, anchor: .leading)),
                                    removal: .opacity
                                        .combined(with: .offset(y: -7))
                                        .combined(with: .scale(scale: 0.97, anchor: .leading))
                                )
                        )
                }
                .clipped()
                .padding(.top, 1)
                .animation(reduceMotion ? .none : .spring(response: 0.36, dampingFraction: 0.84), value: activeLyric.current.time)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: cardAccent, cornerRadius: 14)
    }

    // MARK: - Power & Volume Cards

    private func powerNoticeCard(
        title: String,
        detail: String,
        level: Double?,
        isCharging: Bool,
        eventID: String
    ) -> some View {
        let isLow = !isCharging && (level ?? 1.0) <= 0.20
        let accent = isCharging ? IslandTheme.accentMint : (isLow ? IslandTheme.accentCoral : IslandTheme.primaryText)

        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: isCharging ? "bolt.fill" : "battery.50percent")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: reduceMotion ? false : isCharging)
                    .frame(width: 36, height: 36)
                    .background(accent.opacity(usesLiquidGlass ? 0.22 : 0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        if usesLiquidGlass {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(IslandTheme.specularRimGradient(accent: accent, topOpacity: 0.28, bottomOpacity: 0.06), lineWidth: 0.6)
                        }
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(IslandTheme.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    onDismissEvent(eventID)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .frame(width: 22, height: 22)
                        .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass)
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
            }

            if let level {
                MiniLevelBar(value: level, fill: accent, usesLiquidGlass: usesLiquidGlass, reduceMotion: reduceMotion)
                    .frame(height: 5)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: accent, cornerRadius: 14)
    }

    private func volumeNoticeCard(_ vol: VolumeSnapshot, eventID: String) -> some View {
        let fill = vol.isMuted ? IslandTheme.tertiaryText : IslandTheme.accentCoral

        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: vol.symbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(fill)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 36)
                    .background(fill.opacity(usesLiquidGlass ? 0.22 : 0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        if usesLiquidGlass {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(IslandTheme.specularRimGradient(accent: fill, topOpacity: 0.28, bottomOpacity: 0.06), lineWidth: 0.6)
                        }
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(vol.deviceName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(vol.isMuted ? "Muted" : "Volume · \(vol.percentage)%")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(IslandTheme.secondaryText)
                }

                Spacer(minLength: 4)

                Button {
                    onDismissEvent(eventID)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .frame(width: 22, height: 22)
                        .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass)
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
            }

            MiniLevelBar(value: vol.isMuted ? 0 : vol.volume, fill: fill, usesLiquidGlass: usesLiquidGlass, reduceMotion: reduceMotion)
                .frame(height: 5)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: vol.isMuted ? nil : fill, cornerRadius: 14)
    }

    // MARK: - Generic Notice & Idle Cards

    private func activeEventCard(_ event: IslandEvent) -> some View {
        let accent = IslandTheme.accentColor(for: event.priority)

        return HStack(spacing: 12) {
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 38, height: 38)
                .background(accent.opacity(usesLiquidGlass ? 0.22 : 0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay {
                    if usesLiquidGlass {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(IslandTheme.specularRimGradient(accent: accent, topOpacity: 0.28, bottomOpacity: 0.06), lineWidth: 0.6)
                    }
                }

            VStack(alignment: .leading, spacing: 3) {
                Text(event.kind.primaryLabel)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(IslandTheme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let secondary = event.kind.secondaryLabel {
                    Text(secondary)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if snapshot.queuedEvents.count > 1 {
                    Text("+\(snapshot.queuedEvents.count - 1) more in queue")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(IslandTheme.tertiaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            Button {
                onDismissEvent(event.id)
            } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .frame(width: 22, height: 22)
                        .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass)
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
                .help("Dismiss")
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: accent, cornerRadius: 14)
    }

    private var idleStatusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(IslandTheme.accentCoral.opacity(usesLiquidGlass ? 0.20 : 0.14))
                    .overlay {
                        if usesLiquidGlass {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(IslandTheme.specularRimGradient(accent: IslandTheme.accentCoral, topOpacity: 0.28, bottomOpacity: 0.06), lineWidth: 0.6)
                        }
                    }
                PerchLogoBadge(size: 19)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text("All quiet")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(IslandTheme.primaryText)

                if case let .ready(weather) = weatherStatus {
                    Text("\(weather.locationName) · \(weather.condition.label) · \(temperatureUnit.format(weather.temperatureC))")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text(layout.displayName)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Text("No active media or coding sessions")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, cornerRadius: 14)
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
}

/// Previous/Next transport button with native iOS symbol bounce and subtle directional nudge.
private struct MediaTransportButton: View {
    let systemName: String
    let size: CGFloat
    let nudgeX: CGFloat
    let enabled: Bool
    let usesLiquidGlass: Bool
    let reduceMotion: Bool
    let helpText: String
    let action: () -> Void

    @State private var tapCount: Int = 0
    @State private var isNudging: Bool = false

    var body: some View {
        Button {
            if !reduceMotion {
                tapCount += 1
                isNudging = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(140))
                    isNudging = false
                }
            }
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .symbolEffect(.bounce.byLayer, value: tapCount)
                .offset(x: isNudging ? nudgeX : 0)
                .animation(reduceMotion ? .none : .spring(response: 0.24, dampingFraction: 0.65), value: isNudging)
                .frame(width: 28, height: 28)
                .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass)
        }
        .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.35)
        .help(helpText)
    }
}

/// Interactive iOS Dynamic Island progress scrubber shown only inside the expanded Now Playing card.
/// Expands cleanly on pointer hover or scrub drag with spring physics (zero idle timers).
private struct MediaProgressBar: View {
    let elapsed: TimeInterval
    let duration: TimeInterval
    let canSeek: Bool
    let accentColor: Color
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    let onSeek: (TimeInterval) -> Void

    @State private var dragProgress: Double?
    @State private var isHovering: Bool = false

    private var isInteracting: Bool {
        canSeek && duration > 0 && (isHovering || dragProgress != nil)
    }

    private var trackHeight: CGFloat {
        isInteracting ? 7.0 : 4.0
    }

    private var effectiveProgress: Double {
        if let dragProgress { return dragProgress }
        guard duration > 0 else { return 0 }
        return min(max(elapsed / duration, 0), 1)
    }

    private var displayedSeconds: TimeInterval {
        if let dragProgress, duration > 0 {
            return dragProgress * duration
        }
        return elapsed
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(MediaTimeFormatter.format(displayedSeconds))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(dragProgress != nil ? IslandTheme.primaryText : IslandTheme.secondaryText)
                .contentTransition(.numericText())
                .frame(width: 34, alignment: .leading)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fillWidth = width * effectiveProgress

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(usesLiquidGlass ? (isInteracting ? 0.18 : 0.13) : (isInteracting ? 0.20 : 0.14)))
                        .frame(height: trackHeight)
                        .overlay {
                            if usesLiquidGlass {
                                Capsule()
                                    .strokeBorder(Color.white.opacity(isInteracting ? 0.22 : 0.14), lineWidth: 0.45)
                            }
                        }

                    Capsule()
                        .fill(accentColor)
                        .frame(width: fillWidth, height: trackHeight)
                        .overlay {
                            if usesLiquidGlass && fillWidth > 2 {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white.opacity(isInteracting ? 0.42 : 0.35), Color.clear],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: fillWidth, height: trackHeight)
                            }
                        }
                        .shadow(
                            color: isInteracting ? accentColor.opacity(0.35) : .clear,
                            radius: isInteracting ? 4 : 0,
                            x: 0,
                            y: 0
                        )
                }
                .animation(
                    (reduceMotion || dragProgress != nil) ? .none : .linear(duration: 0.25),
                    value: effectiveProgress
                )
                .animation(
                    reduceMotion ? .none : .spring(response: 0.24, dampingFraction: 0.76),
                    value: isInteracting
                )
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onHover { hovering in
                    isHovering = hovering
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard canSeek, duration > 0 else { return }
                            dragProgress = min(max(value.location.x / width, 0), 1)
                        }
                        .onEnded { value in
                            guard canSeek, duration > 0 else {
                                dragProgress = nil
                                return
                            }
                            let finalRatio = min(max(value.location.x / width, 0), 1)
                            dragProgress = nil
                            onSeek(finalRatio * duration)
                        }
                )
            }
            .frame(height: 14)

            Text(duration > 0 ? MediaTimeFormatter.format(duration) : "--:--")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(isInteracting ? IslandTheme.secondaryText : IslandTheme.tertiaryText)
                .frame(width: 34, alignment: .trailing)
        }
        .animation(reduceMotion ? .none : .easeOut(duration: 0.16), value: isInteracting)
    }
}
