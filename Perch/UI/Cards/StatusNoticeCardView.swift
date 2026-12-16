import SwiftUI

/// Generic notice, idle status, and asynchronous drop-preparation progress cards.
struct ActiveEventCardView: View {
    let event: IslandEvent
    let queuedCount: Int
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    let onDismiss: () -> Void

    var body: some View {
        let accent = IslandTheme.accentColor(for: event.priority)

        HStack(spacing: 12) {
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

                if queuedCount > 1 {
                    Text("+\(queuedCount - 1) more in queue")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(IslandTheme.tertiaryText)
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
            .help("Dismiss")
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: accent, cornerRadius: 14)
    }
}

struct IdleStatusCardView: View {
    let displayName: String
    let weatherStatus: WeatherStatus
    let temperatureUnit: TemperatureUnit
    let usesLiquidGlass: Bool

    var body: some View {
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
                    Text(displayName)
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
}

struct DropPreparationCardView: View {
    let progress: DropPreparationProgress
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(IslandTheme.accentCoral.opacity(usesLiquidGlass ? 0.22 : 0.16))
                    ProgressView()
                        .controlSize(.small)
                        .tint(IslandTheme.accentCoral)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(progress.target == .airDrop ? "Preparing AirDrop…" : "Saving to Shelf…")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)

                    Text(
                        progress.totalCount > 1
                            ? "Receiving \(progress.completedCount) of \(progress.totalCount) items"
                            : "Receiving promised file"
                    )
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(IslandTheme.secondaryText)
                }

                Spacer(minLength: 4)
            }

            if progress.totalCount > 1 {
                MiniLevelBar(
                    value: progress.fractionCompleted,
                    fill: IslandTheme.accentCoral,
                    usesLiquidGlass: usesLiquidGlass,
                    reduceMotion: reduceMotion
                )
                .frame(height: 5)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: IslandTheme.accentCoral, cornerRadius: 14)
    }
}
