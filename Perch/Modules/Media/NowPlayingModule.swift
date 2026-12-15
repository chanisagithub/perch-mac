import AppKit
import CoreGraphics
import Foundation
import OSLog

/// Presentation payload for the active Now Playing track consumed by SwiftUI island views.
struct NowPlayingViewState {
    let track: NowPlayingTrack
    let artwork: NSImage?
    let appIcon: NSImage?
    let displayedElapsed: TimeInterval

    var progress: Double {
        guard track.duration > 0 else { return 0 }
        return min(max(displayedElapsed / track.duration, 0), 1)
    }
}

/// Now Playing `IslandModule` powered by any replaceable `MediaProvider`.
///
/// Timer discipline:
/// - Zero timers while collapsed, peeking, hidden, asleep, locked, or paused.
/// - Runs a single coalesced 0.5 s timer ONLY while the expanded progress bar is visibly advancing.
@MainActor
final class NowPlayingModule: IslandModule {
    static let moduleID = "module.nowPlaying"
    static let eventID = "module.nowPlaying.active"

    let id: String = NowPlayingModule.moduleID
    let displayName: String = "Now Playing"

    private let provider: any MediaProvider
    private let peekOnTrackChange: () -> Bool
    private let onViewStateChanged: @MainActor (NowPlayingViewState?) -> Void
    private let onHealthChanged: @MainActor (MediaProviderHealth) -> Void

    private var publishAction: (@MainActor (ModuleAction) -> Void)?
    private var currentTrack: NowPlayingTrack?
    private var currentArtwork: NSImage?
    private var currentAppIconBundleID: String?
    private var currentAppIcon: NSImage?
    private var appIconTask: Task<Void, Never>?
    private var lastAnnouncedTrackID: String?
    private var isProgressVisible: Bool = false
    private var progressTimer: DispatchSourceTimer?
    private var isStarted: Bool = false

    init(
        provider: any MediaProvider = MediaRemoteAdapterProvider(),
        peekOnTrackChange: @escaping () -> Bool,
        onViewStateChanged: @escaping @MainActor (NowPlayingViewState?) -> Void,
        onHealthChanged: @escaping @MainActor (MediaProviderHealth) -> Void
    ) {
        self.provider = provider
        self.peekOnTrackChange = peekOnTrackChange
        self.onViewStateChanged = onViewStateChanged
        self.onHealthChanged = onHealthChanged
    }

    var hasActiveProgressTimer: Bool {
        progressTimer != nil
    }

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
        guard !isStarted else { return }
        isStarted = true
        self.publishAction = publish

        provider.start(
            onUpdate: { [weak self] update in
                Task { @MainActor [weak self] in
                    self?.handleMediaUpdate(update)
                }
            },
            onHealthChanged: { [weak self] health in
                Task { @MainActor [weak self] in
                    self?.onHealthChanged(health)
                }
            }
        )
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        stopProgressTimer()
        appIconTask?.cancel()
        appIconTask = nil
        provider.stop()

        currentTrack = nil
        currentArtwork = nil
        currentAppIconBundleID = nil
        currentAppIcon = nil
        lastAnnouncedTrackID = nil
        publishAction = nil

