import Foundation

/// Replaceable abstraction over macOS now-playing metadata and playback controls.
/// Keeping `mediaremote-adapter` behind this protocol allows swapping providers cleanly
/// if a future macOS update restricts the current adapter.
protocol MediaProvider: AnyObject, Sendable {
    func start(
        onUpdate: @escaping @Sendable (MediaUpdate) -> Void,
        onHealthChanged: @escaping @Sendable (MediaProviderHealth) -> Void
    )
    func stop()
    func send(_ command: MediaCommand)
    func runSelfTest() async -> Bool
}
