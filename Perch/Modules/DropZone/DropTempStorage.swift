import Foundation
import OSLog

/// Manages temporary copies for file promises, raw image drops, and text AirDrop materialization
/// strictly under `~/Library/Caches/<bundle id>/Drops/<uuid>/`.
///
/// Safety invariants:
/// - Never writes or deletes outside `baseDirectoryURL`.
/// - Reference-counts batch directories so a temp copy shared between the Shelf and an active
///   AirDrop session is deleted only once both owners release it.
/// - Never logs file names or contents — counts only.
final class DropTempStorage: @unchecked Sendable {
    let baseDirectoryURL: URL

    private let lock = NSLock()
    private var batchRefCounts: [URL: Int] = [:]

    init(baseDirectoryURL: URL? = nil) {
        if let baseDirectoryURL {
            self.baseDirectoryURL = baseDirectoryURL.standardizedFileURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let bundleID = Bundle.main.bundleIdentifier ?? "com.perch.mac"
            self.baseDirectoryURL = caches
                .appendingPathComponent(bundleID, isDirectory: true)
                .appendingPathComponent("Drops", isDirectory: true)
                .standardizedFileURL
        }
    }

    /// Sweeps any orphaned `<uuid>` drop directories left behind by prior runs or crashes.
    @discardableResult
    func sweepOrphanedDirectories() -> Int {
        let fm = FileManager.default
        guard fm.fileExists(atPath: baseDirectoryURL.path) else {
            return 0
        }

        let activeBatches: Set<URL> = lock.withLock { Set(batchRefCounts.keys) }
        guard let entries = try? fm.contentsOfDirectory(
            at: baseDirectoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var sweptCount = 0
        for entry in entries {
            let standardized = entry.standardizedFileURL
            guard !activeBatches.contains(standardized), isStrictlyInsideBase(standardized) else {
                continue
            }
            if (try? fm.removeItem(at: standardized)) != nil {
                sweptCount += 1
            }
        }

        if sweptCount > 0 {
            PerchLog.dropZone.info("Swept \(sweptCount, privacy: .public) orphaned drop temp folder(s)")
        }
        return sweptCount
    }

    /// Creates a new isolated `<base>/<uuid>/` directory with owner-only permissions (`0700`).
    func createBatchDirectory(id: UUID = UUID()) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(
            at: baseDirectoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let dir = baseDirectoryURL.appendingPathComponent(id.uuidString, isDirectory: true).standardizedFileURL
        try fm.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return dir
    }

    /// Writes image data into a temp file inside `batchDirectory`.
    func writeImageData(
        _ data: Data,
        fileExtension: String = "png",
        in batchDirectory: URL,
        index: Int
    ) throws -> URL {
        let safeExt = sanitizedExtension(fileExtension, fallback: "png")
        let name = index == 0 ? "Image.\(safeExt)" : "Image-\(index + 1).\(safeExt)"
        let url = batchDirectory.appendingPathComponent(name, isDirectory: false).standardizedFileURL
        guard isStrictlyInsideBase(url) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try data.write(to: url, options: [.atomic])
        return url
    }

    /// Writes plain UTF-8 text to a temp `.txt` file inside `batchDirectory` (used when AirDropping text).
    func writeTextFile(
        _ text: String,
        in batchDirectory: URL,
        index: Int
    ) throws -> URL {
        let name = index == 0 ? "Text.txt" : "Text-\(index + 1).txt"
        let url = batchDirectory.appendingPathComponent(name, isDirectory: false).standardizedFileURL
        guard isStrictlyInsideBase(url) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        guard let data = text.data(using: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try data.write(to: url, options: [.atomic])
        return url
    }

    /// Increments the ownership count for `batchDirectory`.
    func retainBatch(_ batchDirectory: URL) {
        let standardized = batchDirectory.standardizedFileURL
        guard isStrictlyInsideBase(standardized) else { return }
        lock.withLock {
            batchRefCounts[standardized, default: 0] += 1
        }
    }

    /// Decrements the ownership count for `batchDirectory` and removes it once no owner remains.
    func releaseBatch(_ batchDirectory: URL) {
        let standardized = batchDirectory.standardizedFileURL
        guard isStrictlyInsideBase(standardized) else { return }

        let shouldDelete: Bool = lock.withLock {
            guard let count = batchRefCounts[standardized] else {
                return true
            }
            if count <= 1 {
                batchRefCounts.removeValue(forKey: standardized)
                return true
            }
            batchRefCounts[standardized] = count - 1
            return false
        }

        if shouldDelete {
            removeDirectoryIfInsideBase(standardized)
        }
    }

    /// Deletes a single temporary file inside a batch directory, and prunes the batch folder if empty.
    func removeTempFile(_ fileURL: URL, batchDirectory: URL?) {
        let standardizedFile = fileURL.standardizedFileURL
        guard isStrictlyInsideBase(standardizedFile) else { return }
        try? FileManager.default.removeItem(at: standardizedFile)

        if let batchDirectory {
            let standardizedBatch = batchDirectory.standardizedFileURL
            let hasActiveRetainers: Bool = lock.withLock {
                (batchRefCounts[standardizedBatch] ?? 0) > 0
            }
            if !hasActiveRetainers,
               isStrictlyInsideBase(standardizedBatch),
               let remaining = try? FileManager.default.contentsOfDirectory(atPath: standardizedBatch.path),
               remaining.isEmpty {
                removeDirectoryIfInsideBase(standardizedBatch)
            }
        }
    }

    /// Removes all tracked temporary batches immediately (called on module stop or app quit).
    func cleanupAll() {
        let batches: [URL] = lock.withLock {
            let keys = Array(batchRefCounts.keys)
            batchRefCounts.removeAll()
            return keys
        }
        for dir in batches {
            removeDirectoryIfInsideBase(dir)
        }
    }

    func activeBatchCount() -> Int {
        lock.withLock { batchRefCounts.count }
    }

    func isStrictlyInsideBase(_ url: URL) -> Bool {
        let basePath = baseDirectoryURL.standardizedFileURL.path
        let candidatePath = url.standardizedFileURL.path
        let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
        return candidatePath.hasPrefix(prefix) && candidatePath.count > prefix.count
    }

    private func removeDirectoryIfInsideBase(_ directory: URL) {
        guard isStrictlyInsideBase(directory) else { return }
        if FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func sanitizedExtension(_ ext: String, fallback: String) -> String {
        let cleaned = ext.lowercased().filter { $0.isLetter || $0.isNumber }
        return cleaned.isEmpty ? fallback : cleaned
    }
}
