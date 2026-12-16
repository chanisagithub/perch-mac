import AppKit
import Foundation
import OSLog

/// Ambient Notification Glow `IslandModule`.
/// Watches macOS Notification Center banners/alerts via event-driven Accessibility (`AXObserver`),
/// resolves the notifying app's color (custom override → curated brand palette → dominant icon color),
/// pulses the notch contour softly, and optionally retains a zero-CPU static unread rim until the
/// user switches to that app.
@MainActor
final class NotificationGlowModule: IslandModule {
    nonisolated static let moduleID = "module.notificationGlow"

    let id: String = NotificationGlowModule.moduleID
    let displayName: String = "Notification Glow"

    struct Configuration: Equatable, Sendable {
        var scope: NotificationGlowScope
        var watchedApps: [WatchedNotificationApp]
        var style: NotificationGlowStyle
        var intensity: NotificationGlowIntensity
        var pulseDuration: TimeInterval
        var keepUntilOpened: Bool
        var enableHaptic: Bool
    }

    private let observer: NotificationCenterObserver
    private let configurationProvider: () -> Configuration
    private let onViewStateChanged: @MainActor (NotificationGlowViewState?) -> Void
    private let onHealthChanged: @MainActor (NotificationGlowHealth) -> Void
    private let onAppIconResolved: @MainActor (String, NSImage) -> Void
    private let onTriggerHaptic: @MainActor () -> Void

    private var deduplicator = NotificationBannerDeduplicator()
    private var tracker = NotificationGlowStateTracker()
    private var installedApps: [InstalledAppDescriptor] = []
    private var appActivationObserver: NSObjectProtocol?
    private var appLaunchObserver: NSObjectProtocol?
    private var deadlineWorkItem: DispatchWorkItem?
    private var catalogTask: Task<Void, Never>?
    private var iconTasks: [String: Task<Void, Never>] = [:]

    private var isStarted: Bool = false
    private var isSuppressed: Bool = false

    init(
        observer: NotificationCenterObserver = NotificationCenterObserver(),
        configurationProvider: @escaping () -> Configuration,
        onViewStateChanged: @escaping @MainActor (NotificationGlowViewState?) -> Void,
        onHealthChanged: @escaping @MainActor (NotificationGlowHealth) -> Void,
        onAppIconResolved: @escaping @MainActor (String, NSImage) -> Void,
        onTriggerHaptic: @escaping @MainActor () -> Void
    ) {
        self.observer = observer
        self.configurationProvider = configurationProvider
        self.onViewStateChanged = onViewStateChanged
        self.onHealthChanged = onHealthChanged
        self.onAppIconResolved = onAppIconResolved
        self.onTriggerHaptic = onTriggerHaptic
    }

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
        guard !isStarted else { return }
        isStarted = true

        refreshInstalledAppsCatalog()
        registerWorkspaceObservers()

        observer.start(
            onBannersSnapshot: { [weak self] banners, isInitialSeed in
                self?.handleBannersSnapshot(banners, isInitialSeed: isInitialSeed)
            },
            onHealthChanged: { [weak self] health in
                self?.onHealthChanged(health)
            }
        )
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        cancelDeadlineWork()
        catalogTask?.cancel()
        catalogTask = nil
        for task in iconTasks.values { task.cancel() }
        iconTasks.removeAll()

        observer.stop()
        removeWorkspaceObservers()

