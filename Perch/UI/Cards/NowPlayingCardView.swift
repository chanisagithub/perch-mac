import SwiftUI

/// Expanded card view for the Now Playing module (artwork, track info, transport controls,
/// interactive scrubber, and optional synced lyric line).
struct NowPlayingCardView: View {
    let media: NowPlayingViewState
    let activeLyric: ActiveLyric?
    let matchActiveAppAppearance: Bool
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    let onMediaCommand: (MediaCommand) -> Void

    var body: some View {
        let track = media.track
        let palette = matchActiveAppAppearance
            ? AppAppearanceResolver.palette(forBundleIdentifier: track.bundleIdentifier)
            : .perchDefault
        let cardAccent: Color? = (matchActiveAppAppearance && palette != .perchDefault) ? palette.accent : nil
        let artworkGlowRGB = matchActiveAppAppearance ? (media.artworkAccent ?? palette.rgbTriple) : palette.rgbTriple
        let artworkGlowColor = Color(red: artworkGlowRGB.red, green: artworkGlowRGB.green, blue: artworkGlowRGB.blue)

        VStack(spacing: 8) {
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
