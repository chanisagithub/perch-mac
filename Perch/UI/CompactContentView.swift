import AppKit
import SwiftUI

/// Collapsed state content.
/// Strictly zero continuous animations at rest to preserve 0.0–0.1% idle CPU.
struct CompactContentView: View {
    let layout: IslandScreenLayout
    let activeEvent: IslandEvent?
    let nowPlaying: NowPlayingViewState?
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
        if case .nowPlaying = event.kind, let media = nowPlaying {
            CompactArtworkThumbnail(artwork: media.artwork, size: 17, cornerRadius: 4)
        } else {
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IslandTheme.accentColor(for: event.priority))
        }
    }

    @ViewBuilder
    private func notchedRightWing(for event: IslandEvent) -> some View {
        if case let .nowPlaying(_, _, isPlaying) = event.kind {
            if isPlaying {
                // Static 3-bar icon (zero continuous animation in collapsed state).
                HStack(alignment: .bottom, spacing: 1.5) {
                    Capsule().frame(width: 2, height: 6)
                    Capsule().frame(width: 2, height: 10)
                    Capsule().frame(width: 2, height: 7)
                }
                .foregroundStyle(IslandTheme.accentCoral)
            } else {
                Image(systemName: "pause.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(IslandTheme.secondaryText)
            }
        } else {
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
                    CompactArtworkThumbnail(artwork: media.artwork, size: 14, cornerRadius: 3)
                } else {
                    Image(systemName: activeEvent.kind.symbolName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTheme.accentColor(for: activeEvent.priority))
                }

                Text(activeEvent.kind.primaryLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(IslandTheme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 2)

                if case let .nowPlaying(_, _, isPlaying) = activeEvent.kind {
                    Circle()
                        .fill(isPlaying ? IslandTheme.accentCoral : IslandTheme.tertiaryText)
                        .frame(width: 5, height: 5)
                } else {
                    Circle()
                        .fill(IslandTheme.accentColor(for: activeEvent.priority))
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if showIdlePillOnNotchless {
            HStack(spacing: 6) {
                PerchLogoBadge(size: 11, monochrome: true)
                Text("Perch")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(IslandTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }
}

/// Downscaled square album artwork badge with a quiet fallback symbol when art is unavailable.
struct CompactArtworkThumbnail: View {
    let artwork: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    IslandTheme.accentCoral.opacity(0.20)
                    Image(systemName: "music.note")
                        .font(.system(size: max(8, size * 0.52), weight: .semibold))
                        .foregroundStyle(IslandTheme.accentCoral)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
        )
    }
}
