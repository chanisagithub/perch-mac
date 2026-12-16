import Foundation
import Observation

/// Screen selection policy for multi-display setups.
enum DisplayPreference: String, CaseIterable, Identifiable, Sendable {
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

/// Persistent preferences backed by `UserDefaults`.
@MainActor
@Observable
final class SettingsStore {
    private enum Key {
        static let displayPreference = "perch.displayPreference"
        static let hoverDelayMs = "perch.hoverDelayMs"
        static let enableHaptics = "perch.enableHaptics"
        static let hideInFullScreenOnNotchless = "perch.hideInFullScreenOnNotchless"
        static let showIdlePillOnNotchless = "perch.showIdlePillOnNotchless"
        static let alwaysReduceMotion = "perch.alwaysReduceMotion"
        static let matchActiveAppAppearance = "perch.appearance.matchActiveApp"
        static let enableLiquidGlass = "perch.appearance.liquidGlass"
        static let enableNowPlaying = "perch.module.nowPlaying.enabled"
        static let peekOnTrackChange = "perch.module.nowPlaying.peekOnTrackChange"
        static let enableCodingAgents = "perch.module.agents.enabled"
        static let enablePowerAndDevices = "perch.module.powerDevices.enabled"
        static let showVolumePeek = "perch.module.powerDevices.volumePeek"
        static let enableLyrics = "perch.extras.lyrics.enabled"
        static let enableWeather = "perch.extras.weather.enabled"
        static let weatherUseCurrentLocation = "perch.extras.weather.useCurrentLocation"
        static let weatherCity = "perch.extras.weather.city"
        static let weatherTemperatureUnit = "perch.extras.weather.unit"
        static let enableRoundedBottomCorners = "perch.extras.roundedCorners.enabled"
        static let bottomCornerRadius = "perch.extras.roundedCorners.radius"
        static let enableNotificationGlow = "perch.module.notificationGlow.enabled"
        static let notificationGlowScope = "perch.module.notificationGlow.scope"
        static let notificationGlowStyle = "perch.module.notificationGlow.style"
        static let notificationGlowIntensity = "perch.module.notificationGlow.intensity"
        static let notificationGlowDurationSeconds = "perch.module.notificationGlow.durationSeconds"
        static let notificationGlowKeepUntilOpened = "perch.module.notificationGlow.keepUntilOpened"
        static let notificationGlowHaptic = "perch.module.notificationGlow.haptic"
        static let watchedNotificationApps = "perch.module.notificationGlow.watchedApps"
    }

    private let defaults: UserDefaults
    var onChange: (@MainActor () -> Void)?

    var displayPreference: DisplayPreference {
        didSet {
            guard displayPreference != oldValue else { return }
            defaults.set(displayPreference.rawValue, forKey: Key.displayPreference)
            onChange?()
        }
    }

    /// Delay before hovering over the compact island expands it, in milliseconds.
    var hoverDelayMilliseconds: Int {
        didSet {
            let clamped = Self.clampHoverDelay(hoverDelayMilliseconds)
            if hoverDelayMilliseconds != clamped {
                hoverDelayMilliseconds = clamped
                return
            }
            guard hoverDelayMilliseconds != oldValue else { return }
            defaults.set(hoverDelayMilliseconds, forKey: Key.hoverDelayMs)
            onChange?()
        }
    }

    var enableHaptics: Bool {
        didSet {
            guard enableHaptics != oldValue else { return }
            defaults.set(enableHaptics, forKey: Key.enableHaptics)
            onChange?()
        }
    }

    var hideInFullScreenOnNotchless: Bool {
        didSet {
            guard hideInFullScreenOnNotchless != oldValue else { return }
            defaults.set(hideInFullScreenOnNotchless, forKey: Key.hideInFullScreenOnNotchless)
            onChange?()
        }
    }

    var showIdlePillOnNotchless: Bool {
        didSet {
            guard showIdlePillOnNotchless != oldValue else { return }
            defaults.set(showIdlePillOnNotchless, forKey: Key.showIdlePillOnNotchless)
            onChange?()
        }
    }

    /// Forces reduced motion inside Perch even when macOS system Reduce Motion is off.
    /// System Reduce Motion is always respected regardless of this setting.
    var alwaysReduceMotion: Bool {
        didSet {
            guard alwaysReduceMotion != oldValue else { return }
            defaults.set(alwaysReduceMotion, forKey: Key.alwaysReduceMotion)
            onChange?()
        }
    }

