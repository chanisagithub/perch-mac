import AppKit
import Foundation
import UniformTypeIdentifiers

/// Errors raised during drop validation and item normalisation.
enum DropNormalizationError: Error, Equatable, Sendable {
    case tooManyItems(count: Int, limit: Int)
    case emptyPayload
    case tempWriteFailed

    var userMessage: String {
        switch self {
        case let .tooManyItems(_, limit):
            return "Too many items (limit \(limit))"
        case .emptyPayload:
            return "Nothing supported to drop"
        case .tempWriteFailed:
            return "Could not prepare dropped item"
        }
    }
}

/// Pure representation of extracted raw drag inputs for deterministic unit testing and normalization.
enum RawDropInput: Equatable, Sendable {
    case fileURL(URL)
    case promisedFile(url: URL, batchDirectory: URL)
    case webURL(URL)
    case text(String)
    case imageData(Data, fileExtension: String)
}

/// Output of synchronous inspection of an `NSPasteboard` during `performDragOperation`.
struct ExtractedPasteboardDrop {
    let synchronousInputs: [RawDropInput]
    let promiseReceivers: [NSFilePromiseReceiver]
    let totalEstimatedCount: Int
}

/// Normalises pasteboard items into `DropItem` values and enforces the 50-item drop cap.
enum DropPayloadNormalizer {
    static let maxDropItems = 50

    private static let jpegType = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
    private static let heicType = NSPasteboard.PasteboardType(UTType.heic.identifier)
    private static let gifType = NSPasteboard.PasteboardType(UTType.gif.identifier)
    private static let webpType = NSPasteboard.PasteboardType(UTType.webP.identifier)

    private static let imagePasteboardTypes: [NSPasteboard.PasteboardType] = [
        .png,
        jpegType,
        heicType,
        .tiff,
        gifType,
        webpType,
    ]

    /// Precomputed list checked once on the first drag event of a gesture (zero allocations per drag event).
    static let supportedPasteboardTypes: [NSPasteboard.PasteboardType] = {
        var types: [NSPasteboard.PasteboardType] = [.fileURL]
        types.append(contentsOf: NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        types.append(contentsOf: imagePasteboardTypes)
        types.append(.URL)
        types.append(.string)
        return types
    }()

    /// Dragged types registered on the `NSDraggingDestination` view strictly while `.dropMode` is active.
    static let acceptedDraggedTypes: [NSPasteboard.PasteboardType] = supportedPasteboardTypes

    /// Single constant-time pasteboard capability check performed at most once per drag gesture.
    static func pasteboardHasSupportedTypes(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: supportedPasteboardTypes) != nil
    }

