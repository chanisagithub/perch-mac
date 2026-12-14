import Foundation

/// Line-synced lyrics `IslandModule` backed by LRCLIB (off by default).
/// Uses zero extra timers — resolves the active lyric line on demand when Now Playing
/// advances its visibility-gated elapsed timestamp while expanded.
@MainActor
final class LyricsModule: IslandModule {
    nonisolated static let moduleID = "module.extras.lyrics"

    let id: String = LyricsModule.moduleID
    let displayName: String = "Synced Lyrics"

    private let client: LRCLIBClient
    private let onActiveLyricChanged: @MainActor (ActiveLyric?) -> Void

    private var isStarted: Bool = false
    private var currentTrackID: String?
    private var currentLyrics: SyncedLyrics?
    private var lastDisplayedElapsed: TimeInterval = 0
    private var lastActiveLyric: ActiveLyric?
    private var fetchTask: Task<Void, Never>?

    init(
        client: LRCLIBClient = LRCLIBClient(),
        onActiveLyricChanged: @escaping @MainActor (ActiveLyric?) -> Void
    ) {
        self.client = client
        self.onActiveLyricChanged = onActiveLyricChanged
    }

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
        guard !isStarted else { return }
        isStarted = true
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        fetchTask?.cancel()
        fetchTask = nil
        currentTrackID = nil
        currentLyrics = nil
        lastActiveLyric = nil
        onActiveLyricChanged(nil)
        let client = self.client
        Task.detached(priority: .utility) {
            await client.clearMemoryCache()
        }
    }

    /// Synchronizes lyrics state with the active `NowPlayingViewState` (no polling or extra timers).
    func handleNowPlayingChanged(_ media: NowPlayingViewState?) {
        guard isStarted else { return }

        guard let media else {
            fetchTask?.cancel()
            fetchTask = nil
            currentTrackID = nil
            currentLyrics = nil
            emitActiveLyric(nil)
            return
        }

        lastDisplayedElapsed = media.displayedElapsed

        if media.track.trackID != currentTrackID {
            currentTrackID = media.track.trackID
            currentLyrics = nil
            emitActiveLyric(nil)
            fetchLyrics(for: media.track)
        } else if let lyrics = currentLyrics {
            emitActiveLyric(lyrics.activeLine(at: media.displayedElapsed))
        }
    }

    private func fetchLyrics(for track: NowPlayingTrack) {
        fetchTask?.cancel()
        let expectedID = track.trackID
        let client = self.client

        fetchTask = Task { [weak self] in
            let fetched = await client.lyrics(for: track)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isStarted, self.currentTrackID == expectedID else { return }
                self.currentLyrics = fetched
                self.emitActiveLyric(fetched?.activeLine(at: self.lastDisplayedElapsed))
            }
        }
    }

    private func emitActiveLyric(_ lyric: ActiveLyric?) {
        guard lyric != lastActiveLyric else { return }
        lastActiveLyric = lyric
        onActiveLyricChanged(lyric)
    }
}