        deduplicator.reset()
        _ = tracker.clearAll()
        onViewStateChanged(nil)
        onHealthChanged(.stopped)
    }

    // MARK: - External Controls

    func setSuppressed(_ suppressed: Bool) {
        guard isSuppressed != suppressed else { return }
        isSuppressed = suppressed
        guard isStarted else { return }
        if !suppressed {
            advanceAndPublish(now: Date())
        }
    }

    func recheckPermission() {
        guard isStarted else { return }
        observer.recheckPermissionAndAttach()
    }

    func handleConfigurationChanged() {
        guard isStarted else { return }
        let config = configurationProvider()
        let now = Date()
        var changed = false

        // Remove lingering items if user disabled keepUntilOpened.
        if !config.keepUntilOpened {
            let lingeringIDs = tracker.items
                .filter { $0.pulseEndsAt <= now }
                .map(\.bundleIdentifier)
            for id in lingeringIDs {
                if tracker.clearApp(bundleIdentifier: id, now: now) {
                    changed = true
                }
            }
        }

        // Apply live custom color updates or remove apps that were disabled/removed.
        let watchedByKey = Dictionary(
            uniqueKeysWithValues: config.watchedApps.map { ($0.bundleIdentifier.lowercased(), $0) }
        )
        for item in tracker.items where !item.isPreview {
            let key = item.bundleIdentifier.lowercased()
            if let rule = watchedByKey[key] {
                if !rule.isEnabled {
                    if tracker.clearApp(bundleIdentifier: item.bundleIdentifier, now: now) {
                        changed = true
                    }
                } else if let custom = rule.customColor, custom != item.color {
                    if tracker.updateColor(forBundleIdentifier: item.bundleIdentifier, color: custom) {
                        changed = true
                    }
                }
            } else if config.scope == .selectedApps {
                if tracker.clearApp(bundleIdentifier: item.bundleIdentifier, now: now) {
                    changed = true
                }
            }
        }

        if changed {
            _ = tracker.advance(now: now)
        }
        publishCurrentViewState(now: now)
    }

    /// Triggers an immediate preview glow for any app (works even before Accessibility is granted).
    func triggerPreview(
        bundleIdentifier: String,
        appName: String,
        customColor: GlowRGBColor?
    ) {
        guard isStarted else { return }
        emitGlow(
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            customColor: customColor,
            isPreview: true
        )
    }

    func dismissApp(bundleIdentifier: String) {
        guard isStarted else { return }
        let now = Date()
        if tracker.clearApp(bundleIdentifier: bundleIdentifier, now: now) {
            publishCurrentViewState(now: now)
        }
    }

    func dismissAll() {
        guard isStarted else { return }
        if tracker.clearAll() {
            cancelDeadlineWork()
            onViewStateChanged(nil)
        }
    }

    func openApp(bundleIdentifier: String) {
        dismissApp(bundleIdentifier: bundleIdentifier)

        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            running.activate(options: [.activateAllWindows])
            return
        }

        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        }
    }

    // MARK: - Banner Processing

    private func handleBannersSnapshot(_ banners: [ExtractedNotificationBanner], isInitialSeed: Bool) {
        guard isStarted else { return }

        if isInitialSeed {
            deduplicator.seedInitialVisible(banners)
            return
        }

        let newlyAppeared = deduplicator.ingestVisible(banners)
        guard !newlyAppeared.isEmpty, !isSuppressed else { return }

        let config = configurationProvider()
        let now = Date()
        let selfBundleID = Bundle.main.bundleIdentifier ?? NotificationBannerParser.defaultSelfBundleID

        for banner in newlyAppeared {
            guard let matched = NotificationBannerParser.resolveMatch(
                banner: banner,
                watchedApps: config.watchedApps,
                scope: config.scope,
                installedApps: installedApps,
                selfBundleID: selfBundleID
            ) else {
                continue
            }

            guard deduplicator.recordAndCheckCooldown(forBundleIdentifier: matched.bundleIdentifier, now: now) else {
                continue
            }

            emitGlow(
                bundleIdentifier: matched.bundleIdentifier,
                appName: matched.displayName,
                customColor: matched.customColor,
                isPreview: false
            )
        }
    }

    private func emitGlow(
        bundleIdentifier: String,
        appName: String,
        customColor: GlowRGBColor?,
        isPreview: Bool
    ) {
        let config = configurationProvider()

        if let immediateColor = immediateResolvedColor(bundleIdentifier: bundleIdentifier, customColor: customColor) {
            commitGlow(
                bundleIdentifier: bundleIdentifier,
                appName: appName,
                color: immediateColor,
                isPreview: isPreview,
                config: config
            )
            fetchAppIconIfNeeded(bundleIdentifier: bundleIdentifier)
        } else {
            Task { [weak self] in
                let rgb = await AppIconResolver.shared.glowColor(forBundleIdentifier: bundleIdentifier)
                await MainActor.run {
                    guard let self, self.isStarted else { return }
                    let latestConfig = self.configurationProvider()
                    self.commitGlow(
                        bundleIdentifier: bundleIdentifier,
                        appName: appName,
                        color: GlowRGBColor(rgb: rgb),
                        isPreview: isPreview,
                        config: latestConfig
                    )
                    self.fetchAppIconIfNeeded(bundleIdentifier: bundleIdentifier)
                }
            }
        }
    }

    private func immediateResolvedColor(
        bundleIdentifier: String,
        customColor: GlowRGBColor?
    ) -> GlowRGBColor? {
        if let customColor {
            return customColor
        }
        if let curated = AppAppearanceResolver.knownPalette(forBundleIdentifier: bundleIdentifier) {
            return GlowRGBColor(palette: curated)
        }
        return nil
    }

    private func commitGlow(
        bundleIdentifier: String,
        appName: String,
        color: GlowRGBColor,
        isPreview: Bool,
        config: Configuration
    ) {
        let now = Date()
        _ = tracker.recordNotification(
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            color: color,
            isPreview: isPreview,
            now: now,
            pulseDuration: config.pulseDuration,
            keepUntilOpened: config.keepUntilOpened
        )

        publishCurrentViewState(now: now)

        if config.enableHaptic && !isPreview {
            onTriggerHaptic()
        }
    }

    private func fetchAppIconIfNeeded(bundleIdentifier: String) {
        let key = bundleIdentifier.lowercased()
        guard iconTasks[key] == nil, !key.hasPrefix("notification.app.") else { return }

        iconTasks[key] = Task { [weak self] in
            let cgIcon = await AppIconResolver.shared.icon(forBundleIdentifier: bundleIdentifier)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.iconTasks.removeValue(forKey: key)
                guard self.isStarted, let cgIcon else { return }
                let nsImage = NSImage(cgImage: cgIcon, size: NSSize(width: cgIcon.width, height: cgIcon.height))
                self.onAppIconResolved(bundleIdentifier, nsImage)
            }
        }
    }

    // MARK: - Workspace Auto-Clear & App Catalog

    private func registerWorkspaceObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter

        // Auto-clear lingering unread glow the instant the user switches to that app.
        appActivationObserver = wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let bundleID = app?.bundleIdentifier, !bundleID.isEmpty else { return }
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                let now = Date()
                if self.tracker.clearApp(bundleIdentifier: bundleID, now: now) {
                    self.publishCurrentViewState(now: now)
                }
            }
        }

        // Incrementally add newly launched apps to our matching index without rescanning disk.
        appLaunchObserver = wsCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let bundleID = app?.bundleIdentifier, !bundleID.isEmpty else { return }
            let bundleURL = app?.bundleURL
            let localizedName = app?.localizedName
            Task { @MainActor [weak self] in
                self?.recordLaunchedApp(bundleID: bundleID, url: bundleURL, localizedName: localizedName)
            }
        }
    }

    private func removeWorkspaceObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        if let appActivationObserver {
            wsCenter.removeObserver(appActivationObserver)
            self.appActivationObserver = nil
        }
        if let appLaunchObserver {
            wsCenter.removeObserver(appLaunchObserver)
            self.appLaunchObserver = nil
        }
    }

    private func refreshInstalledAppsCatalog() {
        catalogTask?.cancel()
        catalogTask = Task.detached(priority: .utility) { [weak self] in
            let apps = InstalledAppsCatalog.discoverInstalledApps()
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isStarted else { return }
                self.installedApps = apps
            }
        }
    }

    private func recordLaunchedApp(bundleID: String, url: URL?, localizedName: String?) {
        let key = bundleID.lowercased()
        guard !installedApps.contains(where: { $0.bundleIdentifier.lowercased() == key }) else {
            return
        }
        if let url, let descriptor = InstalledAppsCatalog.descriptor(forAppURL: url) {
            installedApps.append(descriptor)
        } else if let localizedName, !localizedName.isEmpty {
            installedApps.append(InstalledAppDescriptor(
                bundleIdentifier: bundleID,
                displayName: localizedName,
                aliases: [localizedName],
                appURL: url
            ))
        }
    }

    // MARK: - One-Shot Deadline Scheduling

    private func advanceAndPublish(now: Date) {
        _ = tracker.advance(now: now)
        publishCurrentViewState(now: now)
    }

    private func publishCurrentViewState(now: Date) {
        let config = configurationProvider()
        let state = tracker.viewState(style: config.style, intensity: config.intensity)
        onViewStateChanged(state)
        scheduleNextDeadline(tracker.nextDeadline(after: now), now: now)
    }

    private func scheduleNextDeadline(_ deadline: Date?, now: Date) {
        cancelDeadlineWork()
        guard let deadline else { return }

        let delay = max(0.05, deadline.timeIntervalSince(now))
        let work = DispatchWorkItem { [weak self] in
            self?.advanceAndPublish(now: Date())
        }
        deadlineWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelDeadlineWork() {
        deadlineWorkItem?.cancel()
        deadlineWorkItem = nil
    }
}
