import SwiftUI

/// Brief high-priority status banner shown in the `.peek` presentation state.
struct PeekContentView: View {
    let layout: IslandScreenLayout
    let event: IslandEvent?

    var body: some View {
        let accent = IslandTheme.accentColor(for: event?.priority ?? .idle)

        if layout.hasNotch {
            // Flank the physical notch cleanly so text is never obscured by the camera housing.
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: event?.kind.symbolName ?? "bird")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)

                    Text(event?.kind.primaryLabel ?? "Perch")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)

                Color.clear
                    .frame(width: max(0, (layout.hardwareNotchSize?.width ?? 180) - 8))

                HStack(spacing: 5) {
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
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 10) {
                Image(systemName: event?.kind.symbolName ?? "bird")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 24, height: 24)
                    .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(event?.kind.primaryLabel ?? "Perch")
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
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
