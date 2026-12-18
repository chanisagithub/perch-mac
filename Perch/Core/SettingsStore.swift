import Foundation
import Observation

/// Screen selection policy for multi-display setups.
enum DisplayPreference: String, CaseIterable, Identifiable, Sendable, UserDefaultsStorable {
    case builtInWithFallback
    case externalWithFallback
    case mainDisplay
    case activeDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .builtInWithFallback:
            return "Built-in display (fallback to main)"
        case .externalWithFallback:
            return "External display (fallback to built-in)"
        case .mainDisplay:
            return "Main display (with menu bar)"
        case .activeDisplay:
            return "Follow cursor display (on Space/app switch)"
        }
    }
}

/// Visual and geometric style for the island shell.
enum IslandStylePreference: String, CaseIterable, Identifiable, Sendable, UserDefaultsStorable {
    case automatic
    case dynamicIsland
    case classicNotch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic:
            return "Automatic (Adapt to display)"
        case .dynamicIsland:
            return "Dynamic Island (2026 PROLED XDR)"
        case .classicNotch:
            return "Classic Notch (Bezel-Attached)"
        }
    }

    var subtitle: String {
        switch self {
        case .automatic:
            return "Adapts automatically: bezel notch on 2021–2025 MacBooks, floating Dynamic Island on 2026+ PROLED XDR MacBooks and external displays."
        case .dynamicIsland:
            return "Uses the floating 4-corner rounded OLED-black Dynamic Island pill from the 2026 MacBook Pro PROLED XDR."
        case .classicNotch:
            return "Uses the top-bezel-attached notch silhouette with concave side flares."
        }
    }
}

extension TemperatureUnit: UserDefaultsStorable {}
extension NotificationGlowScope: UserDefaultsStorable {}
extension NotificationGlowStyle: UserDefaultsStorable {}
extension NotificationGlowIntensity: UserDefaultsStorable {}
extension DropZoneTriggerMode: UserDefaultsStorable {}

/// Persistent preferences backed by `UserDefaults`.
@MainActor
@Observable
final class SettingsStore: UserDefaultsSettingsHost {
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    // MARK: - Onboarding

    @ObservationIgnored @StoredSetting("perch.onboarding.completed", default: false)
    var hasCompletedOnboarding: Bool

    // MARK: - Display & Interaction

    @ObservationIgnored @StoredSetting("perch.displayPreference", default: .builtInWithFallback)
    var displayPreference: DisplayPreference

    /// Delay before hovering over the compact island expands it, in milliseconds.
    @ObservationIgnored @StoredSetting("perch.hoverDelayMs", default: 180, range: 60...600)
    var hoverDelayMilliseconds: Int

    @ObservationIgnored @StoredSetting("perch.enableHaptics", default: true)
    var enableHaptics: Bool

    @ObservationIgnored @StoredSetting("perch.hideInFullScreenOnNotchless", default: true)
    var hideInFullScreenOnNotchless: Bool

    @ObservationIgnored @StoredSetting("perch.showIdlePillOnNotchless", default: true)
    var showIdlePillOnNotchless: Bool

    /// Forces reduced motion inside Perch even when macOS system Reduce Motion is off.
    @ObservationIgnored @StoredSetting("perch.alwaysReduceMotion", default: false)
    var alwaysReduceMotion: Bool

    // MARK: - Appearance

    /// Selects between hardware-adaptive layout, 2026 PROLED XDR floating Dynamic Island, or classic bezel notch.
    @ObservationIgnored @StoredSetting("perch.appearance.islandStyle", default: .automatic)
    var islandStylePreference: IslandStylePreference

    /// Adapts island accent colors and header icon to the active app (e.g. Spotify green + icon).
    @ObservationIgnored @StoredSetting("perch.appearance.matchActiveApp", default: true)
    var matchActiveAppAppearance: Bool

    /// Uses macOS Liquid Glass & glassmorphism styling across island surfaces and Settings.
    @ObservationIgnored @StoredSetting("perch.appearance.liquidGlass", default: true)
    var enableLiquidGlass: Bool

    // MARK: - Core Modules

    @ObservationIgnored @StoredSetting("perch.module.nowPlaying.enabled", default: true)
    var enableNowPlaying: Bool

    @ObservationIgnored @StoredSetting("perch.module.nowPlaying.peekOnTrackChange", default: true)
    var peekOnTrackChange: Bool

    @ObservationIgnored @StoredSetting("perch.module.agents.enabled", default: true)
    var enableCodingAgents: Bool

    @ObservationIgnored @StoredSetting("perch.module.powerDevices.enabled", default: true)
    var enablePowerAndDevices: Bool

    @ObservationIgnored @StoredSetting("perch.module.powerDevices.volumePeek", default: true)
    var showVolumePeek: Bool

    // MARK: - AirDrop Drop Zone & Shelf

    @ObservationIgnored @StoredSetting("perch.module.dropZone.enabled", default: true)
    var enableAirDropZone: Bool

    @ObservationIgnored @StoredSetting("perch.module.dropZone.triggerMode", default: .nearNotch)
    var dropZoneTriggerMode: DropZoneTriggerMode

