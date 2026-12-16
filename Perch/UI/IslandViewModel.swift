import AppKit
import Foundation
import Observation

/// Observable presentation model shared between `AppCoordinator` and SwiftUI island views.
@MainActor
@Observable
final class IslandViewModel {
    var snapshot: IslandStateSnapshot
    var layout: IslandScreenLayout?
    var reduceMotion: Bool
    var reduceTransparency: Bool = false
    var enableLiquidGlass: Bool = true
    var showIdlePillOnNotchless: Bool
    var matchActiveAppAppearance: Bool = true
    var nowPlaying: NowPlayingViewState?
    var mediaProviderHealth: MediaProviderHealth = .stopped
    var agentSessions: [AgentSession] = []
    var agentListenerHealth: AgentListenerHealth = .stopped
    var activeAgentAppIcon: NSImage?
    var battery: BatterySnapshot?
    var volume: VolumeSnapshot?
    var activeLyric: ActiveLyric?
    var weatherStatus: WeatherStatus = .off
    var temperatureUnit: TemperatureUnit = .celsius
    var notificationGlow: NotificationGlowViewState?
    var notificationGlowHealth: NotificationGlowHealth = .stopped
    var notificationAppIcons: [String: NSImage] = [:]

    var onTogglePin: (@MainActor () -> Void)?
    var onOpenSettings: (@MainActor () -> Void)?
    var onDismissEvent: (@MainActor (String) -> Void)?
    var onMediaCommand: (@MainActor (MediaCommand) -> Void)?
    var onDismissAgentSession: (@MainActor (String) -> Void)?
    var onOpenNotificationApp: (@MainActor (String) -> Void)?
    var onDismissNotificationGlow: (@MainActor (String) -> Void)?
    var onClearAllNotificationGlows: (@MainActor () -> Void)?

    var hasActiveNotificationGlow: Bool {
        notificationGlow?.isEmpty == false
    }

    func notificationAppIcon(forBundleIdentifier bundleID: String) -> NSImage? {
        notificationAppIcons[bundleID.lowercased()]
    }

    func setNotificationAppIcon(_ image: NSImage, forBundleIdentifier bundleID: String) {
        let key = bundleID.lowercased()
        notificationAppIcons[key] = image
        if notificationAppIcons.count > 16 {
            let activeKeys = Set((notificationGlow?.activeItems ?? []).map { $0.bundleIdentifier.lowercased() })
            for existingKey in Array(notificationAppIcons.keys) where existingKey != key && !activeKeys.contains(existingKey) {
                notificationAppIcons.removeValue(forKey: existingKey)
                if notificationAppIcons.count <= 16 { break }
            }
        }
    }

    var usesLiquidGlass: Bool {
        enableLiquidGlass && !reduceTransparency
    }

    var activeAppPalette: AppColorPalette {
        guard matchActiveAppAppearance else { return .perchDefault }

        switch snapshot.activeEvent?.kind {
        case .nowPlaying:
            if let bundleID = nowPlaying?.track.bundleIdentifier {
                return AppAppearanceResolver.palette(forBundleIdentifier: bundleID)
            }
        case .agent:
            if let primary = agentSessions.first {
                return AppAppearanceResolver.palette(for: primary.agent)
            }
        default:
            break
        }
        return .perchDefault
    }

    init(
        snapshot: IslandStateSnapshot,
        layout: IslandScreenLayout?,
        reduceMotion: Bool,
        showIdlePillOnNotchless: Bool
    ) {
        self.snapshot = snapshot
        self.layout = layout
        self.reduceMotion = reduceMotion
        self.showIdlePillOnNotchless = showIdlePillOnNotchless
    }
}