    /// Extracts file URLs, `NSFilePromiseReceiver`s, web URLs, text, and raw image data from an `NSPasteboard`.
    /// Enforces the 50-item cap before any promise reception or temp file write starts.
    @MainActor
    static func extractFromPasteboard(_ pasteboard: NSPasteboard) throws -> ExtractedPasteboardDrop {
        var synchronousInputs: [RawDropInput] = []
        var promiseReceivers: [NSFilePromiseReceiver] = []

        // 1. Real file & folder URLs (Finder, Desktop, Xcode, etc.) — hold URL, copy nothing.
        if let fileURLs = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !fileURLs.isEmpty {
            if fileURLs.count > maxDropItems {
                throw DropNormalizationError.tooManyItems(count: fileURLs.count, limit: maxDropItems)
            }
            synchronousInputs = fileURLs.map { .fileURL($0) }
            return ExtractedPasteboardDrop(
                synchronousInputs: synchronousInputs,
                promiseReceivers: [],
                totalEstimatedCount: synchronousInputs.count
            )
        }

        // 2. File promises (Photos, Mail, Safari) — received asynchronously into a temp folder.
        if let receivers = pasteboard.readObjects(
            forClasses: [NSFilePromiseReceiver.self],
            options: nil
        ) as? [NSFilePromiseReceiver], !receivers.isEmpty {
            let estimatedPromiseCount = receivers.reduce(0) { partial, receiver in
                partial + max(1, receiver.fileTypes.count)
            }
            let effectiveCount = max(receivers.count, estimatedPromiseCount)
            if effectiveCount > maxDropItems {
                throw DropNormalizationError.tooManyItems(count: effectiveCount, limit: maxDropItems)
            }
            promiseReceivers = receivers
            return ExtractedPasteboardDrop(
                synchronousInputs: [],
                promiseReceivers: promiseReceivers,
                totalEstimatedCount: receivers.count
            )
        }

        // 3. Per-item inspection for raw image data, web URLs, and plain text.
        let items = pasteboard.pasteboardItems ?? []
        if items.count > maxDropItems {
            throw DropNormalizationError.tooManyItems(count: items.count, limit: maxDropItems)
        }

        for item in items {
            if let (data, ext) = extractImageData(from: item) {
                synchronousInputs.append(.imageData(data, fileExtension: ext))
                continue
            }

            if let urlString = item.string(forType: .URL),
               let webURL = parsedWebURL(from: urlString) {
                synchronousInputs.append(.webURL(webURL))
                continue
            }

            if let rawText = item.string(forType: .string) {
                let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                if let webURL = parsedStandaloneWebURL(from: trimmed) {
                    synchronousInputs.append(.webURL(webURL))
                } else {
                    synchronousInputs.append(.text(rawText))
                }
            }
        }

        guard !synchronousInputs.isEmpty else {
            throw DropNormalizationError.emptyPayload
        }

        if synchronousInputs.count > maxDropItems {
            throw DropNormalizationError.tooManyItems(count: synchronousInputs.count, limit: maxDropItems)
        }

        return ExtractedPasteboardDrop(
            synchronousInputs: synchronousInputs,
            promiseReceivers: [],
            totalEstimatedCount: synchronousInputs.count
        )
    }

    /// Normalizes pure `RawDropInput` entries into `DropItem` values.
    /// - Files and folders hold their original URLs without copying or recursing.
    /// - Raw image data is written into a temp file under `tempStorage`.
    /// - Throws `.tooManyItems` before touching disk when `inputs.count > maxDropItems`.
    static func normalize(
        inputs: [RawDropInput],
        tempStorage: DropTempStorage,
        now: Date = Date(),
        shelfExpiryInterval: TimeInterval = 24 * 3600,
        directoryClassifier: ((URL) -> Bool)? = nil
    ) throws -> [DropItem] {
        guard !inputs.isEmpty else {
            throw DropNormalizationError.emptyPayload
        }
        if inputs.count > maxDropItems {
            throw DropNormalizationError.tooManyItems(count: inputs.count, limit: maxDropItems)
        }

        let expiresAt = now.addingTimeInterval(shelfExpiryInterval)
        var imageBatchDirectory: URL?
        var imageWriteIndex = 0
        var results: [DropItem] = []
        results.reserveCapacity(inputs.count)

        do {
            for input in inputs {
                switch input {
                case let .fileURL(url):
                    guard url.isFileURL else { continue }
                    let isFolder = directoryClassifier?(url) ?? isNonPackageDirectory(url)
                    let name = displayName(forFileURL: url)
                    results.append(DropItem(
                        kind: isFolder ? .folder : .file,
                        displayName: name,
                        fileURL: url,
                        isTemporaryCopy: false,
                        tempBatchDirectory: nil,
                        addedAt: now,
                        expiresAt: expiresAt
                    ))

                case let .promisedFile(url, batchDirectory):
                    guard url.isFileURL else { continue }
                    results.append(DropItem(
                        kind: .promise,
                        displayName: displayName(forFileURL: url),
                        fileURL: url,
                        isTemporaryCopy: true,
                        tempBatchDirectory: batchDirectory,
                        addedAt: now,
                        expiresAt: expiresAt
                    ))

                case let .webURL(url):
                    guard !url.isFileURL else { continue }
                    results.append(DropItem(
                        kind: .webURL,
                        displayName: displayName(forWebURL: url),
                        webURL: url,
                        isTemporaryCopy: false,
                        tempBatchDirectory: nil,
                        addedAt: now,
                        expiresAt: expiresAt
                    ))

                case let .text(rawText):
                    let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    results.append(DropItem(
                        kind: .text,
                        displayName: displayName(forText: trimmed),
                        textContent: rawText,
                        isTemporaryCopy: false,
                        tempBatchDirectory: nil,
                        addedAt: now,
                        expiresAt: expiresAt
                    ))

                case let .imageData(data, fileExtension):
                    guard !data.isEmpty else { continue }
                    let batchDir: URL
                    if let existing = imageBatchDirectory {
                        batchDir = existing
                    } else {
                        let created = try tempStorage.createBatchDirectory()
                        imageBatchDirectory = created
                        batchDir = created
                    }

                    let (encodedData, finalExt) = normalizeImageBytes(data, originalExtension: fileExtension)
                    let fileURL = try tempStorage.writeImageData(
                        encodedData,
                        fileExtension: finalExt,
                        in: batchDir,
                        index: imageWriteIndex
                    )
                    imageWriteIndex += 1
                    results.append(DropItem(
                        kind: .image,
                        displayName: fileURL.lastPathComponent,
                        fileURL: fileURL,
                        isTemporaryCopy: true,
                        tempBatchDirectory: batchDir,
                        addedAt: now,
                        expiresAt: expiresAt
                    ))
                }
            }
        } catch {
            if let imageBatchDirectory {
                tempStorage.releaseBatch(imageBatchDirectory)
            }
            if let normError = error as? DropNormalizationError {
                throw normError
            }
            throw DropNormalizationError.tempWriteFailed
        }

        guard !results.isEmpty else {
            if let imageBatchDirectory {
                tempStorage.releaseBatch(imageBatchDirectory)
            }
            throw DropNormalizationError.emptyPayload
        }

        return results
    }

