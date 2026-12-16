import AppKit
import SwiftUI

/// Expanded card view for the Notification Glow module (single or multi-app unread glow list).
struct NotificationGlowCardView: View {
    let glow: NotificationGlowViewState
    let appIcons: [String: NSImage]
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    let onOpenApp: (String) -> Void
    let onDismissGlow: (String) -> Void

    var body: some View {
        let items = glow.activeItems
        let primaryAccent = glow.primary?.color.swiftUIColor ?? IslandTheme.accentCoral

        Group {
            if items.count == 1, let item = items.first {
                singleCard(item)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(items) { item in
                            itemRow(item)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: primaryAccent, cornerRadius: 14)
            }
        }
    }

    private func singleCard(_ item: ActiveNotificationGlow) -> some View {
        let accent = item.color.swiftUIColor
        let canOpenApp = !item.bundleIdentifier.lowercased().hasPrefix("notification.app.")

        return HStack(spacing: 12) {
            appIconView(item, size: 38, cornerRadius: 10)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(item.appName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if item.count > 1 {
                        Text("\(item.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(accent.opacity(0.20), in: Capsule())
                    }
                }

                Text(item.isPreview ? "Ambient notch glow preview" : "Unread notification · \(relativeTimeLabel(since: item.receivedAt))")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(IslandTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                if canOpenApp && !item.isPreview {
                    Button {
                        onOpenApp(item.bundleIdentifier)
                    } label: {
                        Text("Open")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(IslandTheme.primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .perchGlassPill(
                                usesLiquidGlass: usesLiquidGlass,
                                tint: accent.opacity(0.28),
                                fallbackFill: accent.opacity(0.22),
                                interactive: true
                            )
                    }
                    .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion, hoverScale: 1.04, pressScale: 0.94))
                    .help("Open \(item.appName) and clear glow")
                }

                Button {
                    onDismissGlow(item.bundleIdentifier)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTheme.secondaryText)
                        .frame(width: 22, height: 22)
                        .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass)
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
                .help("Dismiss notification glow")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: accent, cornerRadius: 14)
    }

    private func itemRow(_ item: ActiveNotificationGlow) -> some View {
        let accent = item.color.swiftUIColor
        let canOpenApp = !item.bundleIdentifier.lowercased().hasPrefix("notification.app.")

        return HStack(spacing: 8) {
            appIconView(item, size: 22, cornerRadius: 6)

            Text(item.appName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            if item.count > 1 {
                Text("\(item.count)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(accent.opacity(0.20), in: Capsule())
            }

            Spacer(minLength: 4)

            if canOpenApp && !item.isPreview {
                Button {
                    onOpenApp(item.bundleIdentifier)
                } label: {
                    Text("Open")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .perchGlassPill(
                            usesLiquidGlass: usesLiquidGlass,
                            tint: accent.opacity(0.22),
                            fallbackFill: accent.opacity(0.16),
                            interactive: true
                        )
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion, hoverScale: 1.04, pressScale: 0.94))
            }

            Button {
                onDismissGlow(item.bundleIdentifier)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .frame(width: 18, height: 18)
                    .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass, fallbackFill: Color.white.opacity(0.06))
            }
            .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
            .help("Dismiss glow")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Color.white.opacity(usesLiquidGlass ? 0.05 : 0.03),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    @ViewBuilder
    private func appIconView(_ item: ActiveNotificationGlow, size: CGFloat, cornerRadius: CGFloat) -> some View {
        let accent = item.color.swiftUIColor
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            shape.fill(accent.opacity(usesLiquidGlass ? 0.22 : 0.16))
            if let icon = appIcons[item.bundleIdentifier.lowercased()] {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size * 0.72, height: size * 0.72)
                    .clipShape(RoundedRectangle(cornerRadius: max(4, cornerRadius * 0.65), style: .continuous))
            } else {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: size, height: size)
        .overlay {
            shape.strokeBorder(
                usesLiquidGlass
                    ? AnyShapeStyle(IslandTheme.specularRimGradient(accent: accent, topOpacity: 0.36, bottomOpacity: 0.08))
                    : AnyShapeStyle(accent.opacity(0.32)),
                lineWidth: 0.65
            )
        }
    }

    private func relativeTimeLabel(since date: Date) -> String {
        let elapsed = max(0, Int(Date().timeIntervalSince(date)))
        if elapsed < 60 { return "Just now" }
        let minutes = elapsed / 60
        if minutes < 60 { return "\(minutes)m ago" }
        return "\(minutes / 60)h ago"
    }
}

/// Compact one-line unread notification footer shown beneath Now Playing or Coding Agents.
struct CompactNotificationGlowFooterView: View {
    let glow: NotificationGlowViewState
    let usesLiquidGlass: Bool
    let onOpenApp: (String) -> Void
    let onClearAll: () -> Void

    var body: some View {
        let primary = glow.activeItems[0]
        let accent = primary.color.swiftUIColor
        let extra = glow.activeItems.count > 1 ? " +\(glow.activeItems.count - 1)" : ""
        let canOpenApp = !primary.bundleIdentifier.lowercased().hasPrefix("notification.app.")

        HStack(spacing: 7) {
            Circle()
                .fill(accent)
                .frame(width: 6, height: 6)
                .shadow(color: accent.opacity(0.75), radius: 3)

            Text("\(primary.appName)\(extra)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(primary.count > 1 ? "· \(primary.count) notifications" : "· Notification")
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(IslandTheme.secondaryText)
                .lineLimit(1)

            Spacer(minLength: 4)

            if canOpenApp && !primary.isPreview {
                Button {
                    onOpenApp(primary.bundleIdentifier)
                } label: {
                    Text("Open")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }

            Button(action: onClearAll) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .help("Clear notification glow")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: accent, cornerRadius: 10)
    }
}