        onViewStateChanged(nil)
        onHealthChanged(.stopped)
    }

    /// Called by `AppCoordinator` when visibility/presentation/sleep/lock state changes.
    func setProgressVisible(_ visible: Bool) {
        guard isProgressVisible != visible else { return }
        isProgressVisible = visible
        reconcileProgressTimer()
        if visible {
            emitCurrentViewState(now: Date())
        }
    }

    func send(_ command: MediaCommand) {
        guard isStarted else { return }

        // Optimistically reflect seek position immediately while the command dispatches off-main.
        if case let .seek(seconds) = command, let track = currentTrack {
            let clamped = track.duration > 0 ? min(max(0, seconds), track.duration) : max(0, seconds)
            onViewStateChanged(NowPlayingViewState(
                track: track,
                artwork: currentArtwork,
                appIcon: currentAppIcon,
                displayedElapsed: clamped
            ))
        }

        provider.send(command)
    }

    func runSelfTest() async -> Bool {
        await provider.runSelfTest()
    }

    // MARK: - Update Handling

    private func handleMediaUpdate(_ update: MediaUpdate) {
        guard isStarted else { return }

        guard let track = update.track else {
            stopProgressTimer()
            appIconTask?.cancel()
            appIconTask = nil
            let hadTrack = currentTrack != nil
            currentTrack = nil
            currentArtwork = nil
            currentAppIconBundleID = nil
            currentAppIcon = nil
            lastAnnouncedTrackID = nil
            onViewStateChanged(nil)
            if hadTrack {
                publishAction?(.revoke(eventID: Self.eventID))
            }
            return
        }

        let previousTrackID = currentTrack?.trackID
        let isNewTrack = previousTrackID != track.trackID
        currentTrack = track

        if currentAppIconBundleID != track.bundleIdentifier {
            currentAppIconBundleID = track.bundleIdentifier
            currentAppIcon = nil
            resolveAppIconOffMain(forBundleID: track.bundleIdentifier)
        }

        if update.artworkChanged {
            if let cgImage = update.artwork {
                currentArtwork = NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: cgImage.width, height: cgImage.height)
                )
            } else {
                currentArtwork = nil
            }
        } else if isNewTrack, track.artworkKey == nil {
            currentArtwork = nil
        }

        emitCurrentViewState(now: Date())
        reconcileProgressTimer()

        let shouldPeek = isNewTrack
            && track.isPlaying
            && peekOnTrackChange()
            && lastAnnouncedTrackID != track.trackID

        if track.isPlaying {
            lastAnnouncedTrackID = track.trackID
        }

        let event = IslandEvent(
            id: Self.eventID,
            moduleID: Self.moduleID,
            priority: .nowPlaying,
            kind: .nowPlaying(title: track.title, artist: track.artist, isPlaying: track.isPlaying),
            prefersPeek: shouldPeek,
            peekDuration: 3.0,
            expiresAt: nil,
            timestamp: Date()
        )
        publishAction?(.publish(event))
    }

    private func emitCurrentViewState(now: Date) {
        guard let track = currentTrack else {
            onViewStateChanged(nil)
            return
        }
        let elapsed = track.estimatedElapsed(at: now)
        onViewStateChanged(NowPlayingViewState(
            track: track,
            artwork: currentArtwork,
            appIcon: currentAppIcon,
            displayedElapsed: elapsed
        ))
    }

    private func resolveAppIconOffMain(forBundleID bundleID: String) {
        appIconTask?.cancel()
        appIconTask = Task { [weak self] in
            let cgIcon = await AppIconResolver.shared.icon(forBundleIdentifier: bundleID)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isStarted, self.currentAppIconBundleID == bundleID else { return }
                if let cgIcon {
                    self.currentAppIcon = NSImage(
                        cgImage: cgIcon,
                        size: NSSize(width: cgIcon.width, height: cgIcon.height)
                    )
                } else {
                    self.currentAppIcon = nil
                }
                self.emitCurrentViewState(now: Date())
            }
        }
    }

    private func reconcileProgressTimer() {
        let shouldRun = isStarted
            && isProgressVisible
            && (currentTrack?.isPlaying == true)
            && ((currentTrack?.duration ?? 0) > 0)

        if shouldRun {
            startProgressTimerIfNeeded()
        } else {
            stopProgressTimer()
        }
    }

    private func startProgressTimerIfNeeded() {
        guard progressTimer == nil else { return }

        let timer = DispatchSource.makeTimerSource(queue: .main)
        // 0.5 s cadence with generous leeway keeps progress smooth while minimizing CPU wake-ups.
        timer.schedule(deadline: .now() + 0.5, repeating: .milliseconds(500), leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.emitCurrentViewState(now: Date())
            }
        }
        timer.resume()
        progressTimer = timer
    }

    private func stopProgressTimer() {
        progressTimer?.cancel()
        progressTimer = nil
    }
}
