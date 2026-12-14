import SwiftUI

/// Collapsed state content.
/// Strictly zero continuous animations at rest to preserve 0.0–0.1% idle CPU.
struct CompactContentView: View {
    let layout: IslandScreenLayout
    let activeEvent: IslandEvent?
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
                Image(systemName: activeEvent.kind.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IslandTheme.accentColor(for: activeEvent.priority))
                    .frame(width: 24)
                    .padding(.leading, 10)

                Spacer(minLength: layout.hardwareNotchSize?.width ?? 180)

                Circle()
                    .fill(IslandTheme.accentColor(for: activeEvent.priority))
                    .frame(width: 6, height: 6)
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
    private var notchlessCompactBody: some View {
        if let activeEvent {
            HStack(spacing: 6) {
                Image(systemName: activeEvent.kind.symbolName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(IslandTheme.accentColor(for: activeEvent.priority))

                Text(activeEvent.kind.primaryLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(IslandTheme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 2)

                Circle()
                    .fill(IslandTheme.accentColor(for: activeEvent.priority))
                    .frame(width: 5, height: 5)
            }
            .padding(.horizontal, 10)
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
