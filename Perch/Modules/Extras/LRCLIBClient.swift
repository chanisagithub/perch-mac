import CryptoKit
import Foundation
import OSLog

/// Background LRCLIB client and per-track disk cache (https://lrclib.net).
/// Sends ONLY track metadata (`track_name`, `artist_name`, optional `album_name` & `duration`).
/// Never performs network or disk work on the main thread.
actor LRCLIBClient {
    struct CachedEntry: Codable, Sendable {
        let syncedLyrics: String?
        let instrumental: Bool
        let found: Bool
        let fetchedAt: Date
    }

    private struct APIResponse: Decodable {
        let syncedLyrics: String?
        let instrumental: Bool?
    }

    private let session: URLSession
    private let cacheDirectory: URL
    private var memoryCurrent: (key: String, lyrics: SyncedLyrics?)?
    private var memoryPrevious: (key: String, lyrics: SyncedLyrics?)?

    static var defaultCacheDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches", isDirectory: true)
        return caches
            .appendingPathComponent("com.perch.mac", isDirectory: true)
            .appendingPathComponent("lyrics", isDirectory: true)
    }

    init(
        session: URLSession? = nil,
        cacheDirectory: URL = LRCLIBClient.defaultCacheDirectory
    ) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 12
            config.httpAdditionalHeaders = ["User-Agent": "Perch/0.1 (macOS)"]
            self.session = URLSession(configuration: config)
        }
        self.cacheDirectory = cacheDirectory
    }

    /// Fetches synced lyrics once per track, preferring memory (current/previous) -> disk cache -> LRCLIB API.
    func lyrics(for track: NowPlayingTrack) async -> SyncedLyrics? {
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !artist.isEmpty else { return nil }

        let key = Self.cacheKey(title: title, artist: artist, album: track.album, duration: track.duration)

        if let mem = memoryLookup(key: key) {
            return mem
        }

        if let diskEntry = readDiskCache(forKey: key) {
            let parsed = Self.decodeLyrics(from: diskEntry)
            memoryStore(parsed, forKey: key)
            return parsed
        }

        guard let url = Self.buildRequestURL(
            title: title,
            artist: artist,
            album: track.album,
            duration: track.duration
        ) else {
            return nil
        }

        do {
            let (data, response) = try await session.data(from: url)
            guard !Task.isCancelled else { return nil }

            if let http = response as? HTTPURLResponse {
                if http.statusCode == 404 {
                    // Cache miss so we do not re-query LRCLIB for the same track.
                    let miss = CachedEntry(syncedLyrics: nil, instrumental: false, found: false, fetchedAt: Date())
                    writeDiskCache(miss, forKey: key)
                    memoryStore(nil, forKey: key)
                    return nil
                }
                guard (200..<300).contains(http.statusCode) else {
                    return nil
                }
            }

            let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
            let entry = CachedEntry(
                syncedLyrics: decoded.syncedLyrics,
                instrumental: decoded.instrumental ?? false,
                found: true,
                fetchedAt: Date()
            )
            writeDiskCache(entry, forKey: key)
            let parsed = Self.decodeLyrics(from: entry)
            memoryStore(parsed, forKey: key)
            return parsed
        } catch {
            if !Task.isCancelled {
                PerchLog.modules.warning("LRCLIB lookup failed: \(error.localizedDescription, privacy: .public)")
            }
            return nil
        }
    }

    func clearMemoryCache() {
        memoryCurrent = nil
        memoryPrevious = nil
    }

    // MARK: - Helpers

    static func buildRequestURL(title: String, artist: String, album: String, duration: TimeInterval) -> URL? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        let trimmedAlbum = album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAlbum.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: trimmedAlbum))
        }
        if duration.isFinite, duration >= 1 {
            items.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))"))
        }
        components?.queryItems = items
        return components?.url
    }

    static func cacheKey(title: String, artist: String, album: String, duration: TimeInterval) -> String {
        let bucketDuration = duration >= 1 ? "\(Int(duration.rounded()))" : "0"
        let raw = "\(artist.lowercased())|\(title.lowercased())|\(album.lowercased())|\(bucketDuration)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func decodeLyrics(from entry: CachedEntry) -> SyncedLyrics? {
        guard entry.found else { return nil }
        if entry.instrumental {
            return SyncedLyrics(lines: [], isInstrumental: true)
        }
        guard let raw = entry.syncedLyrics, !raw.isEmpty else { return nil }
        let parsed = LRCParser.parse(raw, instrumental: false)
        return parsed.isEmpty ? nil : parsed
    }

    private func memoryLookup(key: String) -> SyncedLyrics?? {
        if let cur = memoryCurrent, cur.key == key {
            return .some(cur.lyrics)
        }
        if let prev = memoryPrevious, prev.key == key {
            memoryPrevious = memoryCurrent
            memoryCurrent = prev
            return .some(prev.lyrics)
        }
        return nil
    }

    private func memoryStore(_ lyrics: SyncedLyrics?, forKey key: String) {
        if memoryCurrent?.key == key {
            memoryCurrent = (key, lyrics)
            return
        }
        memoryPrevious = memoryCurrent
        memoryCurrent = (key, lyrics)
    }

    private func cacheFileURL(forKey key: String) -> URL {
        cacheDirectory.appendingPathComponent("\(key).json")
    }

    private func readDiskCache(forKey key: String) -> CachedEntry? {
        let url = cacheFileURL(forKey: key)
        guard let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(CachedEntry.self, from: data) else {
            return nil
        }
        return entry
    }

    private func writeDiskCache(_ entry: CachedEntry, forKey key: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entry) {
            try? data.write(to: cacheFileURL(forKey: key), options: .atomic)
        }
    }
}
