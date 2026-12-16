import SwiftUI

/// Dedicated expanded card view for Shortcuts-driven countdown timers.
/// Renders live countdown digits and progress strictly while visible (zero idle timers).
struct TimerCardView: View {
    let timer: IslandTimerState
    let usesLiquidGlass: Bool
    let isSuppressed: Bool
    var reduceMotion: Bool = false
    let onTogglePause: () -> Void
    let onAddMinute: () -> Void
    let onStop: () -> Void

    var body: some View {
        let accent = timer.isPaused ? IslandTheme.accentAmber : IslandTheme.accentCoral

        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: timer.isPaused ? "pause.fill" : "timer")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 36)
                    .background(
                        accent.opacity(usesLiquidGlass ? 0.22 : 0.16),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay {
                        if usesLiquidGlass {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    IslandTheme.specularRimGradient(accent: accent, topOpacity: 0.28, bottomOpacity: 0.06),
                                    lineWidth: 0.6
                                )
                        }
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(timer.label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    countdownText
                        .font(.system(size: 19, weight: .semibold, design: .monospaced))
                        .foregroundStyle(timer.isPaused ? IslandTheme.accentAmber : IslandTheme.primaryText)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        Button(action: onAddMinute) {
                            Text("+1m")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IslandTheme.secondaryText)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .perchGlassPill(usesLiquidGlass: usesLiquidGlass, interactive: true)
                        }
                        .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion, hoverScale: 1.04, pressScale: 0.94))
                        .help("Add 1 minute")
                        .accessibilityLabel("Add 1 minute to timer")

                        if !timer.isFinished {
                            Button(action: onTogglePause) {
                                Image(systemName: timer.isPaused ? "play.fill" : "pause.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(IslandTheme.primaryText)
                                    .contentTransition(.symbolEffect(.replace))
                                    .frame(width: 28, height: 28)
                                    .perchGlassCircleButton(
                                        usesLiquidGlass: usesLiquidGlass,
                                        tint: accent.opacity(0.28),
                                        fallbackFill: accent.opacity(0.22)
                                    )
                            }
                            .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
                            .help(timer.isPaused ? "Resume timer" : "Pause timer")
                            .accessibilityLabel(timer.isPaused ? "Resume timer" : "Pause timer")
                        }

                        Button(action: onStop) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(IslandTheme.secondaryText)
                                .frame(width: 24, height: 24)
                                .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass)
                        }
                        .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
                        .help("Stop timer")
                        .accessibilityLabel("Stop timer")
                    }
                }
            }

            progressBar(accent: accent)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: accent, cornerRadius: 14)
    }

    @ViewBuilder
    private var countdownText: some View {
        switch timer.phase {
        case let .running(startedAt, endsAt):
            if endsAt > startedAt {
                Text(timerInterval: startedAt...endsAt, countsDown: true)
            } else {
                Text("0:00")
            }
        case let .paused(remaining):
            Text(IslandTimerFormatter.format(remaining))
        case .finished:
            Text("Done")
        }
    }

    @ViewBuilder
    private func progressBar(accent: Color) -> some View {
        if timer.isRunning && !isSuppressed {
            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                MiniLevelBar(
                    value: timer.progress(at: context.date),
                    fill: accent,
                    usesLiquidGlass: usesLiquidGlass,
                    reduceMotion: reduceMotion
                )
                .frame(height: 5)
            }
        } else {
            MiniLevelBar(
                value: timer.progress(at: Date()),
                fill: accent,
                usesLiquidGlass: usesLiquidGlass,
                reduceMotion: reduceMotion
            )
            .frame(height: 5)
        }
    }
}
