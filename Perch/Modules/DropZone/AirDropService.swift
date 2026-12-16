import AppKit
import Foundation
import OSLog

/// Wraps `NSSharingService(named: .sendViaAirDrop)` with full `NSSharingServiceDelegate` support,
/// accessory-app activation management, truthful status reporting, and reference-counted temp cleanup.
@MainActor
final class AirDropService: NSObject, NSSharingServiceDelegate {
    private struct ActiveSession {
        let itemCount: Int
        let transferTempBatches: [URL]
        let sourceFrame: NSRect
        let anchorWindow: NSWindow?
        let previousFrontmostApp: NSRunningApplication?
        let completion: @MainActor (AirDropUIOutcome) -> Void
    }

    private let tempStorage: DropTempStorage
    private var activeService: NSSharingService?
    private var activeSession: ActiveSession?

    /// Exposes whether the current app had to be activated to present the system AirDrop sheet cleanly.
    private(set) var lastSendActivatedApp: Bool = false

    init(tempStorage: DropTempStorage) {
        self.tempStorage = tempStorage
        super.init()
    }

    /// Prepares normalized `DropItem`s and invokes Apple's native AirDrop share service on the main thread.
    /// - Parameters:
    ///   - items: Normalized items (original file/folder URLs are passed directly without copying or recursing).
    ///   - sourceFrame: Screen-coordinate frame inside the island where the AirDrop sheet transition originates.
    ///   - sourceWindow: Anchor window (the island panel when visible).
    ///   - previousFrontmostApp: Optional app captured prior to an open panel or menu interaction.
    ///   - completion: Called once with a truthful `AirDropUIOutcome` after `didShare`, failure, cancel, or unavailability.
    func send(
        items: [DropItem],
        sourceFrame: NSRect,
        anchorFrame: NSRect?,
        previousFrontmostApp: NSRunningApplication? = nil,
        completion: @escaping @MainActor (AirDropUIOutcome) -> Void
    ) {
        // Release any leftover session cleanly before starting a new transfer.
        if activeSession != nil {
            cleanupActiveSession(restorePreviousApp: false)
        }

        let fm = FileManager.default
        var sharingItems: [Any] = []
        sharingItems.reserveCapacity(items.count)

        var retainedBatches: [URL] = []
        var retainedBatchSet: Set<URL> = []
        var textBatchDirectory: URL?
        var textFileIndex = 0
        var staleSkippedCount = 0

        func retainOnce(_ dir: URL) {
            let std = dir.standardizedFileURL
            if retainedBatchSet.insert(std).inserted {
                tempStorage.retainBatch(std)
                retainedBatches.append(std)
            }
        }

        for item in items {
            switch item.kind {
            case .file, .folder, .promise, .image:
                guard let url = item.fileURL else { continue }
                guard fm.fileExists(atPath: url.path) else {
                    staleSkippedCount += 1
                    continue
                }
                sharingItems.append(url)
                if item.isTemporaryCopy, let batchDir = item.tempBatchDirectory {
                    retainOnce(batchDir)
                }

            case .webURL:
                if let url = item.webURL {
                    sharingItems.append(url)
                }

            case .text:
                guard let text = item.textContent,
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }
                // On macOS 27, `NSSharingService(named: .sendViaAirDrop).canPerform(withItems:)`
                // returns false for standalone `String` payloads. Writing a transient UTF-8 `.txt`
                // file allows AirDrop to transfer text snippets reliably, and the temp file is
                // deleted immediately on didShare, failure, or cancel.
                do {
                    let dir: URL
                    if let existing = textBatchDirectory {
                        dir = existing
                    } else {
                        let created = try tempStorage.createBatchDirectory()
                        textBatchDirectory = created
                        retainOnce(created)
                        dir = created
                    }
                    let txtURL = try tempStorage.writeTextFile(text, in: dir, index: textFileIndex)
                    textFileIndex += 1
                    sharingItems.append(txtURL)
                } catch {
                    PerchLog.dropZone.error("Failed to stage text item for AirDrop")
                }
            }
        }

        guard !sharingItems.isEmpty else {
            for batch in retainedBatches {
                tempStorage.releaseBatch(batch)
            }
            let detail = staleSkippedCount > 0
                ? "Original file was moved or deleted"
                : "Nothing supported to send"
            completion(.error(title: "Item unavailable", detail: detail))
            return
        }

