import Foundation
import Observation

/// Observable presentation model shared between `AppCoordinator` and SwiftUI island views.
@MainActor
@Observable
final class IslandViewModel {
    var snapshot: IslandStateSnapshot
    var layout: IslandScreenLayout?
    var reduceMotion: Bool
    var showIdlePillOnNotchless: Bool
    var nowPlaying: NowPlayingViewState?
    var mediaProviderHealth: MediaProviderHealth = .stopped
    var agentSessions: [AgentSession] = []
    var agentListenerHealth: AgentListenerHealth = .stopped
    var battery: BatterySnapshot?
    var volume: VolumeSnapshot?
    var activeLyric: ActiveLyric?
    var weatherStatus: WeatherStatus = .off
    var temperatureUnit: TemperatureUnit = .celsius

    var onTogglePin: (@MainActor () -> Void)?
    var onOpenSettings: (@MainActor () -> Void)?
    var onDismissEvent: (@MainActor (String) -> Void)?
    var onMediaCommand: (@MainActor (MediaCommand) -> Void)?
    var onDismissAgentSession: (@MainActor (String) -> Void)?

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
