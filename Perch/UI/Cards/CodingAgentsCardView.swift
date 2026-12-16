import SwiftUI

/// Multi-session status card for the Coding Agents module.
struct CodingAgentsCardView: View {
    let sessions: [AgentSession]
    let appPalette: AppColorPalette
    let matchActiveAppAppearance: Bool
    let usesLiquidGlass: Bool
    let isSuppressed: Bool
    var reduceMotion: Bool = false
    let onDismissSession: (String) -> Void

    var body: some View {
        let cardAccent: Color? = (matchActiveAppAppearance && appPalette != .perchDefault) ? appPalette.accent : nil

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 6) {
                ForEach(sessions) { session in
                    sessionRow(session)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: cardAccent, cornerRadius: 14)
    }

    private func sessionRow(_ session: AgentSession) -> some View {
        let color = IslandTheme.accentColor(for: session.status)
        let shouldPulse = !reduceMotion && !isSuppressed && (session.status == .working || session.status == .needsInput)

        return HStack(spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.system(size: 7))
                .foregroundStyle(color)
                .symbolEffect(.pulse, options: .repeating, isActive: shouldPulse)
                .frame(width: 7, height: 7)

            Text(session.projectName)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(session.agent.displayName)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(IslandTheme.tertiaryText)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.white.opacity(0.06), in: Capsule())

            Spacer(minLength: 4)

            Text(session.status.label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .perchGlassPill(
                    usesLiquidGlass: usesLiquidGlass,
                    tint: color.opacity(0.22),
                    fallbackFill: color.opacity(0.16)
                )

            Button {
                onDismissSession(session.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .frame(width: 18, height: 18)
                    .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass, fallbackFill: Color.white.opacity(0.06))
            }
            .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
            .help("Dismiss session")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Color.white.opacity(session.status == .needsInput ? (usesLiquidGlass ? 0.09 : 0.06) : (usesLiquidGlass ? 0.04 : 0.02)),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            if usesLiquidGlass {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(session.status == .needsInput ? 0.14 : 0.06), lineWidth: 0.5)
            }
        }
    }
}

/// Compact one-line summary strip shown beneath Now Playing when coding sessions are also active.
struct CompactAgentsFooterView: View {
    let sessions: [AgentSession]
    let usesLiquidGlass: Bool

    var body: some View {
        let primary = sessions[0]
        let color = IslandTheme.accentColor(for: primary.status)
        let extra = sessions.count > 1 ? " +\(sessions.count - 1)" : ""

        HStack(spacing: 7) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)

            Text("\(primary.agent.displayName) · \(primary.projectName)\(extra)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            Text(primary.status.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: color, cornerRadius: 10)
    }
}
