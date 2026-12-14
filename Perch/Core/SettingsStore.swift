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
        static let enableNowPlaying = "perch.module.nowPlaying.enabled"
        static let peekOnTrackChange = "perch.module.nowPlaying.peekOnTrackChange"
        static let enableCodingAgents = "perch.module.agents.enabled"
        static let enablePowerAndDevices = "perch.module.powerDevices.enabled"
        static let showVolumePeek = "perch.module.powerDevices.volumePeek"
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
    }

    private static func clampHoverDelay(_ value: Int) -> Int {
        min(max(value, 60), 600)
    }
}