    /// Adapts island accent colors and header icon to the active app (e.g. Spotify green + icon).
    var matchActiveAppAppearance: Bool {
        didSet {
            guard matchActiveAppAppearance != oldValue else { return }
            defaults.set(matchActiveAppAppearance, forKey: Key.matchActiveAppAppearance)
            onChange?()
        }
    }

    /// Uses macOS Liquid Glass & glassmorphism styling across island surfaces and Settings.
    /// Automatically respects macOS Accessibility → Reduce transparency.
    var enableLiquidGlass: Bool {
        didSet {
            guard enableLiquidGlass != oldValue else { return }
            defaults.set(enableLiquidGlass, forKey: Key.enableLiquidGlass)
            onChange?()
        }
    }

    var enableNowPlaying: Bool {
        didSet {
            guard enableNowPlaying != oldValue else { return }
            defaults.set(enableNowPlaying, forKey: Key.enableNowPlaying)
            onChange?()
        }
    }

    var peekOnTrackChange: Bool {
        didSet {
            guard peekOnTrackChange != oldValue else { return }
            defaults.set(peekOnTrackChange, forKey: Key.peekOnTrackChange)
            onChange?()
        }
    }

    var enableCodingAgents: Bool {
        didSet {
            guard enableCodingAgents != oldValue else { return }
            defaults.set(enableCodingAgents, forKey: Key.enableCodingAgents)
            onChange?()
        }
    }

    var enablePowerAndDevices: Bool {
        didSet {
            guard enablePowerAndDevices != oldValue else { return }
            defaults.set(enablePowerAndDevices, forKey: Key.enablePowerAndDevices)
            onChange?()
        }
    }

    var showVolumePeek: Bool {
        didSet {
            guard showVolumePeek != oldValue else { return }
            defaults.set(showVolumePeek, forKey: Key.showVolumePeek)
            onChange?()
        }
    }

    // MARK: - M5 Extras (all off by default)

    var enableLyrics: Bool {
        didSet {
            guard enableLyrics != oldValue else { return }
            defaults.set(enableLyrics, forKey: Key.enableLyrics)
            onChange?()
        }
    }

    var enableWeather: Bool {
        didSet {
            guard enableWeather != oldValue else { return }
            defaults.set(enableWeather, forKey: Key.enableWeather)
            onChange?()
        }
    }

    var weatherUseCurrentLocation: Bool {
        didSet {
            guard weatherUseCurrentLocation != oldValue else { return }
            defaults.set(weatherUseCurrentLocation, forKey: Key.weatherUseCurrentLocation)
            onChange?()
        }
    }

    var weatherCity: String {
        didSet {
            guard weatherCity != oldValue else { return }
            defaults.set(weatherCity, forKey: Key.weatherCity)
            onChange?()
        }
    }

    var weatherTemperatureUnit: TemperatureUnit {
        didSet {
            guard weatherTemperatureUnit != oldValue else { return }
            defaults.set(weatherTemperatureUnit.rawValue, forKey: Key.weatherTemperatureUnit)
            onChange?()
        }
    }

    var enableRoundedBottomCorners: Bool {
        didSet {
            guard enableRoundedBottomCorners != oldValue else { return }
            defaults.set(enableRoundedBottomCorners, forKey: Key.enableRoundedBottomCorners)
            onChange?()
        }
    }

    var bottomCornerRadius: Int {
        didSet {
            let clamped = min(max(bottomCornerRadius, 8), 20)
            if bottomCornerRadius != clamped {
                bottomCornerRadius = clamped
                return
            }
            guard bottomCornerRadius != oldValue else { return }
            defaults.set(bottomCornerRadius, forKey: Key.bottomCornerRadius)
            onChange?()
        }
    }

    // MARK: - Notification Glow (off by default — requires optional Accessibility access)

    var enableNotificationGlow: Bool {
        didSet {
            guard enableNotificationGlow != oldValue else { return }
            defaults.set(enableNotificationGlow, forKey: Key.enableNotificationGlow)
            onChange?()
        }
    }

