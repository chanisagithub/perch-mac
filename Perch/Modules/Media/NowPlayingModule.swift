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
    /// Vibrant dominant color extracted once per track from `artwork`, used to tint the iOS-style waveform.
    let artworkAccent: AppIconColorExtractor.RGBTriple?

    init(
        track: NowPlayingTrack,
        artwork: NSImage?,
        appIcon: NSImage?,
        displayedElapsed: TimeInterval,
        artworkAccent: AppIconColorExtractor.RGBTriple? = nil
    ) {
        self.track = track
        self.artwork = artwork
        self.appIcon = appIcon
        self.displayedElapsed = displayedElapsed
        self.artworkAccent = artworkAccent
    }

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

    private struct PendingBrowserCandidate {
        var track: NowPlayingTrack
        var artwork: CGImage?
        var artworkChanged: Bool
    }

    private let provider: any MediaProvider
    private let peekOnTrackChange: () -> Bool
    private let browserConfirmationDelay: TimeInterval
    private let isBrowserAudioActive: @MainActor (String) -> Bool?
    private let frontmostBrowserWindowTitle: @MainActor (String) -> String?
    private let onViewStateChanged: @MainActor (NowPlayingViewState?) -> Void
    private let onHealthChanged: @MainActor (MediaProviderHealth) -> Void

    private var publishAction: (@MainActor (ModuleAction) -> Void)?
    private var currentTrack: NowPlayingTrack?
    private var currentArtwork: NSImage?
    private var currentArtworkAccent: AppIconColorExtractor.RGBTriple?
    private var currentAppIconBundleID: String?
    private var currentAppIcon: NSImage?
    private var appIconTask: Task<Void, Never>?
    private var lastAnnouncedTrackID: String?
    private var pendingBrowserCandidate: PendingBrowserCandidate?
    private var browserConfirmWorkItem: DispatchWorkItem?
    private var isProgressVisible: Bool = false
    private var progressTimer: DispatchSourceTimer?
    private var isStarted: Bool = false

    init(
        provider: any MediaProvider = MediaRemoteAdapterProvider(),
        peekOnTrackChange: @escaping () -> Bool,
        browserConfirmationDelay: TimeInterval = 1.5,
        isBrowserAudioActive: @escaping @MainActor (String) -> Bool? = { bundleID in
            CoreAudioProcessActivityChecker.isBrowserProducingAudio(bundleIdentifier: bundleID)
        },
        frontmostBrowserWindowTitle: @escaping @MainActor (String) -> String? = { bundleID in
            FrontmostBrowserWindowTitleReader.focusedWindowTitle(forBundleIdentifier: bundleID)
        },
        onViewStateChanged: @escaping @MainActor (NowPlayingViewState?) -> Void,
        onHealthChanged: @escaping @MainActor (MediaProviderHealth) -> Void
    ) {
        self.provider = provider
        self.peekOnTrackChange = peekOnTrackChange
        self.browserConfirmationDelay = max(0, browserConfirmationDelay)
        self.isBrowserAudioActive = isBrowserAudioActive
        self.frontmostBrowserWindowTitle = frontmostBrowserWindowTitle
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
        cancelPendingBrowserConfirmation()
        appIconTask?.cancel()
        appIconTask = nil
        provider.stop()

        currentTrack = nil
        currentArtwork = nil
        currentArtworkAccent = nil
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
                displayedElapsed: clamped,
                artworkAccent: currentArtworkAccent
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
            cancelPendingBrowserConfirmation()
            stopProgressTimer()
            appIconTask?.cancel()
            appIconTask = nil
            let hadTrack = currentTrack != nil
            currentTrack = nil
            currentArtwork = nil
            currentArtworkAccent = nil
            currentAppIconBundleID = nil
            currentAppIcon = nil
            lastAnnouncedTrackID = nil
            onViewStateChanged(nil)
            if hadTrack {
                publishAction?(.revoke(eventID: Self.eventID))
            }
            return
        }

        // Native media apps (Spotify, Apple Music, IINA, VLC, etc.) commit immediately with 0 ms delay.
        guard BrowserMediaPreviewFilter.isWebBrowser(bundleIdentifier: track.bundleIdentifier) else {
            cancelPendingBrowserConfirmation()
            commitTrackUpdate(update, track: track)
            return
        }

        // Updates for an already-accepted browser video (pause, resume, seek, artwork) apply immediately.
        if currentTrack?.trackID == track.trackID {
            cancelPendingBrowserConfirmation()
            commitTrackUpdate(update, track: track)
            return
        }

        // Brand-new browser media session: filter hover previews, muted feed snippets, and Shorts/Reels.
        guard track.isPlaying else {
            if pendingBrowserCandidate?.track.trackID == track.trackID {
                cancelPendingBrowserConfirmation()
            }
            return
        }

        if BrowserMediaPreviewFilter.shouldImmediatelyRejectBrowserPreview(track: track) {
            cancelPendingBrowserConfirmation()
            return
        }

        if var existing = pendingBrowserCandidate, existing.track.trackID == track.trackID {
            existing.track = track
            if update.artworkChanged {
                existing.artwork = update.artwork
                existing.artworkChanged = true
            }
            pendingBrowserCandidate = existing
            if browserConfirmationDelay <= 0 {
                confirmPendingBrowserCandidate(expectedTrackID: track.trackID)
            }
            return
        }

        cancelPendingBrowserConfirmation()
        pendingBrowserCandidate = PendingBrowserCandidate(
            track: track,
            artwork: update.artwork,
            artworkChanged: update.artworkChanged || update.artwork != nil
        )

        if browserConfirmationDelay <= 0 {
            confirmPendingBrowserCandidate(expectedTrackID: track.trackID)
            return
        }

        let targetID = track.trackID
        let work = DispatchWorkItem { [weak self] in
            self?.confirmPendingBrowserCandidate(expectedTrackID: targetID)
        }
        browserConfirmWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + browserConfirmationDelay, execute: work)
    }

    private func confirmPendingBrowserCandidate(expectedTrackID: String) {
        browserConfirmWorkItem = nil
        guard isStarted,
              let candidate = pendingBrowserCandidate,
              candidate.track.trackID == expectedTrackID else {
            return
        }
        pendingBrowserCandidate = nil

        let track = candidate.track
        guard track.isPlaying,
              !BrowserMediaPreviewFilter.shouldImmediatelyRejectBrowserPreview(track: track) else {
            return
        }

        // Layer 1: Ignore muted browser hover/feed previews (browser audio helper is not outputting sound).
        if isBrowserAudioActive(track.bundleIdentifier) == false {
            return
        }

        // Layer 4: When Accessibility is already granted, verify the frontmost browser tab isn't a feed/home/search page.
        let windowTitle = frontmostBrowserWindowTitle(track.bundleIdentifier)
        if BrowserMediaPreviewFilter.isFrontmostBrowserOnFeedPage(frontmostWindowTitle: windowTitle, track: track) {
            return
        }

        let confirmedUpdate = MediaUpdate(
            track: track,
            artwork: candidate.artwork,
            artworkChanged: candidate.artworkChanged
        )
        commitTrackUpdate(confirmedUpdate, track: track)
    }

    private func cancelPendingBrowserConfirmation() {
        browserConfirmWorkItem?.cancel()
        browserConfirmWorkItem = nil
        pendingBrowserCandidate = nil
    }

    private func commitTrackUpdate(_ update: MediaUpdate, track: NowPlayingTrack) {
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
                currentArtworkAccent = AppIconColorExtractor.extractDominantColor(from: cgImage)
            } else {
                currentArtwork = nil
                currentArtworkAccent = nil
            }
        } else if isNewTrack, track.artworkKey == nil {
            currentArtwork = nil
            currentArtworkAccent = nil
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
            displayedElapsed: elapsed,
            artworkAccent: currentArtworkAccent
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