        guard let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: sharingItems) else {
            for batch in retainedBatches {
                tempStorage.releaseBatch(batch)
            }
            PerchLog.dropZone.info("AirDrop unavailable for \(sharingItems.count, privacy: .public) item(s)")
            completion(AirDropResultMapper.map(.unavailable))
            return
        }

        let capturedFrontmost: NSRunningApplication?
        if let provided = previousFrontmostApp,
           provided.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            capturedFrontmost = provided
        } else if let currentFront = NSWorkspace.shared.frontmostApplication,
                  currentFront.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            capturedFrontmost = currentFront
        } else {
            capturedFrontmost = nil
        }

        let anchorWindow = makeTransientAnchorWindow(frame: anchorFrame)

        service.delegate = self
        activeService = service
        activeSession = ActiveSession(
            itemCount: sharingItems.count,
            transferTempBatches: retainedBatches,
            sourceFrame: normalizedSourceFrame(sourceFrame),
            anchorWindow: anchorWindow,
            previousFrontmostApp: capturedFrontmost,
            completion: completion
        )

        // Perch is an LSUIElement accessory app with a non-activating panel. Activating the app
        // right before `perform(withItems:)` guarantees frontmost keyboard/click focus on the
        // AirDrop picker, and anchoring to a transient below-notch `.floating` window prevents
        // top-bezel clipping while keeping the picker above all normal app windows.
        lastSendActivatedApp = true
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate()

        PerchLog.dropZone.info("Invoking AirDrop for \(sharingItems.count, privacy: .public) item(s)")
        service.perform(withItems: sharingItems)
    }

    func cancelPending() {
        cleanupActiveSession(restorePreviousApp: false)
    }

    // MARK: - NSSharingServiceDelegate

    func sharingService(_ sharingService: NSSharingService, willShareItems items: [Any]) {
        guard sharingService === activeService else { return }
        _ = AirDropResultMapper.map(.willShare)
        PerchLog.dropZone.info("AirDrop picker presenting for \(items.count, privacy: .public) item(s)")
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        guard sharingService === activeService, let session = activeSession else { return }
        let count = max(items.count, session.itemCount)
        PerchLog.dropZone.info("AirDrop didShare callback fired for \(count, privacy: .public) item(s)")
        cleanupActiveSession(restorePreviousApp: true)
        session.completion(AirDropResultMapper.map(.didShare(itemCount: count)))
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        guard sharingService === activeService, let session = activeSession else { return }
        let nsError = error as NSError
        let cancelled = AirDropResultMapper.isUserCancellation(error)
        PerchLog.dropZone.info(
            "AirDrop didFail callback: cancelled=\(cancelled, privacy: .public), domain=\(nsError.domain, privacy: .public), code=\(nsError.code, privacy: .public)"
        )
        cleanupActiveSession(restorePreviousApp: true)
        let outcome = AirDropResultMapper.map(
            .didFail(isCancelled: cancelled, errorDescription: nsError.localizedDescription)
        )
        session.completion(outcome)
    }

    func sharingService(_ sharingService: NSSharingService, sourceFrameOnScreenForShareItem item: Any) -> NSRect {
        guard sharingService === activeService, let session = activeSession else {
            return fallbackScreenFrame()
        }
        return session.sourceFrame
    }

    func sharingService(
        _ sharingService: NSSharingService,
        transitionImageForShareItem item: Any,
        contentRect: UnsafeMutablePointer<NSRect>
    ) -> NSImage? {
        let image = transitionImage(for: item)
        contentRect.pointee = NSRect(origin: .zero, size: image.size)
        return image
    }

    func sharingService(
        _ sharingService: NSSharingService,
        sourceWindowForShareItems items: [Any],
        sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>
    ) -> NSWindow? {
        sharingContentScope.pointee = .item
        guard sharingService === activeService, let session = activeSession else {
            return nil
        }
        return session.anchorWindow
    }

    // MARK: - Helpers

    private func makeTransientAnchorWindow(frame: NSRect?) -> NSWindow? {
        let resolvedFrame: NSRect
        if let frame, frame.width >= 200, frame.height >= 200 {
            resolvedFrame = frame
        } else if let screen = NSScreen.main ?? NSScreen.screens.first {
            let width: CGFloat = 440
            let height: CGFloat = 300
            let topInset = max(screen.safeAreaInsets.top, 32) + 18
            resolvedFrame = NSRect(
                x: screen.frame.midX - (width / 2.0),
                y: screen.frame.maxY - topInset - height,
                width: width,
                height: height
            )
        } else {
            return nil
        }

        let window = NSWindow(
            contentRect: resolvedFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.orderFrontRegardless()
        return window
    }

    private func cleanupActiveSession(restorePreviousApp: Bool) {
        let session = activeSession
        activeSession = nil
        activeService?.delegate = nil
        activeService = nil

        if let anchor = session?.anchorWindow {
            anchor.orderOut(nil)
            anchor.close()
        }

        if let batches = session?.transferTempBatches {
            for batch in batches {
                tempStorage.releaseBatch(batch)
            }
        }

        if restorePreviousApp,
           let previousApp = session?.previousFrontmostApp,
           !previousApp.isTerminated,
           NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            previousApp.activate()
        }
    }

    private func normalizedSourceFrame(_ rect: NSRect) -> NSRect {
        if rect.width >= 10 && rect.height >= 10 {
            return rect
        }
        return fallbackScreenFrame()
    }

    private func fallbackScreenFrame() -> NSRect {
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            return NSRect(
                x: screen.frame.midX - 48,
                y: screen.frame.maxY - 96,
                width: 96,
                height: 64
            )
        }
        return NSRect(x: 400, y: 600, width: 96, height: 64)
    }

    private func transitionImage(for item: Any) -> NSImage {
        let targetSize = NSSize(width: 64, height: 64)
        if let url = item as? URL {
            if url.isFileURL {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                let copy = (icon.copy() as? NSImage) ?? icon
                copy.size = targetSize
                return copy
            }
            if let symbol = NSImage(systemSymbolName: "globe", accessibilityDescription: "Web link") {
                return symbolImage(symbol, size: targetSize)
            }
        }
        if let image = item as? NSImage {
            let copy = (image.copy() as? NSImage) ?? image
            copy.size = targetSize
            return copy
        }
        let fallback = NSImage(systemSymbolName: "doc.fill", accessibilityDescription: "Item")
            ?? NSImage(size: targetSize)
        return symbolImage(fallback, size: targetSize)
    }

    private func symbolImage(_ symbol: NSImage, size: NSSize) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
        let configured = symbol.withSymbolConfiguration(config) ?? symbol
        let rendered = NSImage(size: size)
        rendered.lockFocus()
        let drawSize = configured.size
        let origin = NSPoint(
            x: (size.width - drawSize.width) / 2.0,
            y: (size.height - drawSize.height) / 2.0
        )
        configured.draw(in: NSRect(origin: origin, size: drawSize))
        rendered.unlockFocus()
        return rendered
    }
}

