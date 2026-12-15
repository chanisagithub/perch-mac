import AppKit
import SwiftUI

/// Collapsed state content.
/// Strictly zero continuous animations at rest to preserve 0.0–0.1% idle CPU.
struct CompactContentView: View {
    let layout: IslandScreenLayout
    let activeEvent: IslandEvent?
    let nowPlaying: NowPlayingViewState?
    let agentSessions: [AgentSession]
    let appPalette: AppColorPalette
    let usesLiquidGlass: Bool
    let showIdlePillOnNotchless: Bool

    var body: some View {
        if layout.hasNotch {
            notchedCompactBody
        } else {
            notchlessCompactBody
        }
    }

    @ViewBuilder
    private var notchedCompactBody: some View {
        if let activeEvent {
            // Wings flank the physical camera notch so status remains visible without moving the window.
            HStack(spacing: 0) {
                notchedLeftWing(for: activeEvent)
                    .frame(width: 24)
                    .padding(.leading, 10)

                Spacer(minLength: layout.hardwareNotchSize?.width ?? 180)

                notchedRightWing(for: activeEvent)
                    .frame(width: 24)
                    .padding(.trailing, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Blends seamlessly with the physical hardware notch bezel.
            Color.clear
        }
    }

    @ViewBuilder
    private func notchedLeftWing(for event: IslandEvent) -> some View {
        switch event.kind {
        case .nowPlaying where nowPlaying != nil:
            CompactArtworkThumbnail(
                artwork: nowPlaying?.artwork,
                size: 17,
                cornerRadius: 4,
                placeholderAccent: appPalette.accent,
                usesLiquidGlass: usesLiquidGlass
            )
        case .agent:
            let color = primaryAgentAccentColor(fallback: event.priority)
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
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
            if isPlaying {
                // Static 3-bar icon (zero continuous animation in collapsed state).
                HStack(alignment: .bottom, spacing: 1.5) {
                    Capsule().frame(width: 2, height: 6)
                    Capsule().frame(width: 2, height: 10)
                    Capsule().frame(width: 2, height: 7)
                }
                .foregroundStyle(appPalette.accent)
            } else {
                Image(systemName: "pause.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(IslandTheme.secondaryText)
            }
        case let .agent(sessionCount, _, _, _):
            let color = primaryAgentAccentColor(fallback: event.priority)
            if sessionCount > 1 {
                Text("\(sessionCount)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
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
                if case .nowPlaying = activeEvent.kind, let media = nowPlaying {
                    CompactArtworkThumbnail(
                        artwork: media.artwork,
                        size: 14,
                        cornerRadius: 3,
                        placeholderAccent: appPalette.accent,
                        usesLiquidGlass: usesLiquidGlass
                    )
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
                    Circle()
                        .fill(isPlaying ? appPalette.accent : IslandTheme.tertiaryText)
                        .frame(width: 5, height: 5)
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