    var notificationGlowScope: NotificationGlowScope {
        didSet {
            guard notificationGlowScope != oldValue else { return }
            defaults.set(notificationGlowScope.rawValue, forKey: Key.notificationGlowScope)
            onChange?()
        }
    }

    var notificationGlowStyle: NotificationGlowStyle {
        didSet {
            guard notificationGlowStyle != oldValue else { return }
            defaults.set(notificationGlowStyle.rawValue, forKey: Key.notificationGlowStyle)
            onChange?()
        }
    }

    var notificationGlowIntensity: NotificationGlowIntensity {
        didSet {
            guard notificationGlowIntensity != oldValue else { return }
            defaults.set(notificationGlowIntensity.rawValue, forKey: Key.notificationGlowIntensity)
            onChange?()
        }
    }

    var notificationGlowDurationSeconds: Int {
        didSet {
            let clamped = Self.clampGlowDuration(notificationGlowDurationSeconds)
            if notificationGlowDurationSeconds != clamped {
                notificationGlowDurationSeconds = clamped
                return
            }
            guard notificationGlowDurationSeconds != oldValue else { return }
            defaults.set(notificationGlowDurationSeconds, forKey: Key.notificationGlowDurationSeconds)
            onChange?()
        }
    }

    var notificationGlowKeepUntilOpened: Bool {
        didSet {
            guard notificationGlowKeepUntilOpened != oldValue else { return }
            defaults.set(notificationGlowKeepUntilOpened, forKey: Key.notificationGlowKeepUntilOpened)
            onChange?()
        }
    }

    var notificationGlowHaptic: Bool {
        didSet {
            guard notificationGlowHaptic != oldValue else { return }
            defaults.set(notificationGlowHaptic, forKey: Key.notificationGlowHaptic)
            onChange?()
        }
    }