    @ObservationIgnored @StoredSetting("perch.module.dropZone.shelfExpiryHours", default: 24, range: 1...72)
    var shelfExpiryHours: Int

    // MARK: - Extras (Off by Default)

    @ObservationIgnored @StoredSetting("perch.extras.lyrics.enabled", default: false)
    var enableLyrics: Bool

    @ObservationIgnored @StoredSetting("perch.extras.weather.enabled", default: false)
    var enableWeather: Bool

    @ObservationIgnored @StoredSetting("perch.extras.weather.useCurrentLocation", default: false)
    var weatherUseCurrentLocation: Bool

    @ObservationIgnored @StoredSetting("perch.extras.weather.city", default: "")
    var weatherCity: String

    @ObservationIgnored @StoredSetting("perch.extras.weather.unit", default: .celsius)
    var weatherTemperatureUnit: TemperatureUnit

    @ObservationIgnored @StoredSetting("perch.extras.roundedCorners.enabled", default: false)
    var enableRoundedBottomCorners: Bool

    @ObservationIgnored @StoredSetting("perch.extras.roundedCorners.radius", default: 12, range: 8...20)
    var bottomCornerRadius: Int

    // MARK: - Notification Glow (Off by Default — Optional Accessibility Access)

    @ObservationIgnored @StoredSetting("perch.module.notificationGlow.enabled", default: false)
    var enableNotificationGlow: Bool

    @ObservationIgnored @StoredSetting("perch.module.notificationGlow.scope", default: .selectedApps)
    var notificationGlowScope: NotificationGlowScope

    @ObservationIgnored @StoredSetting("perch.module.notificationGlow.style", default: .pulse)
    var notificationGlowStyle: NotificationGlowStyle

    @ObservationIgnored @StoredSetting("perch.module.notificationGlow.intensity", default: .balanced)
    var notificationGlowIntensity: NotificationGlowIntensity

    @ObservationIgnored @StoredSetting("perch.module.notificationGlow.durationSeconds", default: 5, range: 2...15)
    var notificationGlowDurationSeconds: Int

    @ObservationIgnored @StoredSetting("perch.module.notificationGlow.keepUntilOpened", default: true)
    var notificationGlowKeepUntilOpened: Bool

    @ObservationIgnored @StoredSetting("perch.module.notificationGlow.haptic", default: false)
    var notificationGlowHaptic: Bool

    @ObservationIgnored @StoredSetting("perch.module.notificationGlow.watchedApps", default: [])
    var watchedNotificationApps: [WatchedNotificationApp]

    // MARK: - Init & Observation Bridge

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func observeRead<V>(_ keyPath: KeyPath<SettingsStore, V>) {
        access(keyPath: keyPath)
    }

    func observeWrite<V>(_ keyPath: KeyPath<SettingsStore, V>, _ mutation: () -> Void) {
        withMutation(keyPath: keyPath, mutation)
    }

    // MARK: - Derived Values & Notification App Helpers

    var hoverDelay: TimeInterval {
        Double(hoverDelayMilliseconds) / 1000.0
    }

    var shelfExpiryInterval: TimeInterval {
        TimeInterval(shelfExpiryHours) * 3600.0
    }

    var notificationGlowConfiguration: NotificationGlowModule.Configuration {
        NotificationGlowModule.Configuration(
            scope: notificationGlowScope,
            watchedApps: watchedNotificationApps,
            style: notificationGlowStyle,
            intensity: notificationGlowIntensity,
            pulseDuration: TimeInterval(notificationGlowDurationSeconds),
            keepUntilOpened: notificationGlowKeepUntilOpened,
            enableHaptic: notificationGlowHaptic
        )
    }

    func addWatchedNotificationApp(_ app: WatchedNotificationApp) {
        let key = app.bundleIdentifier.lowercased()
        guard !key.isEmpty else { return }
        if let idx = watchedNotificationApps.firstIndex(where: { $0.bundleIdentifier.lowercased() == key }) {
            watchedNotificationApps[idx].displayName = app.displayName
            watchedNotificationApps[idx].isEnabled = true
        } else {
            watchedNotificationApps.append(app)
        }
    }

    func removeWatchedNotificationApp(bundleIdentifier: String) {
        let key = bundleIdentifier.lowercased()
        watchedNotificationApps.removeAll { $0.bundleIdentifier.lowercased() == key }
    }

    func setWatchedNotificationAppEnabled(bundleIdentifier: String, isEnabled: Bool) {
        let key = bundleIdentifier.lowercased()
        guard let idx = watchedNotificationApps.firstIndex(where: { $0.bundleIdentifier.lowercased() == key }) else {
            return
        }
        watchedNotificationApps[idx].isEnabled = isEnabled
    }

    func setWatchedNotificationAppColor(bundleIdentifier: String, customColor: GlowRGBColor?) {
        let key = bundleIdentifier.lowercased()
        guard let idx = watchedNotificationApps.firstIndex(where: { $0.bundleIdentifier.lowercased() == key }) else {
            return
        }
        watchedNotificationApps[idx].customColor = customColor
    }
}
