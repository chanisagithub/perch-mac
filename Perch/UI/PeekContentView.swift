import SwiftUI

/// Brief status banner shown in the `.peek` presentation state.
struct PeekContentView: View {
    let layout: IslandScreenLayout
    let event: IslandEvent?
    let nowPlaying: NowPlayingViewState?
    let volume: VolumeSnapshot?
    let appPalette: AppColorPalette

    private var isNowPlayingPeek: Bool {
        if case .nowPlaying = event?.kind, nowPlaying != nil { return true }
        return false
    }

    private var isVolumePeek: Bool {
        event?.id == PowerDevicesModule.volumeEventID && volume != nil
    }

    var body: some View {
        let accent = resolvedAccentColor()

        if layout.hasNotch {
            // Flank the physical notch cleanly so text is never obscured by the camera housing.
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    if isNowPlayingPeek, let media = nowPlaying {
                        CompactArtworkThumbnail(
                            artwork: media.artwork,
                            size: 20,
                            cornerRadius: 5,
                            placeholderAccent: appPalette.accent
                        )
                    } else {
                        Image(systemName: event?.kind.symbolName ?? "bird")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(accent)
                    }

                    Text(event?.kind.primaryLabel ?? "")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)

                Color.clear
                    .frame(width: max(0, (layout.hardwareNotchSize?.width ?? 180) - 8))

                HStack(spacing: 6) {
                    if isVolumePeek, let vol = volume {
                        MiniLevelBar(
                            value: vol.isMuted ? 0 : vol.volume,
                            fill: vol.isMuted ? IslandTheme.tertiaryText : IslandTheme.primaryText
                        )
                        .frame(width: 42, height: 4)

                        Text(vol.isMuted ? "0%" : "\(vol.percentage)%")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(IslandTheme.secondaryText)
                    } else {
                        if let secondary = event?.kind.secondaryLabel {
                            Text(secondary)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(IslandTheme.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 10) {
                if isNowPlayingPeek, let media = nowPlaying {
                    CompactArtworkThumbnail(
                        artwork: media.artwork,
                        size: 26,
                        cornerRadius: 6,
                        placeholderAccent: appPalette.accent
                    )
                } else {
                    Image(systemName: event?.kind.symbolName ?? "bird")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 24, height: 24)
                        .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                if isVolumePeek, let vol = volume {
                    MiniLevelBar(
                        value: vol.isMuted ? 0 : vol.volume,
                        fill: vol.isMuted ? IslandTheme.tertiaryText : IslandTheme.accentCoral
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 5)

                    Text(vol.isMuted ? "Muted" : "\(vol.percentage)%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(IslandTheme.secondaryText)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event?.kind.primaryLabel ?? "")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(IslandTheme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if let secondary = event?.kind.secondaryLabel {
                            Text(secondary)
                                .font(.system(size: 10.5, weight: .regular))
                                .foregroundStyle(IslandTheme.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 4)

                    Circle()
                        .fill(accent)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func resolvedAccentColor() -> Color {
        if case .nowPlaying = event?.kind {
            return appPalette.accent
        }
        if case let .power(_, _, level, isCharging) = event?.kind {
            if isCharging { return IslandTheme.accentMint }
            if let level, level <= 0.20 { return IslandTheme.accentCoral }
            return IslandTheme.primaryText
        }
        return IslandTheme.accentColor(for: event?.priority ?? .idle)
    }
}

struct MiniLevelBar: View {
    let value: Double
    let fill: Color

    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule().fill(fill).frame(width: geo.size.width * clamped)
            }
        }
    }
}
