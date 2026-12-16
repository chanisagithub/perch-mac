import SwiftUI

/// Expanded card views for the Power & Devices module (battery/charging alerts and audio volume).
struct PowerNoticeCardView: View {
    let title: String
    let detail: String
    let level: Double?
    let isCharging: Bool
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    let onDismiss: () -> Void

    var body: some View {
        let isLow = !isCharging && (level ?? 1.0) <= 0.20
        let accent = isCharging ? IslandTheme.accentMint : (isLow ? IslandTheme.accentCoral : IslandTheme.primaryText)

        VStack(spacing: 10) {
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

                Button(action: onDismiss) {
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
}

struct VolumeNoticeCardView: View {
    let volume: VolumeSnapshot
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    let onDismiss: () -> Void

    var body: some View {
        let fill = volume.isMuted ? IslandTheme.tertiaryText : IslandTheme.accentCoral

        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: volume.symbolName)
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
                    Text(volume.deviceName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(volume.isMuted ? "Muted" : "Volume · \(volume.percentage)%")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(IslandTheme.secondaryText)
                }

                Spacer(minLength: 4)

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .frame(width: 22, height: 22)
                        .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass)
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
            }

            MiniLevelBar(value: volume.isMuted ? 0 : volume.volume, fill: fill, usesLiquidGlass: usesLiquidGlass, reduceMotion: reduceMotion)
                .frame(height: 5)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: volume.isMuted ? nil : fill, cornerRadius: 14)
    }
}
