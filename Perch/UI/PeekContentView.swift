import SwiftUI

/// Brief status banner shown in the `.peek` presentation state.
struct PeekContentView: View {
    let layout: IslandScreenLayout
    let event: IslandEvent?
    let nowPlaying: NowPlayingViewState?
    let volume: VolumeSnapshot?
    let appPalette: AppColorPalette
    var matchActiveAppAppearance: Bool = true
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    var isSuppressed: Bool = false

    private var isNowPlayingPeek: Bool {
        if case .nowPlaying = event?.kind, nowPlaying != nil { return true }
        return false
    }

    private var isVolumePeek: Bool {
        event?.id == PowerDevicesModule.volumeEventID && volume != nil
    }

    private var isDropPreparingPeek: Bool {
        event?.id == DropZoneModule.preparingEventID
    }

    private var waveformAccentRGB: AppIconColorExtractor.RGBTriple {
        if matchActiveAppAppearance, let artworkRGB = nowPlaying?.artworkAccent {
            return artworkRGB
        }
        return appPalette.rgbTriple
    }

    var body: some View {
        let accent = resolvedAccentColor()

        if layout.hasPhysicalCutout {
            let horizontalPadding: CGFloat = layout.cutoutKind == .dynamicIsland ? 14 : 18
            // Flank the physical camera cutout cleanly with horizontal wings so title & artist
            // are clearly readable without clipping behind the camera housing.
            HStack(spacing: 6) {
                HStack(spacing: 7) {
                    if isNowPlayingPeek, let media = nowPlaying {
                        CompactArtworkThumbnail(
                            artwork: media.artwork,
                            size: 18,
                            cornerRadius: 4.5,
                            placeholderAccent: appPalette.accent,
                            usesLiquidGlass: usesLiquidGlass
                        )
                        .id(media.track.trackID)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.88)))
                        .animation(reduceMotion ? .none : .spring(response: 0.34, dampingFraction: 0.80), value: media.track.trackID)
                    } else {
                        Image(systemName: event?.kind.symbolName ?? "bird")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent)
                            .contentTransition(.symbolEffect(.replace))
                    }

