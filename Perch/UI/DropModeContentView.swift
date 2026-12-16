import SwiftUI

/// Drop-mode surface rendered inside the expanded island while a supported drag is active.
/// Matches the Perch ink aesthetic with signature orange hover highlight, SF Symbols, and zero timers.
struct DropModeContentView: View {
    let layout: IslandScreenLayout
    let hoveredTarget: DropTarget?
    let shelfItemCount: Int
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            targetCard(
                target: .airDrop,
                subtitle: hoveredTarget == .airDrop ? "Release to share" : "Send via AirDrop"
            )

            targetCard(
                target: .shelf,
                subtitle: shelfSubtitle
            )
        }
        .padding(.top, layout.hasNotch ? max(12, (layout.hardwareNotchSize?.height ?? 32) + 8) : 14)
        .padding(.horizontal, layout.hasNotch ? 22 : 16)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var shelfSubtitle: String {
        if hoveredTarget == .shelf {
            return "Release to hold"
        }
        if shelfItemCount > 0 {
            return shelfItemCount == 1 ? "1 item held" : "\(shelfItemCount) items held"
        }
        return "Hold for later"
    }

    private func targetCard(target: DropTarget, subtitle: String) -> some View {
        let isHovered = (hoveredTarget == target)
        let accent = IslandTheme.accentCoral
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return VStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isHovered ? accent.opacity(0.26) : Color.white.opacity(usesLiquidGlass ? 0.08 : 0.06))

                Image(systemName: target.symbolName)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isHovered ? accent : IslandTheme.primaryText)
            }
            .frame(width: 40, height: 40)
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isHovered ? accent.opacity(0.55) : Color.white.opacity(0.10),
                        lineWidth: isHovered ? 1.0 : 0.6
                    )
            }

            VStack(spacing: 2) {
                Text(target.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isHovered ? IslandTheme.primaryText : IslandTheme.primaryText.opacity(0.92))

                Text(subtitle)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(isHovered ? accent : IslandTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background {
            ZStack {
                Color.white.opacity(isHovered ? (usesLiquidGlass ? 0.10 : 0.08) : (usesLiquidGlass ? 0.04 : 0.03))
                if isHovered {
                    LinearGradient(
                        stops: [
                            .init(color: accent.opacity(0.24), location: 0.0),
                            .init(color: accent.opacity(0.08), location: 0.55),
                            .init(color: Color.clear, location: 1.0),
                        ],
                        startPoint: .bottom,
                        endPoint: .top
                    )
                }
            }
            .clipShape(shape)
        }
        .overlay {
            shape.strokeBorder(
                isHovered
                    ? AnyShapeStyle(accent.opacity(0.85))
                    : AnyShapeStyle(Color.white.opacity(usesLiquidGlass ? 0.14 : 0.10)),
                style: StrokeStyle(
                    lineWidth: isHovered ? 1.5 : 0.8,
                    dash: isHovered ? [] : [4, 4]
                )
            )
        }
        .scaleEffect((!reduceMotion && isHovered) ? 1.02 : 1.0)
        .animation(
            reduceMotion ? .none : .spring(response: 0.22, dampingFraction: 0.78),
            value: isHovered
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(target.accessibilityLabel)
        .accessibilityValue(isHovered ? "Highlighted" : subtitle)
    }
}