    // MARK: - Helpers

    static func isNonPackageDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else {
            return false
        }
        return (values.isDirectory == true) && (values.isPackage != true)
    }

    static func displayName(forFileURL url: URL) -> String {
        let name = url.lastPathComponent
        return name.isEmpty ? url.path : name
    }

    static func displayName(forWebURL url: URL) -> String {
        if let host = url.host(), !host.isEmpty {
            let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            let path = url.path
            if !path.isEmpty && path != "/" {
                let compactPath = path.count > 28 ? String(path.prefix(28)) + "…" : path
                return cleanHost + compactPath
            }
            return cleanHost
        }
        return url.absoluteString
    }

    static func displayName(forText text: String) -> String {
        let firstLine = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? "Text snippet"
        if firstLine.count <= 48 {
            return firstLine
        }
        return String(firstLine.prefix(47)) + "…"
    }

    static func parsedWebURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host(),
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private static func parsedStandaloneWebURL(from trimmed: String) -> URL? {
        guard !trimmed.contains(where: \.isWhitespace) else { return nil }
        return parsedWebURL(from: trimmed)
    }

    private static func extractImageData(from item: NSPasteboardItem) -> (Data, String)? {
        let preferredOrder: [(NSPasteboard.PasteboardType, String)] = [
            (.png, "png"),
            (jpegType, "jpg"),
            (heicType, "heic"),
            (gifType, "gif"),
            (webpType, "webp"),
            (.tiff, "tiff"),
        ]
        for (type, ext) in preferredOrder {
            if let data = item.data(forType: type), !data.isEmpty {
                return (data, ext)
            }
        }
        return nil
    }

    /// Converts TIFF pasteboard payloads into compact PNG files for AirDrop compatibility,
    /// while preserving PNG, JPEG, HEIC, GIF, and WebP bytes untouched.
    private static func normalizeImageBytes(_ data: Data, originalExtension: String) -> (Data, String) {
        let ext = originalExtension.lowercased()
        if ext == "tiff" || ext == "tif" {
            if let rep = NSBitmapImageRep(data: data),
               let pngData = rep.representation(using: .png, properties: [:]) {
                return (pngData, "png")
            }
        }
        return (data, ext.isEmpty ? "png" : ext)
    }
}
