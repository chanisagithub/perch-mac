import SwiftUI

/// Expanded live status surface shown on hover or when pinned open.
struct ExpandedContentView: View {
    let layout: IslandScreenLayout
    let snapshot: IslandStateSnapshot
    let nowPlaying: NowPlayingViewState?
    let onTogglePin: () -> Void
    let onOpenSettings: () -> Void
    let onDismissEvent: (String) -> Void
    let onMediaCommand: (MediaCommand) -> Void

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

    private var headerBadgeText: String {
        if case .nowPlaying = snapshot.activeEvent?.kind, let media = nowPlaying {
            return media.track.shortAppName
        }
        return layout.geometryBadgeText
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            PerchLogoBadge(size: 15)

            Text("Perch")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(IslandTheme.primaryText)

            Text(headerBadgeText)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(IslandTheme.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(IslandTheme.surfaceCard, in: Capsule())

            Spacer(minLength: 6)

            headerIconButton(
                systemName: snapshot.isPinnedExpanded ? "pin.fill" : "pin",
                tint: snapshot.isPinnedExpanded ? IslandTheme.accentCoral : IslandTheme.secondaryText,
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
    private var mainBody: some View {
        if let activeEvent = snapshot.activeEvent {
            if case .nowPlaying = activeEvent.kind, let media = nowPlaying {
                nowPlayingCard(media)
            } else {
                activeEventCard(activeEvent)
            }
        } else {
            idleStatusCard
        }
    }

    private func nowPlayingCard(_ media: NowPlayingViewState) -> some View {
        let track = media.track

        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                CompactArtworkThumbnail(artwork: media.artwork, size: 54, cornerRadius: 11)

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
                            .foregroundStyle(Color.black)
                            .frame(width: 30, height: 30)
                            .background(IslandTheme.accentCoral, in: Circle())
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
                onSeek: { seconds in
                    onMediaCommand(.seek(seconds))
                }
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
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

                Text(layout.displayName)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(IslandTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text("No media playing")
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
                        .fill(IslandTheme.accentCoral)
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
