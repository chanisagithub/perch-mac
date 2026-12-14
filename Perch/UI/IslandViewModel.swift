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

    var onTogglePin: (@MainActor () -> Void)?
    var onOpenSettings: (@MainActor () -> Void)?
    var onDismissEvent: (@MainActor (String) -> Void)?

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
