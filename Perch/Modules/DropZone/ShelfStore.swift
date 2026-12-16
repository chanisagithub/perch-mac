import AppKit
import Foundation
import QuickLookThumbnailing

/// Result of adding items into `ShelfState`, returning any expired, evicted, or overflow items
/// so the caller can release their temporary copies immediately.
struct ShelfAddResult: Equatable, Sendable {
    let addedCount: Int
    let expiredItems: [DropItem]
    let evictedItems: [DropItem]
    let overflowItems: [DropItem]

    var allRemovedItems: [DropItem] {
        expiredItems + evictedItems + overflowItems
    }
}

/// Pure in-memory Shelf model (no database, cleared on quit).
/// Enforces the 20-item cap, configurable auto-expiry (default 24h), and stale-file detection.
struct ShelfState: Equatable, Sendable {
    static let maxItems = 20

    private(set) var items: [DropItem] = []
    var expiryInterval: TimeInterval

    init(expiryInterval: TimeInterval = 24 * 3600) {
        self.expiryInterval = max(60, expiryInterval)
    }

    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }

    /// Adds normalized items newest-first while enforcing `maxItems` and removing expired entries.
    mutating func add(_ newItems: [DropItem], now: Date) -> ShelfAddResult {
        let expired = purgeExpired(now: now)
        guard !newItems.isEmpty else {
            return ShelfAddResult(addedCount: 0, expiredItems: expired, evictedItems: [], overflowItems: [])
        }

        let expiryDate = now.addingTimeInterval(expiryInterval)
        let acceptedSlice = Array(newItems.prefix(Self.maxItems))
        let overflow = newItems.count > Self.maxItems ? Array(newItems.dropFirst(Self.maxItems)) : []

        var preparedNew: [DropItem] = []
        preparedNew.reserveCapacity(acceptedSlice.count)
        for item in acceptedSlice {
            var stamped = DropItem(
                id: item.id,
                kind: item.kind,
                displayName: item.displayName,
                fileURL: item.fileURL,
                webURL: item.webURL,
                textContent: item.textContent,
                isTemporaryCopy: item.isTemporaryCopy,
                tempBatchDirectory: item.tempBatchDirectory,
                addedAt: now,
                expiresAt: expiryDate,
                isStale: false
            )
            // Deduplicate identical original (non-temp) file/folder references by refreshing timestamp.
            if !stamped.isTemporaryCopy, let fileURL = stamped.fileURL {
                if let existingIdx = items.firstIndex(where: { !$0.isTemporaryCopy && $0.fileURL == fileURL }) {
                    let existing = items.remove(at: existingIdx)
                    stamped = DropItem(
                        id: existing.id,
                        kind: stamped.kind,
                        displayName: stamped.displayName,
                        fileURL: stamped.fileURL,
                        webURL: stamped.webURL,
                        textContent: stamped.textContent,
                        isTemporaryCopy: false,
                        tempBatchDirectory: nil,
                        addedAt: now,
                        expiresAt: expiryDate,
                        isStale: false
                    )
                }
            }
            preparedNew.append(stamped)
        }

        // Insert newest items at the front.
        items.insert(contentsOf: preparedNew, at: 0)

        var evicted: [DropItem] = []
        if items.count > Self.maxItems {
            evicted = Array(items.dropFirst(Self.maxItems))
            items = Array(items.prefix(Self.maxItems))
        }

        return ShelfAddResult(
            addedCount: preparedNew.count,
            expiredItems: expired,
            evictedItems: evicted,
            overflowItems: overflow
        )
    }

    /// Removes a single item by ID.
    @discardableResult
    mutating func remove(id: UUID) -> DropItem? {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        return items.remove(at: index)
    }

    /// Clears all items and returns them so temp copies can be deleted immediately.
    @discardableResult
    mutating func clear() -> [DropItem] {
        let removed = items
        items.removeAll()
        return removed
    }

    /// Removes expired items (`expiresAt <= now`) and returns them for cleanup.
    @discardableResult
    mutating func purgeExpired(now: Date) -> [DropItem] {
        var expired: [DropItem] = []
        items.removeAll { item in
            if item.isExpired(at: now) {
                expired.append(item)
                return true
            }
            return false
        }
        return expired
    }

    /// Updates `expiryInterval` and clamps existing item deadlines if shortened.
    @discardableResult
    mutating func updateExpiryInterval(_ newInterval: TimeInterval, now: Date) -> [DropItem] {
        expiryInterval = max(60, newInterval)
        for idx in items.indices {
            let clampedExpiry = items[idx].addedAt.addingTimeInterval(expiryInterval)
            if clampedExpiry < items[idx].expiresAt {
                let item = items[idx]
                items[idx] = DropItem(
                    id: item.id,
                    kind: item.kind,
                    displayName: item.displayName,
                    fileURL: item.fileURL,
                    webURL: item.webURL,
                    textContent: item.textContent,
                    isTemporaryCopy: item.isTemporaryCopy,
                    tempBatchDirectory: item.tempBatchDirectory,
                    addedAt: item.addedAt,
                    expiresAt: clampedExpiry,
                    isStale: item.isStale
                )
            }
        }
        return purgeExpired(now: now)
    }

    /// Marks file-backed rows whose original file was moved or deleted as stale (never crashes).
    @discardableResult
    mutating func refreshStaleness(fileExists: (URL) -> Bool) -> Bool {
        var changed = false
        for idx in items.indices {
            guard let fileURL = items[idx].fileURL else { continue }
            let stale = !fileExists(fileURL)
            if items[idx].isStale != stale {
                items[idx].isStale = stale
                changed = true
            }
        }
        return changed
    }

    /// Earliest upcoming expiry timestamp so the module can schedule a single one-shot wake-up (zero timers).
    func earliestExpiry(after now: Date) -> Date? {
        items
            .map(\.expiresAt)
            .filter { $0 > now }
            .min()
    }
}

