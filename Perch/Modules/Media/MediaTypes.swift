import CoreGraphics
import Foundation

/// Immutable snapshot of the currently active track reported by a `MediaProvider`.
struct NowPlayingTrack: Equatable, Sendable {
    let trackID: String
    let title: String
    let artist: String
    let album: String
    let bundleIdentifier: String
    let isPlaying: Bool
    let playbackRate: Double
    let duration: TimeInterval
    let elapsedTime: TimeInterval
    let timestamp: Date
    let canPlayPause: Bool
    let canNext: Bool
    let canPrevious: Bool
    let canSeek: Bool
    let artworkKey: String?

    /// Estimates the live elapsed playback time at `now` without polling the media player.
    func estimatedElapsed(at now: Date) -> TimeInterval {
        let clampedBase = max(0, elapsedTime)
        guard isPlaying, playbackRate > 0 else {
            return duration > 0 ? min(clampedBase, duration) : clampedBase
        }
        let delta = max(0, now.timeIntervalSince(timestamp))
        let advanced = clampedBase + (delta * playbackRate)
        return duration > 0 ? min(advanced, duration) : advanced
    }

    /// Normalized playback progress in `0...1` at `now`.
    func progress(at now: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(estimatedElapsed(at: now) / duration, 0), 1)
    }

    var subtitle: String {
        if !artist.isEmpty && !album.isEmpty {
            return "\(artist) · \(album)"
        }
        if !artist.isEmpty {
            return artist
        }
        return album
    }

    var shortAppName: String {
        switch bundleIdentifier {
        case "com.spotify.client":
            return "Spotify"
        case "com.apple.Music":
            return "Music"
        case "com.apple.Podcasts":
            return "Podcasts"
        case "com.apple.TV":
            return "TV"
        case "com.apple.Safari", "com.apple.WebKit.GPU":
            return "Safari"
        case "com.google.Chrome":
            return "Chrome"
        case "company.thebrowser.Browser":
            return "Arc"
        case "com.brave.Browser":
            return "Brave"
        case "org.mozilla.firefox":
            return "Firefox"
        case "org.videolan.vlc":
            return "VLC"
        case "com.colliderli.iina":
            return "IINA"
        case "com.tidal.desktop":
            return "TIDAL"
        default:
            let tail = bundleIdentifier.split(separator: ".").last.map(String.init) ?? "Media"
            return tail.isEmpty ? "Media" : tail
        }
    }
}

/// Playback control commands dispatched through `MediaProvider`.
enum MediaCommand: Equatable, Sendable {
    case togglePlayPause
    case play
    case pause
    case nextTrack
    case previousTrack
    case seek(TimeInterval)
}

/// Lifecycle and recovery health of the active `MediaProvider`.
enum MediaProviderHealth: Equatable, Sendable {
    case stopped
    case starting
    case streaming
    case backingOff(attempt: Int, retryIn: TimeInterval)
    case unavailable(String)

    var label: String {
        switch self {
        case .stopped:
            return "Stopped"
        case .starting:
            return "Starting…"
        case .streaming:
            return "Connected (stream)"
        case let .backingOff(attempt, retryIn):
            return "Reconnecting (attempt \(attempt), \(Int(retryIn.rounded()))s)"
        case let .unavailable(reason):
            return "Unavailable: \(reason)"
        }
    }
}

/// Event emitted by a `MediaProvider` on a background queue.
struct MediaUpdate: Sendable {
    let track: NowPlayingTrack?
    /// Downscaled album artwork image when available for `track`, or `nil` if unavailable.
    let artwork: CGImage?
    /// Indicates whether `artwork` was resolved/changed on this update (even when `nil`).
    let artworkChanged: Bool
}

enum MediaTimeFormatter {
    static func format(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
