import Foundation

/// A single timestamped lyric line parsed from an LRC document.
struct LyricLine: Equatable, Sendable {
    let time: TimeInterval
    let text: String
}

/// Active lyric window at a specific playback position.
struct ActiveLyric: Equatable, Sendable {
    let index: Int
    let current: LyricLine
    let next: LyricLine?
}

/// Parsed, sorted line-synced lyrics with O(log n) lookup.
struct SyncedLyrics: Equatable, Sendable {
    let lines: [LyricLine]
    let isInstrumental: Bool

    var isEmpty: Bool { lines.isEmpty }

    /// Returns the active lyric line at `elapsed` seconds (and the upcoming line if present).
    /// Returns `nil` when instrumental, empty, or before the first lyric timestamp.
    func activeLine(at elapsed: TimeInterval) -> ActiveLyric? {
        guard !isInstrumental, !lines.isEmpty, elapsed.isFinite else { return nil }
        guard elapsed >= lines[0].time else { return nil }

        // Binary search for the rightmost line with time <= elapsed.
        var low = 0
        var high = lines.count - 1
        var match = 0

        while low <= high {
            let mid = low + ((high - low) / 2)
            if lines[mid].time <= elapsed {
                match = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        let current = lines[match]
        let next = (match + 1 < lines.count) ? lines[match + 1] : nil
        return ActiveLyric(index: match, current: current, next: next)
    }
}

/// Pure, unit-testable parser for LRC line-synced lyrics (`[mm:ss.xx]`, `[mm:ss.xxx]`, `[mm:ss]`,
/// multi-timestamp lines, and `[offset:+/-ms]` shift tags).
enum LRCParser {
    static func parse(_ lrcText: String, instrumental: Bool = false) -> SyncedLyrics {
        if instrumental {
            return SyncedLyrics(lines: [], isInstrumental: true)
        }

        var offsetSeconds: TimeInterval = 0
        var parsed: [LyricLine] = []

        for rawLine in lrcText.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            // Handle [offset:+/-ms] tag (standard LRC: positive offset shifts lyrics earlier -> subtract from timestamps).
            if let parsedOffset = parseOffsetTag(trimmed) {
                offsetSeconds = parsedOffset
                continue
            }

            let (timestamps, lyricText) = extractTimestampsAndText(from: trimmed)
            guard !timestamps.isEmpty else { continue }

            let cleanedText = lyricText.trimmingCharacters(in: .whitespaces)
            guard !cleanedText.isEmpty else { continue }

            for time in timestamps {
                parsed.append(LyricLine(time: time, text: cleanedText))
            }
        }

        if offsetSeconds != 0 {
            parsed = parsed.map { line in
                LyricLine(time: max(0, line.time - offsetSeconds), text: line.text)
            }
        }

        parsed.sort { lhs, rhs in
            lhs.time < rhs.time
        }

        return SyncedLyrics(lines: parsed, isInstrumental: false)
    }

    private static func parseOffsetTag(_ line: String) -> TimeInterval? {
        let lower = line.lowercased()
        guard lower.hasPrefix("[offset:"), lower.hasSuffix("]") else { return nil }
        let start = lower.index(lower.startIndex, offsetBy: 8)
        let end = lower.index(before: lower.endIndex)
        let rawValue = lower[start..<end].trimmingCharacters(in: .whitespaces)
        guard let millis = Double(rawValue) else { return nil }
        return millis / 1000.0
    }

    private static func extractTimestampsAndText(from line: String) -> ([TimeInterval], String) {
        var times: [TimeInterval] = []
        var index = line.startIndex

        while index < line.endIndex, line[index] == "[" {
            guard let close = line[index...].firstIndex(of: "]") else { break }
            let inside = String(line[line.index(after: index)..<close])
            guard let seconds = parseTimestamp(inside) else {
                // Non-timestamp metadata tag like [ar:Artist] or [ti:Title]
                return ([], "")
            }
            times.append(seconds)
            index = line.index(after: close)
            while index < line.endIndex, line[index] == " " {
                index = line.index(after: index)
            }
        }

        let remainder = String(line[index...])
        return (times, remainder)
    }

    /// Parses `mm:ss`, `mm:ss.xx`, or `mm:ss.xxx` (or `mm:ss:xx` seen in older LRC files).
    static func parseTimestamp(_ raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }

        guard let minutes = Double(parts[0]), minutes >= 0 else { return nil }

        if parts.count == 3 {
            guard let secs = Double(parts[1]), secs >= 0, secs < 60,
                  let frac = Double(parts[2]), frac >= 0 else { return nil }
            let divisor = parts[2].count >= 3 ? 1000.0 : 100.0
            return (minutes * 60.0) + secs + (frac / divisor)
        }

        // Standard mm:ss or mm:ss.xx / mm:ss.xxx
        guard let secs = Double(parts[1]), secs >= 0, secs < 60 else { return nil }
        return (minutes * 60.0) + secs
    }
}