/// Shared non-drag file picker (`Send via AirDrop…`) and feedback event mapper,
/// reused by both `DropZoneModule` and `AppCoordinator`'s accessibility fallback when the drag monitor is off.
@MainActor
enum AirDropFilePicker {
    struct Selection {
        let items: [DropItem]
        let previousFrontmostApp: NSRunningApplication?
    }

    enum PickerResult {
        case cancelled
        case selected(Selection)
        case failed(IslandEvent)
    }

    static func present(
        tempStorage: DropTempStorage,
        shelfExpiryInterval: TimeInterval = 24 * 3600
    ) -> PickerResult {
        let previousFrontmost = NSWorkspace.shared.frontmostApplication
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate()

        let panel = NSOpenPanel()
        panel.title = "Send via AirDrop"
        panel.prompt = "Send via AirDrop"
        panel.message = "Choose up to \(DropPayloadNormalizer.maxDropItems) files or folders to send via AirDrop."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = false

        guard panel.runModal() == .OK else {
            if let previousFrontmost,
               previousFrontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier,
               !previousFrontmost.isTerminated {
                previousFrontmost.activate()
            }
            return .cancelled
        }

        let urls = panel.urls
        guard !urls.isEmpty else { return .cancelled }

        if urls.count > DropPayloadNormalizer.maxDropItems {
            return .failed(feedbackEvent(
                title: "Too many items (limit \(DropPayloadNormalizer.maxDropItems))",
                detail: "Selected \(urls.count) items",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.5
            ))
        }

        do {
            let items = try DropPayloadNormalizer.normalize(
                inputs: urls.map { .fileURL($0) },
                tempStorage: tempStorage,
                now: Date(),
                shelfExpiryInterval: shelfExpiryInterval
            )
            return .selected(Selection(items: items, previousFrontmostApp: previousFrontmost))
        } catch let error as DropNormalizationError {
            return .failed(feedbackEvent(
                title: error.userMessage,
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            ))
        } catch {
            return .failed(feedbackEvent(
                title: "Couldn't read selection",
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            ))
        }
    }

    static func feedbackEvent(for outcome: AirDropUIOutcome) -> IslandEvent? {
        switch outcome {
        case .none:
            return nil
        case let .sent(itemCount):
            let detail = itemCount > 1 ? "\(itemCount) items via AirDrop" : "Via AirDrop"
            return feedbackEvent(
                title: "Sent",
                detail: detail,
                symbolName: "checkmark.circle.fill",
                isError: false,
                duration: 2.5
            )
        case let .unavailable(message):
            return feedbackEvent(
                title: "AirDrop unavailable",
                detail: message,
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 4.5
            )
        case let .error(title, detail):
            return feedbackEvent(
                title: title,
                detail: detail,
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.5
            )
        }
    }

    static func feedbackEvent(
        title: String,
        detail: String,
        symbolName: String,
        isError: Bool,
        duration: TimeInterval
    ) -> IslandEvent {
        let now = Date()
        return IslandEvent(
            id: DropZoneModule.feedbackEventID,
            moduleID: DropZoneModule.moduleID,
            priority: .userAction,
            kind: .dropNotice(title: title, detail: detail, symbolName: symbolName, isError: isError),
            prefersPeek: true,
            peekDuration: duration,
            expiresAt: now.addingTimeInterval(duration),
            timestamp: now
        )
    }
}
