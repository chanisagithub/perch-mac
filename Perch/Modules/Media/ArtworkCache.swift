import CoreGraphics
import Foundation
import ImageIO

/// Downscales album artwork directly to display size via ImageIO (avoiding full-size intermediate bitmaps)
/// and caches strictly the current and previous images only.
final class ArtworkCache {
    private struct Entry {
        let key: String
        let image: CGImage
    }

    private let maxPixelSize: Int
    private var current: Entry?
    private var previous: Entry?

    init(maxPixelSize: Int = 128) {
        self.maxPixelSize = max(32, maxPixelSize)
    }

    var cachedKeys: [String] {
        [current?.key, previous?.key].compactMap { $0 }
    }

    func image(forKey key: String) -> CGImage? {
        if current?.key == key {
            return current?.image
        }
        if let prev = previous, prev.key == key {
            // Promote previous back to current when skipping back to the prior track.
            previous = current
            current = prev
            return prev.image
        }
        return nil
    }

    func store(_ image: CGImage, forKey key: String) {
        if current?.key == key {
            current = Entry(key: key, image: image)
            return
        }
        previous = current
        current = Entry(key: key, image: image)
    }

    func clear() {
        current = nil
        previous = nil
    }

    /// Decodes base64 image data and downscales directly to `maxPixelSize` on the caller's background queue.
    func decodeAndCache(base64: String, forKey key: String) -> CGImage? {
        if let existing = image(forKey: key) {
            return existing
        }
        guard let rawData = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
              let downscaled = Self.downscaleImageData(rawData, maxPixelSize: maxPixelSize) else {
            return nil
        }
        store(downscaled, forKey: key)
        return downscaled
    }

    static func downscaleImageData(_ data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
