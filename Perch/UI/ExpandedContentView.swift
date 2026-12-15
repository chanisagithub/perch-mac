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
    let appPalette: AppColorPalette
    let matchActiveAppAppearance: Bool
    let activeAgentAppIcon: NSImage?
    let onTogglePin: () -> Void
    let onOpenSettings: () -> Void
    let onDismissEvent: (String) -> Void
    let onMediaCommand: (MediaCommand) -> Void
    let onDismissAgentSession: (String) -> Void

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
            return nil
        }
    }

    private var headerRow: some View {
        let usesCustomAppAccent = matchActiveAppAppearance && appPalette != .perchDefault

        return HStack(spacing: 8) {
            headerLeadingIcon

            if let badge = headerBadgeText {
                Text(badge)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(usesCustomAppAccent ? appPalette.accent : IslandTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        usesCustomAppAccent ? appPalette.accent.opacity(0.16) : IslandTheme.surfaceCard,
                        in: Capsule()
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
                helpText: snapshot.isPinnedExpanded ? "Unpin island" : "Keep island expanded",
                action: onTogglePin
            )

            headerIconButton(
                systemName: "gearshape",
                tint: IslandTheme.secondaryText,
                helpText: "Open Perch Settings",
                action: onOpenSettings
            )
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
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(IslandTheme.surfaceCard, in: Capsule())
    }

    private func batteryHeaderBadge(_ battery: BatterySnapshot) -> some View {
        let tint: Color = battery.isCharging
            ? IslandTheme.accentMint
            : ((!battery.isOnACPower && battery.percentage <= 20) ? IslandTheme.accentCoral : IslandTheme.secondaryText)

        return HStack(spacing: 4) {
            Image(systemName: battery.symbolName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(tint)
            Text("\(battery.percentage)%")
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(IslandTheme.secondaryText)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(IslandTheme.surfaceCard, in: Capsule())
    }

    @ViewBuilder
    private var mainBody: some View {
        if let activeEvent = snapshot.activeEvent {
            switch activeEvent.kind {
            case .agent where !agentSessions.isEmpty:
                agentsCard(agentSessions)

            case .nowPlaying where nowPlaying != nil:
                if let media = nowPlaying {
                    VStack(spacing: 8) {
                        nowPlayingCard(media)
                        if !agentSessions.isEmpty {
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
            agentsCard(agentSessions)
        } else {
            idleStatusCard
        }
    }

    // MARK: - Coding Agents Multi-Session Card

    private func agentsCard(_ sessions: [AgentSession]) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 6) {
                ForEach(sessions) { session in
                    agentSessionRow(session)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
        )
    }

    private func agentSessionRow(_ session: AgentSession) -> some View {
        let color = IslandTheme.accentColor(for: session.status)

        return HStack(spacing: 8) {
            Circle()
                .fill(color)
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
                .background(color.opacity(0.16), in: Capsule())

            Button {
                onDismissAgentSession(session.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .frame(width: 18, height: 18)
                    .background(Color.white.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Dismiss session")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.white.opacity(session.status == .needsInput ? 0.06 : 0.02), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
        )
    }

    // MARK: - Now Playing Card

    private func nowPlayingCard(_ media: NowPlayingViewState) -> some View {
        let track = media.track
        let palette = matchActiveAppAppearance
            ? AppAppearanceResolver.palette(forBundleIdentifier: track.bundleIdentifier)
            : .perchDefault

        return VStack(spacing: 8) {
            HStack(spacing: 12) {
                CompactArtworkThumbnail(
                    artwork: media.artwork,
                    size: 50,
                    cornerRadius: 10,
                    placeholderAccent: palette.accent
                )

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
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    mediaTransportButton(
                        systemName: "backward.fill",
                        size: 12,
                        enabled: track.canPrevious,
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
                            .frame(width: 30, height: 30)
                            .background(palette.accent, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!track.canPlayPause)
                    .opacity(track.canPlayPause ? 1.0 : 0.4)
                    .help(track.isPlaying ? "Pause" : "Play")

                    mediaTransportButton(
                        systemName: "forward.fill",
                        size: 12,
                        enabled: track.canNext,
                        helpText: "Next Track"
                    ) {
                        onMediaCommand(.nextTrack)
                    }
                }
            }

            MediaProgressBar(
                elapsed: media.displayedElapsed,
                duration: track.duration,
                canSeek: track.canSeek,
                accentColor: palette.accent,
                onSeek: { seconds in
                    onMediaCommand(.seek(seconds))
                }
            )

            if let activeLyric {
                Text(activeLyric.current.text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(IslandTheme.primaryText.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background {
            ZStack {
                IslandTheme.surfaceCard
                if matchActiveAppAppearance && palette != .perchDefault {
                    LinearGradient(
                        colors: [palette.subtleCardTint, Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    (matchActiveAppAppearance && palette != .perchDefault) ? palette.subtleCardStroke : IslandTheme.surfaceCardStroke,
                    lineWidth: 0.6
                )
        )
    }

    private func mediaTransportButton(
        systemName: String,
        size: CGFloat,
        enabled: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .frame(width: 26, height: 26)
                .background(Color.white.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.35)
        .help(helpText)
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
                    .frame(width: 36, height: 36)
                    .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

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
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }

            if let level {
                MiniLevelBar(value: level, fill: accent)
                    .frame(height: 5)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
        )
    }

    private func volumeNoticeCard(_ vol: VolumeSnapshot, eventID: String) -> some View {
        let fill = vol.isMuted ? IslandTheme.tertiaryText : IslandTheme.accentCoral

        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: vol.symbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(fill)
                    .frame(width: 36, height: 36)
                    .background(fill.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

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
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }

            MiniLevelBar(value: vol.isMuted ? 0 : vol.volume, fill: fill)
                .frame(height: 5)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
        )
    }

    // MARK: - Generic Notice & Idle Cards

    private func activeEventCard(_ event: IslandEvent) -> some View {
        let accent = IslandTheme.accentColor(for: event.priority)

        return HStack(spacing: 12) {
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 38, height: 38)
                .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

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
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
        )
    }

    private var idleStatusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(IslandTheme.accentCoral.opacity(0.14))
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
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
        )
    }

    private func headerIconButton(
        systemName: String,
        tint: Color,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

/// Interactive progress scrubber shown only inside the expanded Now Playing card.
private struct MediaProgressBar: View {
    let elapsed: TimeInterval
    let duration: TimeInterval
    let canSeek: Bool
    let accentColor: Color
    let onSeek: (TimeInterval) -> Void

    @State private var dragProgress: Double?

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
                .foregroundStyle(IslandTheme.secondaryText)
                .frame(width: 34, alignment: .leading)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fillWidth = width * effectiveProgress

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .frame(height: 4)

                    Capsule()
                        .fill(accentColor)
                        .frame(width: fillWidth, height: 4)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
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
                .foregroundStyle(IslandTheme.tertiaryText)
                .frame(width: 34, alignment: .trailing)
        }
    }
}
