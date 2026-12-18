import AppKit
import SwiftUI

/// Collapsed state content.
/// Uses GPU-composited Core Animation for the Now Playing equalizer so app CPU remains ~0.0%
/// while playing, and strictly zero animations at rest or while suppressed.
struct CompactContentView: View {
    let layout: IslandScreenLayout
    let activeEvent: IslandEvent?
    let nowPlaying: NowPlayingViewState?
    let agentSessions: [AgentSession]
    let appPalette: AppColorPalette
    var matchActiveAppAppearance: Bool = true
    let usesLiquidGlass: Bool
    let showIdlePillOnNotchless: Bool
    var reduceMotion: Bool = false
    var isSuppressed: Bool = false

    private var waveformAccentRGB: AppIconColorExtractor.RGBTriple {
        if matchActiveAppAppearance, let artworkRGB = nowPlaying?.artworkAccent {
            return artworkRGB
        }
        return appPalette.rgbTriple
    }

    var body: some View {
        if layout.hasPhysicalCutout {
            notchedCompactBody
        } else {
            notchlessCompactBody
        }
    }

    @ViewBuilder
    private var notchedCompactBody: some View {
        if let activeEvent {
            // Wings flank the physical camera cutout so status remains visible without moving the window.
            HStack(spacing: 0) {
                notchedLeftWing(for: activeEvent)
                    .frame(width: 24)
                    .padding(.leading, layout.cutoutKind == .dynamicIsland ? 8 : 10)

                Spacer(minLength: layout.centerCameraClearanceWidth)

                notchedRightWing(for: activeEvent)
                    .frame(width: 24)
                    .padding(.trailing, layout.cutoutKind == .dynamicIsland ? 8 : 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(
                reduceMotion
                    ? .opacity
                    : .opacity.combined(with: .scale(scale: 0.90))
            )
        } else {
            // Blends seamlessly with the physical hardware notch bezel.
            Color.clear
        }
    }

    @ViewBuilder
    private func notchedLeftWing(for event: IslandEvent) -> some View {
        switch event.kind {
        case let .nowPlaying(_, _, isPlaying) where nowPlaying != nil:
            let trackID = nowPlaying?.track.trackID ?? ""
            CompactArtworkThumbnail(
                artwork: nowPlaying?.artwork,
                size: 17,
                cornerRadius: 4,
                placeholderAccent: appPalette.accent,
                usesLiquidGlass: usesLiquidGlass
            )
            .id(trackID)
            .scaleEffect((!reduceMotion && !isPlaying) ? 0.92 : 1.0)
            .opacity(isPlaying ? 1.0 : 0.78)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.88)))
            .animation(reduceMotion ? .none : .spring(response: 0.36, dampingFraction: 0.78), value: isPlaying)
            .animation(reduceMotion ? .none : .spring(response: 0.34, dampingFraction: 0.82), value: trackID)
        case .agent:
            let color = primaryAgentAccentColor(fallback: event.priority)
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
        case let .timer(_, _, isPaused, _):
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isPaused ? IslandTheme.accentAmber : IslandTheme.accentCoral)
        default:
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IslandTheme.accentColor(for: event.priority))
        }
    }

    @ViewBuilder
    private func notchedRightWing(for event: IslandEvent) -> some View {
        switch event.kind {
        case let .nowPlaying(_, _, isPlaying):
            DynamicIslandWaveformView(
                isPlaying: isPlaying,
                accentRGB: waveformAccentRGB,
                preset: .compactNotch,
                reduceMotion: reduceMotion,
                isSuppressed: isSuppressed
            )
        case let .agent(sessionCount, _, _, _):
            let color = primaryAgentAccentColor(fallback: event.priority)
            if sessionCount > 1 {
                Text("\(sessionCount)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
            }
        case let .timer(_, endsAt, isPaused, pausedRemaining):
            if !isPaused, let endsAt, endsAt > Date() {
                Text(endsAt, style: .timer)
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(IslandTheme.accentCoral)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            } else {
                Text(IslandTimerFormatter.format(pausedRemaining))
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(IslandTheme.accentAmber)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
        default:
            Circle()
                .fill(IslandTheme.accentColor(for: event.priority))
                .frame(width: 6, height: 6)
        }
    }

    @ViewBuilder
    private var notchlessCompactBody: some View {
        if let activeEvent {
            HStack(spacing: 6) {
                if case let .nowPlaying(_, _, isPlaying) = activeEvent.kind, let media = nowPlaying {
                    CompactArtworkThumbnail(
                        artwork: media.artwork,
                        size: 14,
                        cornerRadius: 3,
                        placeholderAccent: appPalette.accent,
                        usesLiquidGlass: usesLiquidGlass
                    )
                    .id(media.track.trackID)
                    .scaleEffect((!reduceMotion && !isPlaying) ? 0.92 : 1.0)
                    .opacity(isPlaying ? 1.0 : 0.78)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.88)))
                    .animation(reduceMotion ? .none : .spring(response: 0.36, dampingFraction: 0.78), value: isPlaying)
                    .animation(reduceMotion ? .none : .spring(response: 0.34, dampingFraction: 0.82), value: media.track.trackID)
                } else {
                    Image(systemName: activeEvent.kind.symbolName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(
                            isAgentEvent(activeEvent)
                                ? primaryAgentAccentColor(fallback: activeEvent.priority)
                                : IslandTheme.accentColor(for: activeEvent.priority)
                        )
                }

                Text(activeEvent.kind.primaryLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(IslandTheme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 2)

                if case let .nowPlaying(_, _, isPlaying) = activeEvent.kind {
                    DynamicIslandWaveformView(
                        isPlaying: isPlaying,
                        accentRGB: waveformAccentRGB,
                        preset: .compactPill,
                        reduceMotion: reduceMotion,
                        isSuppressed: isSuppressed
                    )
                } else if case let .timer(_, endsAt, isPaused, pausedRemaining) = activeEvent.kind {
                    if !isPaused, let endsAt, endsAt > Date() {
                        Text(endsAt, style: .timer)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IslandTheme.accentCoral)
                            .monospacedDigit()
                            .lineLimit(1)
                    } else {
                        Text(IslandTimerFormatter.format(pausedRemaining))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IslandTheme.accentAmber)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                } else {
                    Circle()
                        .fill(
                            isAgentEvent(activeEvent)
                                ? primaryAgentAccentColor(fallback: activeEvent.priority)
                                : IslandTheme.accentColor(for: activeEvent.priority)
                        )
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if showIdlePillOnNotchless {
            HStack(spacing: 5) {
                PerchLogoBadge(size: 11, monochrome: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }

    private func isAgentEvent(_ event: IslandEvent) -> Bool {
        if case .agent = event.kind { return true }
        return false
    }

    private func primaryAgentAccentColor(fallback priority: EventPriority) -> Color {
        if let primary = agentSessions.first {
            return IslandTheme.accentColor(for: primary.status)
        }
        return IslandTheme.accentColor(for: priority)
    }
}

/// Downscaled square album artwork badge with a quiet fallback symbol when art is unavailable.
struct CompactArtworkThumbnail: View {
    let artwork: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat
    var placeholderAccent: Color = IslandTheme.accentCoral
    var usesLiquidGlass: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Group {
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    placeholderAccent.opacity(usesLiquidGlass ? 0.28 : 0.22)
                    if usesLiquidGlass {
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    Image(systemName: "music.note")
                        .font(.system(size: max(8, size * 0.52), weight: .semibold))
                        .foregroundStyle(placeholderAccent)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                usesLiquidGlass
                    ? AnyShapeStyle(IslandTheme.specularRimGradient(topOpacity: 0.32, bottomOpacity: 0.08))
                    : AnyShapeStyle(Color.white.opacity(0.14)),
                lineWidth: usesLiquidGlass ? 0.7 : 0.5
            )
        )
        .shadow(color: usesLiquidGlass ? Color.black.opacity(0.28) : .clear, radius: size >= 32 ? 6 : 2, x: 0, y: size >= 32 ? 3 : 1)
    }
}