                    Text(event?.kind.primaryLabel ?? "")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, horizontalPadding)

                Color.clear
                    .frame(width: max(0, layout.centerCameraClearanceWidth))

                HStack(spacing: 7) {
                    if isVolumePeek, let vol = volume {
                        MiniLevelBar(
                            value: vol.isMuted ? 0 : vol.volume,
                            fill: vol.isMuted ? IslandTheme.tertiaryText : IslandTheme.primaryText,
                            usesLiquidGlass: usesLiquidGlass,
                            reduceMotion: reduceMotion
                        )
                        .frame(width: 56, height: 4)

                        Text(vol.isMuted ? "0%" : "\(vol.percentage)%")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(IslandTheme.secondaryText)
                            .contentTransition(.numericText())
                    } else if case let .timer(_, endsAt, isPaused, pausedRemaining) = event?.kind {
                        if !isPaused, let endsAt, endsAt > Date() {
                            Text(endsAt, style: .timer)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IslandTheme.accentCoral)
                                .monospacedDigit()
                                .lineLimit(1)
                        } else {
                            Text(IslandTimerFormatter.format(pausedRemaining))
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IslandTheme.accentAmber)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        Circle()
                            .fill(isPaused ? IslandTheme.accentAmber : IslandTheme.accentCoral)
                            .frame(width: 6, height: 6)
                    } else {
                        let rightLabel = event?.kind.secondaryLabel ?? (isNowPlayingPeek ? nowPlaying?.track.shortAppName : nil)
                        if let rightLabel, !rightLabel.isEmpty {
                            Text(rightLabel)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(IslandTheme.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if isNowPlayingPeek, let media = nowPlaying {
                            DynamicIslandWaveformView(
                                isPlaying: media.track.isPlaying,
                                accentRGB: waveformAccentRGB,
                                preset: .peek,
                                reduceMotion: reduceMotion,
                                isSuppressed: isSuppressed
                            )
                        } else if isDropPreparingPeek {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(IslandTheme.accentCoral)
                        } else {
                            Circle()
                                .fill(accent)
                                .frame(width: 6, height: 6)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, horizontalPadding)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 10) {
                if isNowPlayingPeek, let media = nowPlaying {
                    CompactArtworkThumbnail(
                        artwork: media.artwork,
                        size: 26,
                        cornerRadius: 6,
                        placeholderAccent: appPalette.accent,
                        usesLiquidGlass: usesLiquidGlass
                    )
                    .id(media.track.trackID)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.88)))
                    .animation(reduceMotion ? .none : .spring(response: 0.34, dampingFraction: 0.80), value: media.track.trackID)
                } else {
                    let badgeShape = RoundedRectangle(cornerRadius: 7, style: .continuous)
                    Image(systemName: event?.kind.symbolName ?? "bird")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 24, height: 24)
                        .background(accent.opacity(usesLiquidGlass ? 0.22 : 0.16), in: badgeShape)
                        .overlay {
                            if usesLiquidGlass {
                                badgeShape.strokeBorder(
                                    IslandTheme.specularRimGradient(accent: accent, topOpacity: 0.28, bottomOpacity: 0.06),
                                    lineWidth: 0.55
                                )
                            }
                        }
                }

                if isVolumePeek, let vol = volume {
                    MiniLevelBar(
                        value: vol.isMuted ? 0 : vol.volume,
                        fill: vol.isMuted ? IslandTheme.tertiaryText : IslandTheme.accentCoral,
                        usesLiquidGlass: usesLiquidGlass,
                        reduceMotion: reduceMotion
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 5)

                    Text(vol.isMuted ? "Muted" : "\(vol.percentage)%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .contentTransition(.numericText())
                } else if case let .timer(_, endsAt, isPaused, pausedRemaining) = event?.kind {
                    Text(event?.kind.primaryLabel ?? "Timer")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    if !isPaused, let endsAt, endsAt > Date() {
                        Text(endsAt, style: .timer)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IslandTheme.accentCoral)
                            .monospacedDigit()
                            .lineLimit(1)
                    } else {
                        Text(IslandTimerFormatter.format(pausedRemaining))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IslandTheme.accentAmber)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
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

                    if isNowPlayingPeek, let media = nowPlaying {
                        DynamicIslandWaveformView(
                            isPlaying: media.track.isPlaying,
                            accentRGB: waveformAccentRGB,
                            preset: .peek,
                            reduceMotion: reduceMotion,
                            isSuppressed: isSuppressed
                        )
                    } else if isDropPreparingPeek {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(IslandTheme.accentCoral)
                    } else {
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                    }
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
        if case let .dropNotice(_, _, symbolName, isError) = event?.kind {
            if isError { return IslandTheme.accentCoral }
            if symbolName == "checkmark.circle.fill" { return IslandTheme.accentMint }
            return IslandTheme.accentCoral
        }
        if case let .timer(_, _, isPaused, _) = event?.kind {
            return isPaused ? IslandTheme.accentAmber : IslandTheme.accentCoral
        }
        return IslandTheme.accentColor(for: event?.priority ?? .idle)
    }
}

struct MiniLevelBar: View {
    let value: Double
    let fill: Color
    var usesLiquidGlass: Bool = false
    var reduceMotion: Bool = false

    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(value, 0), 1)
            let fillWidth = geo.size.width * clamped

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(usesLiquidGlass ? 0.14 : 0.16))
                    .overlay {
                        if usesLiquidGlass {
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.45)
                        }
                    }

                Capsule()
                    .fill(fill)
                    .frame(width: fillWidth)
                    .overlay {
                        if usesLiquidGlass && clamped > 0.02 {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.35), Color.clear],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: fillWidth)
                        }
                    }
            }
            .animation(
                reduceMotion ? .none : .spring(response: 0.24, dampingFraction: 0.82),
                value: clamped
            )
        }
    }
}
