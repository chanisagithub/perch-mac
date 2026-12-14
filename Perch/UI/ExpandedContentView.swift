import SwiftUI

/// Expanded live status surface shown on hover or when pinned open.
struct ExpandedContentView: View {
    let layout: IslandScreenLayout
    let snapshot: IslandStateSnapshot
    let onTogglePin: () -> Void
    let onOpenSettings: () -> Void
    let onDismissEvent: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            mainBody
        }
        .padding(.top, layout.hasNotch ? max(10, (layout.hardwareNotchSize?.height ?? 32) + 4) : 14)
        .padding(.horizontal, layout.hasNotch ? 22 : 16)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            PerchLogoBadge(size: 15)

            Text("Perch")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(IslandTheme.primaryText)

            Text(layout.geometryBadgeText)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(IslandTheme.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(IslandTheme.surfaceCard, in: Capsule())

            Spacer(minLength: 6)

            headerIconButton(
                systemName: snapshot.isPinnedExpanded ? "pin.fill" : "pin",
                tint: snapshot.isPinnedExpanded ? IslandTheme.accentCoral : IslandTheme.secondaryText,
                helpText: snapshot.isPinnedExpanded ? "Unpin island" : "Keep island expanded",
                action: onTogglePin
            )

            headerIconButton(
                systemName: "gearshape",
                tint: IslandTheme.secondaryText,
                helpText: "Open Perch Settings",
                action: onOpenSettings
            )
        }
    }

    @ViewBuilder
    private var mainBody: some View {
        if let activeEvent = snapshot.activeEvent {
            activeEventCard(activeEvent)
        } else {
            idleStatusCard
        }
    }

    private func activeEventCard(_ event: IslandEvent) -> some View {
        let accent = IslandTheme.accentColor(for: event.priority)

        return HStack(spacing: 12) {
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 38, height: 38)
                .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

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

                if snapshot.queuedEvents.count > 1 {
                    Text("+\(snapshot.queuedEvents.count - 1) more in queue")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(IslandTheme.tertiaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            Button {
                onDismissEvent(event.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(IslandTheme.secondaryText)
                    .frame(width: 22, height: 22)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
        )
    }

    private var idleStatusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(IslandTheme.accentCoral.opacity(0.14))
                PerchLogoBadge(size: 19)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text("All quiet")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(IslandTheme.primaryText)

                Text(layout.displayName)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(IslandTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text("Shell ready · modules off at rest")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(IslandTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(IslandTheme.surfaceCardStroke, lineWidth: 0.5)
        )
    }

    private func headerIconButton(
        systemName: String,
        tint: Color,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}
