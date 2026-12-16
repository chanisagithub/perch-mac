import AppKit
import Foundation

/// Runs a one-shot visual Notification Glow preview even when `NotificationGlowModule` is off,
/// and manages its single expiry work item cleanly outside `AppCoordinator`.
@MainActor
final class NotificationGlowPreviewController {
    private var previewWorkItem: DispatchWorkItem?

    func triggerPreview(
        settings: SettingsStore,
        viewModel: IslandViewModel,
        runningModule: NotificationGlowModule?,
        bundleIdentifier: String? = nil,
        appName: String? = nil,
        customColor: GlowRGBColor? = nil
    ) {
        let fallbackRule = settings.watchedNotificationApps.first(where: \.isEnabled)
            ?? settings.watchedNotificationApps.first
        let targetBundleID = bundleIdentifier ?? fallbackRule?.bundleIdentifier ?? "com.apple.MobileSMS"
        let targetAppName = appName ?? fallbackRule?.displayName ?? "Messages"
        let targetCustomColor = customColor ?? fallbackRule?.customColor

        if let runningModule {
            runningModule.triggerPreview(
                bundleIdentifier: targetBundleID,
                appName: targetAppName,
                customColor: targetCustomColor
            )
            return
        }

        let duration = TimeInterval(settings.notificationGlowDurationSeconds)
        let style = settings.notificationGlowStyle
        let intensity = settings.notificationGlowIntensity

        Task { [weak self, weak viewModel] in
            let resolvedColor: GlowRGBColor
            if let targetCustomColor {
                resolvedColor = targetCustomColor
            } else {
                let rgb = await AppIconResolver.shared.glowColor(forBundleIdentifier: targetBundleID)
                resolvedColor = GlowRGBColor(rgb: rgb)
            }
            let cgIcon = await AppIconResolver.shared.icon(forBundleIdentifier: targetBundleID)

            await MainActor.run {
                guard let self, let viewModel else { return }
                if let cgIcon {
                    let nsImage = NSImage(cgImage: cgIcon, size: NSSize(width: cgIcon.width, height: cgIcon.height))
                    viewModel.setNotificationAppIcon(nsImage, forBundleIdentifier: targetBundleID)
                }

                let now = Date()
                let endsAt = now.addingTimeInterval(duration)
                let previewItem = ActiveNotificationGlow(
                    bundleIdentifier: targetBundleID,
                    appName: targetAppName,
                    color: resolvedColor,
                    count: 1,
                    receivedAt: now,
                    pulseEndsAt: endsAt,
                    expiresAt: endsAt,
                    isPreview: true
                )
                viewModel.notificationGlow = NotificationGlowViewState(
                    activeItems: [previewItem],
                    phase: .pulsing,
                    style: style,
                    intensity: intensity,
                    pulseToken: UUID()
                )

                self.cancel()
                let work = DispatchWorkItem { [weak self, weak viewModel] in
                    if viewModel?.notificationGlow?.primary?.isPreview == true {
                        viewModel?.notificationGlow = nil
                    }
                    self?.previewWorkItem = nil
                }
                self.previewWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
            }
        }
    }

    func cancel() {
        previewWorkItem?.cancel()
        previewWorkItem = nil
    }
}
