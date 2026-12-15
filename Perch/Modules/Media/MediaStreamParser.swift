import Foundation

/// Pure stateful parser for newline-delimited JSON output from `mediaremote-adapter` `stream` mode.
/// Handles both full snapshots (`diff: false`) and incremental diffs (`diff: true`, `null` deletions).
struct MediaStreamParser {
    enum ParseOutcome {
        case ignored
        case cleared
        case updated(track: NowPlayingTrack, artworkBase64: String?)
    }

    private var state: [String: Any] = [:]

    init() {}

    mutating func reset() {
        state.removeAll()
    }

    mutating func parseLine(_ data: Data, fallbackNow: Date = Date()) -> ParseOutcome {
        guard !data.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .ignored
        }

        if let type = root["type"] as? String, type != "data" {
            return .ignored
        }

        guard let payload = root["payload"] as? [String: Any] else {
            return .ignored
        }

        let isDiff = (root["diff"] as? Bool) ?? false
        let incomingArtworkKeyPresent = payload.keys.contains("artworkData")

        if !isDiff {
            state = payload.filter { !($0.value is NSNull) }
        } else {
            for (key, value) in payload {
                if value is NSNull {
                    state.removeValue(forKey: key)
                } else {
                    state[key] = value
                }
            }
        }

        // Empty payload or missing mandatory title/bundle means no active media (e.g. player quit).
        guard let rawTitle = state["title"] as? String else {
            return .cleared
        }
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return .cleared
        }

        let bundleID = AppAppearanceResolver.effectiveBundleIdentifier(
            bundleID: state["bundleIdentifier"] as? String,
            parentBundleID: state["parentApplicationBundleIdentifier"] as? String
        )
        guard !bundleID.isEmpty else {
            return .cleared
        }

        let artist = (state["artist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let album = (state["album"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isPlaying = parseBool(state["playing"]) ?? false
        let playbackRate = parseDouble(state["playbackRate"]) ?? (isPlaying ? 1.0 : 0.0)

        let duration = parseDurationSeconds(from: state)
        let elapsed = parseElapsedSeconds(from: state)
        let timestamp = parseTimestamp(from: state) ?? fallbackNow

        let commands = parseSupportedCommands(state["supportedCommands"])
        let trackID = buildTrackID(state: state, bundleID: bundleID, title: title, artist: artist, album: album)

        let currentArtworkBase64 = state["artworkData"] as? String
        let artworkKey = currentArtworkBase64.map { Self.makeArtworkKey(trackID: trackID, base64: $0) }

        // Only emit raw base64 when this message delivered/changed artwork (avoids redundant base64 decode on diffs).
        let emittedArtworkBase64: String? = (!isDiff || incomingArtworkKeyPresent) ? currentArtworkBase64 : nil

        let track = NowPlayingTrack(
            trackID: trackID,
            title: title,
            artist: artist,
            album: album,
            bundleIdentifier: bundleID,
            isPlaying: isPlaying,
            playbackRate: playbackRate,
            duration: max(0, duration),
            elapsedTime: max(0, elapsed),
            timestamp: timestamp,
            canPlayPause: commands.canPlayPause,
            canNext: commands.canNext,
            canPrevious: commands.canPrevious,
            canSeek: commands.canSeek,
            artworkKey: artworkKey
        )

        return .updated(track: track, artworkBase64: emittedArtworkBase64)
    }

    // MARK: - Field Helpers

    private func buildTrackID(
        state: [String: Any],
        bundleID: String,
        title: String,
        artist: String,
        album: String
    ) -> String {
        if let contentID = state["contentItemIdentifier"] as? String, !contentID.isEmpty {
            return "\(bundleID)|\(contentID)"
        }
        if let uniqueID = state["uniqueIdentifier"] {
            return "\(bundleID)|\(uniqueID)"
        }
        return "\(bundleID)|\(title)|\(artist)|\(album)"
    }

    private func parseDurationSeconds(from dict: [String: Any]) -> TimeInterval {
        if let micros = parseDouble(dict["durationMicros"]) {
            return micros / 1_000_000.0
        }
        return parseDouble(dict["duration"]) ?? 0
    }

    private func parseElapsedSeconds(from dict: [String: Any]) -> TimeInterval {
        if let micros = parseDouble(dict["elapsedTimeMicros"]) {
            return micros / 1_000_000.0
        }
        return parseDouble(dict["elapsedTime"]) ?? 0
    }

    private func parseTimestamp(from dict: [String: Any]) -> Date? {
        if let epochMicros = parseDouble(dict["timestampEpochMicros"]), epochMicros > 0 {
            return Date(timeIntervalSince1970: epochMicros / 1_000_000.0)
        }
        if let iso = dict["timestamp"] as? String {
            return Self.parseISO8601(iso)
        }
        return nil
    }

    private static func parseISO8601(_ string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) {
            return date
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }

    private struct CommandCapabilities {
        var canPlayPause = true
        var canNext = true
        var canPrevious = true
        var canSeek = false
    }

    private func parseSupportedCommands(_ raw: Any?) -> CommandCapabilities {
        guard let list = raw as? [[String: Any]], !list.isEmpty else {
            return CommandCapabilities()
        }

        var enabledIDs = Set<Int>()
        for entry in list {
            guard let id = parseInt(entry["id"]) else { continue }
            let enabled = parseBool(entry["enabled"]) ?? true
            if enabled {
                enabledIDs.insert(id)
            }
        }

        // MRCommand IDs: Play=0, Pause=1, TogglePlayPause=2, NextTrack=4, PreviousTrack=5, SeekToPlaybackPosition=24
        return CommandCapabilities(
            canPlayPause: enabledIDs.contains(2) || enabledIDs.contains(0) || enabledIDs.contains(1),
            canNext: enabledIDs.contains(4),
            canPrevious: enabledIDs.contains(5),
            canSeek: enabledIDs.contains(24)
        )
    }

    private func parseBool(_ value: Any?) -> Bool? {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }

    private func parseInt(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    private func parseDouble(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }

    static func makeArtworkKey(trackID: String, base64: String) -> String {
        "\(trackID)#\(base64.count)#\(base64.prefix(20))#\(base64.suffix(20))"
    }
}

/// Incremental newline splitter for pipe streams with a defensive line-size cap.
struct StreamLineBuffer {
    private var buffer = Data()
    private let maxLineBytes: Int

    init(maxLineBytes: Int = 8 * 1024 * 1024) {
        self.maxLineBytes = maxLineBytes
    }

    mutating func append(_ chunk: Data) -> [Data] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)

        var lines: [Data] = []
        let newline: UInt8 = 0x0A

        while let newlineIndex = buffer.firstIndex(of: newline) {
            let line = Data(buffer[buffer.startIndex..<newlineIndex])
            buffer.removeSubrange(buffer.startIndex...newlineIndex)
            if !line.isEmpty {
                lines.append(line)
            }
        }

        // Guard against runaway memory if a malformed stream omits newlines.
        if buffer.count > maxLineBytes {
            buffer.removeAll(keepingCapacity: false)
        }

        return lines
    }

    mutating func reset() {
        buffer.removeAll(keepingCapacity: false)
    }
}