/// Bounded in-memory LRU cache (default capacity 20) for shelf thumbnails.
struct ThumbnailLRUCache<Key: Hashable, Value> {
    let capacity: Int
    /// Ordered from least-recently-used (`first`) to most-recently-used (`last`).
    private var entries: [(key: Key, value: Value)] = []

    init(capacity: Int = ShelfState.maxItems) {
        self.capacity = max(1, capacity)
    }

    var count: Int { entries.count }
    var isEmpty: Bool { entries.isEmpty }
    var keysInLRUOrder: [Key] { entries.map(\.key) }

    mutating func get(_ key: Key) -> Value? {
        guard let index = entries.firstIndex(where: { $0.key == key }) else {
            return nil
        }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.value
    }

    /// Stores `value` as most-recently-used, returning the evicted key if capacity was exceeded.
    @discardableResult
    mutating func set(_ value: Value, for key: Key) -> Key? {
        if let existingIndex = entries.firstIndex(where: { $0.key == key }) {
            entries.remove(at: existingIndex)
            entries.append((key, value))
            return nil
        }

        var evictedKey: Key?
        if entries.count >= capacity {
            evictedKey = entries.removeFirst().key
        }
        entries.append((key, value))
        return evictedKey
    }

    mutating func remove(_ key: Key) {
        entries.removeAll { $0.key == key }
    }

    mutating func removeAll() {
        entries.removeAll(keepingCapacity: false)
    }
}

/// Lazily loads Quick Look thumbnails (`<= 64 pt`) ONLY while the shelf is visible,
/// keeps at most 20 images in an LRU cache, and releases all thumbnails immediately on collapse.
@MainActor
final class ShelfThumbnailManager {
    static let maxThumbnailPointSize: CGFloat = 64

    private var cache = ThumbnailLRUCache<UUID, NSImage>(capacity: ShelfState.maxItems)
    private var inFlightRequests: [UUID: QLThumbnailGenerator.Request] = [:]
    private(set) var isShelfVisible: Bool = false
    private(set) var revision: Int = 0

    var cachedCount: Int { cache.count }

    /// Toggles thumbnail lifecycle. Collapsing the shelf cancels all pending requests and frees every image.
    func setShelfVisible(_ visible: Bool) {
        guard isShelfVisible != visible else { return }
        isShelfVisible = visible
        if !visible {
            cancelAllRequestsAndReleaseCache()
        }
    }

    func invalidate(itemID: UUID) {
        if let request = inFlightRequests.removeValue(forKey: itemID) {
            QLThumbnailGenerator.shared.cancel(request)
        }
        cache.remove(itemID)
        revision &+= 1
    }

    func cancelAllRequestsAndReleaseCache() {
        for request in inFlightRequests.values {
            QLThumbnailGenerator.shared.cancel(request)
        }
        inFlightRequests.removeAll()
        if !cache.isEmpty {
            cache.removeAll()
            revision &+= 1
        }
    }

    /// Returns a cached thumbnail immediately or initiates a lazy `QLThumbnailGenerator` request
    /// (strictly capped at `64 pt`) only when `isShelfVisible == true`.
    func thumbnail(
        for item: DropItem,
        scale: CGFloat = 2.0,
        onLoaded: @escaping @MainActor () -> Void
    ) -> NSImage? {
        guard isShelfVisible, !item.isStale, let fileURL = item.fileURL else {
            return nil
        }

        if let cached = cache.get(item.id) {
            return cached
        }

        guard inFlightRequests[item.id] == nil else {
            return nil
        }

        let targetSize = CGSize(width: Self.maxThumbnailPointSize, height: Self.maxThumbnailPointSize)
        let request = QLThumbnailGenerator.Request(
            fileAt: fileURL,
            size: targetSize,
            scale: max(1.0, min(scale, 3.0)),
            representationTypes: .thumbnail
        )
        inFlightRequests[item.id] = request

        let itemID = item.id
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            let cgImage = representation?.cgImage
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.inFlightRequests.removeValue(forKey: itemID)
                guard self.isShelfVisible else { return }

                let resolvedImage: NSImage
                if let cgImage {
                    let pointSize = NSSize(
                        width: min(Self.maxThumbnailPointSize, CGFloat(cgImage.width) / max(1.0, scale)),
                        height: min(Self.maxThumbnailPointSize, CGFloat(cgImage.height) / max(1.0, scale))
                    )
                    resolvedImage = NSImage(cgImage: cgImage, size: pointSize)
                } else {
                    resolvedImage = Self.fallbackIcon(for: fileURL)
                }

                self.cache.set(resolvedImage, for: itemID)
                self.revision &+= 1
                onLoaded()
            }
        }

        return nil
    }

    private static func fallbackIcon(for fileURL: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: fileURL.path)
        let copy = (icon.copy() as? NSImage) ?? icon
        copy.size = NSSize(width: maxThumbnailPointSize, height: maxThumbnailPointSize)
        return copy
    }
}