    var watchedNotificationApps: [WatchedNotificationApp] {
        didSet {
            guard watchedNotificationApps != oldValue else { return }
            if let data = try? JSONEncoder().encode(watchedNotificationApps) {
                defaults.set(data, forKey: Key.watchedNotificationApps)
            }
            onChange?()
        }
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

    var hoverDelay: TimeInterval {
        Double(hoverDelayMilliseconds) / 1000.0
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let raw = defaults.string(forKey: Key.displayPreference),
           let parsed = DisplayPreference(rawValue: raw) {
            self.displayPreference = parsed
        } else {
            self.displayPreference = .builtInWithFallback
        }

        if defaults.object(forKey: Key.hoverDelayMs) != nil {
            self.hoverDelayMilliseconds = Self.clampHoverDelay(defaults.integer(forKey: Key.hoverDelayMs))
        } else {
            self.hoverDelayMilliseconds = 180
        }

        if defaults.object(forKey: Key.enableHaptics) != nil {
            self.enableHaptics = defaults.bool(forKey: Key.enableHaptics)
        } else {
            self.enableHaptics = true
        }

        if defaults.object(forKey: Key.hideInFullScreenOnNotchless) != nil {
            self.hideInFullScreenOnNotchless = defaults.bool(forKey: Key.hideInFullScreenOnNotchless)
        } else {
            self.hideInFullScreenOnNotchless = true
        }

        if defaults.object(forKey: Key.showIdlePillOnNotchless) != nil {
            self.showIdlePillOnNotchless = defaults.bool(forKey: Key.showIdlePillOnNotchless)
        } else {
            self.showIdlePillOnNotchless = true
        }

        if defaults.object(forKey: Key.alwaysReduceMotion) != nil {
            self.alwaysReduceMotion = defaults.bool(forKey: Key.alwaysReduceMotion)
        } else {
            self.alwaysReduceMotion = false
        }

        if defaults.object(forKey: Key.matchActiveAppAppearance) != nil {
            self.matchActiveAppAppearance = defaults.bool(forKey: Key.matchActiveAppAppearance)
        } else {
            self.matchActiveAppAppearance = true
        }

        if defaults.object(forKey: Key.enableLiquidGlass) != nil {
            self.enableLiquidGlass = defaults.bool(forKey: Key.enableLiquidGlass)
        } else {
            self.enableLiquidGlass = true
        }

        if defaults.object(forKey: Key.enableNowPlaying) != nil {
            self.enableNowPlaying = defaults.bool(forKey: Key.enableNowPlaying)
        } else {
            self.enableNowPlaying = true
        }

        if defaults.object(forKey: Key.peekOnTrackChange) != nil {
            self.peekOnTrackChange = defaults.bool(forKey: Key.peekOnTrackChange)
        } else {
            self.peekOnTrackChange = true
        }

        if defaults.object(forKey: Key.enableCodingAgents) != nil {
            self.enableCodingAgents = defaults.bool(forKey: Key.enableCodingAgents)
        } else {
            self.enableCodingAgents = true
        }

        if defaults.object(forKey: Key.enablePowerAndDevices) != nil {
            self.enablePowerAndDevices = defaults.bool(forKey: Key.enablePowerAndDevices)
        } else {
            self.enablePowerAndDevices = true
        }

        if defaults.object(forKey: Key.showVolumePeek) != nil {
            self.showVolumePeek = defaults.bool(forKey: Key.showVolumePeek)
        } else {
            self.showVolumePeek = true
        }

        self.enableLyrics = defaults.object(forKey: Key.enableLyrics) != nil ? defaults.bool(forKey: Key.enableLyrics) : false
        self.enableWeather = defaults.object(forKey: Key.enableWeather) != nil ? defaults.bool(forKey: Key.enableWeather) : false
        self.weatherUseCurrentLocation = defaults.object(forKey: Key.weatherUseCurrentLocation) != nil ? defaults.bool(forKey: Key.weatherUseCurrentLocation) : false
        self.weatherCity = defaults.string(forKey: Key.weatherCity) ?? ""
        if let unitRaw = defaults.string(forKey: Key.weatherTemperatureUnit),
           let unit = TemperatureUnit(rawValue: unitRaw) {
            self.weatherTemperatureUnit = unit
        } else {
            self.weatherTemperatureUnit = .celsius
        }
        self.enableRoundedBottomCorners = defaults.object(forKey: Key.enableRoundedBottomCorners) != nil ? defaults.bool(forKey: Key.enableRoundedBottomCorners) : false
        if defaults.object(forKey: Key.bottomCornerRadius) != nil {
            self.bottomCornerRadius = min(max(defaults.integer(forKey: Key.bottomCornerRadius), 8), 20)
        } else {
            self.bottomCornerRadius = 12
        }

        self.enableNotificationGlow = defaults.object(forKey: Key.enableNotificationGlow) != nil
            ? defaults.bool(forKey: Key.enableNotificationGlow)
            : false

        if let raw = defaults.string(forKey: Key.notificationGlowScope),
           let parsed = NotificationGlowScope(rawValue: raw) {
            self.notificationGlowScope = parsed
        } else {
            self.notificationGlowScope = .selectedApps
        }

        if let raw = defaults.string(forKey: Key.notificationGlowStyle),
           let parsed = NotificationGlowStyle(rawValue: raw) {
            self.notificationGlowStyle = parsed
        } else {
            self.notificationGlowStyle = .pulse
        }

        if let raw = defaults.string(forKey: Key.notificationGlowIntensity),
           let parsed = NotificationGlowIntensity(rawValue: raw) {
            self.notificationGlowIntensity = parsed
        } else {
            self.notificationGlowIntensity = .balanced
        }

        if defaults.object(forKey: Key.notificationGlowDurationSeconds) != nil {
            self.notificationGlowDurationSeconds = Self.clampGlowDuration(defaults.integer(forKey: Key.notificationGlowDurationSeconds))
        } else {
            self.notificationGlowDurationSeconds = 5
        }

        self.notificationGlowKeepUntilOpened = defaults.object(forKey: Key.notificationGlowKeepUntilOpened) != nil
            ? defaults.bool(forKey: Key.notificationGlowKeepUntilOpened)
            : true

        self.notificationGlowHaptic = defaults.object(forKey: Key.notificationGlowHaptic) != nil
            ? defaults.bool(forKey: Key.notificationGlowHaptic)
            : false

        if let data = defaults.data(forKey: Key.watchedNotificationApps),
           let decoded = try? JSONDecoder().decode([WatchedNotificationApp].self, from: data) {
            self.watchedNotificationApps = decoded
        } else {
            self.watchedNotificationApps = []
        }
    }

    private static func clampHoverDelay(_ value: Int) -> Int {
        min(max(value, 60), 600)
    }

    private static func clampGlowDuration(_ value: Int) -> Int {
        min(max(value, 2), 15)
    }
}
