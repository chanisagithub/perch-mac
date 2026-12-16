import AppKit
import CoreGraphics
import SwiftUI
import XCTest
@testable import Perch

final class DropZoneTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_750_000_000)

    private var testRootDir: URL!
    private var tempStorage: DropTempStorage!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-dropzone-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        testRootDir = root
        tempStorage = DropTempStorage(baseDirectoryURL: root.appendingPathComponent("Drops", isDirectory: true))
    }

    override func tearDownWithError() throws {
        tempStorage.cleanupAll()
        if let testRootDir {
            try? FileManager.default.removeItem(at: testRootDir)
        }
        try super.tearDownWithError()
    }

    // MARK: - 1. Item Normalisation (file, folder, promise, URL, text, image)

    func testNormalizesAllSixItemTypesAndPreservesOriginalsWithoutCopyingOrRecursing() throws {
        let fm = FileManager.default
        let sampleFile = testRootDir.appendingPathComponent("report.pdf")
        try Data("pdf-bytes".utf8).write(to: sampleFile)

        let sampleFolder = testRootDir.appendingPathComponent("ProjectFolder", isDirectory: true)
        try fm.createDirectory(at: sampleFolder, withIntermediateDirectories: true)
        // Nested child proves folder normalization does not recurse into folder contents.
        try Data("nested".utf8).write(to: sampleFolder.appendingPathComponent("child.txt"))

        let promiseBatch = try tempStorage.createBatchDirectory()
        let promisedFile = promiseBatch.appendingPathComponent("IMG_0001.HEIC")
        try Data("heic-bytes".utf8).write(to: promisedFile)

        let webURL = URL(string: "https://developer.apple.com/macos")!
        let snippet = "Meet at 5pm\nBring charger"
        let pngBytes = try makeSamplePNGData()

        let normalized = try DropPayloadNormalizer.normalize(
            inputs: [
                .fileURL(sampleFile),
                .fileURL(sampleFolder),
                .promisedFile(url: promisedFile, batchDirectory: promiseBatch),
                .webURL(webURL),
                .text(snippet),
                .imageData(pngBytes, fileExtension: "png"),
            ],
            tempStorage: tempStorage,
            now: baseDate,
            shelfExpiryInterval: 24 * 3600
        )

        XCTAssertEqual(normalized.count, 6, "Folder must stay a single item without recursing into children")

        // File: original URL held by reference, no temp copy.
        XCTAssertEqual(normalized[0].kind, .file)
        XCTAssertEqual(normalized[0].fileURL, sampleFile)
        XCTAssertFalse(normalized[0].isTemporaryCopy)
        XCTAssertNil(normalized[0].tempBatchDirectory)
        XCTAssertEqual(normalized[0].displayName, "report.pdf")

        // Folder: original directory URL held by reference, no copy, no recursion.
        XCTAssertEqual(normalized[1].kind, .folder)
        XCTAssertEqual(normalized[1].fileURL, sampleFolder)
        XCTAssertFalse(normalized[1].isTemporaryCopy)
        XCTAssertNil(normalized[1].tempBatchDirectory)
        XCTAssertEqual(normalized[1].displayName, "ProjectFolder")

        // Promise: temp file URL retained with batch directory.
        XCTAssertEqual(normalized[2].kind, .promise)
        XCTAssertEqual(normalized[2].fileURL, promisedFile)
        XCTAssertTrue(normalized[2].isTemporaryCopy)
        XCTAssertEqual(normalized[2].tempBatchDirectory, promiseBatch)

        // Web URL: preserved without writing a temp file.
        XCTAssertEqual(normalized[3].kind, .webURL)
        XCTAssertEqual(normalized[3].webURL, webURL)
        XCTAssertNil(normalized[3].fileURL)
        XCTAssertFalse(normalized[3].isTemporaryCopy)
        XCTAssertEqual(normalized[3].displayName, "developer.apple.com/macos")

        // Plain text: preserved cleanly with first-line display name.
        XCTAssertEqual(normalized[4].kind, .text)
        XCTAssertEqual(normalized[4].textContent, snippet)
        XCTAssertNil(normalized[4].fileURL)
        XCTAssertFalse(normalized[4].isTemporaryCopy)
        XCTAssertEqual(normalized[4].displayName, "Meet at 5pm")

        // Image data: written into Drops/<uuid>/ temp file.
        XCTAssertEqual(normalized[5].kind, .image)
        XCTAssertTrue(normalized[5].isTemporaryCopy)
        let writtenImageURL = try XCTUnwrap(normalized[5].fileURL)
        let imageBatchDir = try XCTUnwrap(normalized[5].tempBatchDirectory)
        XCTAssertTrue(tempStorage.isStrictlyInsideBase(writtenImageURL))
        XCTAssertTrue(fm.fileExists(atPath: writtenImageURL.path))
        XCTAssertEqual(try Data(contentsOf: writtenImageURL), pngBytes)

        // Clean up temp batches created for this test.
        tempStorage.releaseBatch(promiseBatch)
        tempStorage.releaseBatch(imageBatchDir)
    }

    func testDropExceedingFiftyItemsIsRefusedBeforeWritingTempFiles() throws {
        let pngBytes = try makeSamplePNGData()
        let inputs = (0..<51).map { _ in RawDropInput.imageData(pngBytes, fileExtension: "png") }

        XCTAssertThrowsError(
            try DropPayloadNormalizer.normalize(inputs: inputs, tempStorage: tempStorage, now: baseDate)
        ) { error in
            XCTAssertEqual(error as? DropNormalizationError, .tooManyItems(count: 51, limit: 50))
        }

        // Must have written zero temp folders when refused.
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempStorage.baseDirectoryURL.path))
    }

    // MARK: - 2. Shelf Cap, Expiry, Stale Detection, and LRU Eviction

    func testShelfEnforcesTwentyItemCapAndAutoExpiry() {
        var shelf = ShelfState(expiryInterval: 24 * 3600)

        let firstBatch = (0..<18).map { index in
            DropItem(
                kind: .file,
                displayName: "file-\(index).txt",
                fileURL: URL(fileURLWithPath: "/tmp/file-\(index).txt"),
                addedAt: baseDate,
                expiresAt: baseDate.addingTimeInterval(24 * 3600)
            )
        }
        let firstResult = shelf.add(firstBatch, now: baseDate)
        XCTAssertEqual(firstResult.addedCount, 18)
        XCTAssertTrue(firstResult.evictedItems.isEmpty)
        XCTAssertEqual(shelf.count, 18)

        // Adding 5 more at t+1h caps total at 20 and evicts the 3 oldest items.
        let oneHourLater = baseDate.addingTimeInterval(3600)
        let secondBatch = (18..<23).map { index in
            DropItem(
                kind: .file,
                displayName: "file-\(index).txt",
                fileURL: URL(fileURLWithPath: "/tmp/file-\(index).txt"),
                addedAt: oneHourLater,
                expiresAt: oneHourLater.addingTimeInterval(24 * 3600)
            )
        }
        let secondResult = shelf.add(secondBatch, now: oneHourLater)
        XCTAssertEqual(secondResult.addedCount, 5)
        XCTAssertEqual(shelf.count, ShelfState.maxItems)
        XCTAssertEqual(secondResult.evictedItems.count, 3)

        // At t+24h, the 15 surviving items from firstBatch expire while the 5 newer items remain.
        let at24h = baseDate.addingTimeInterval(24 * 3600)
        let expired = shelf.purgeExpired(now: at24h)
        XCTAssertEqual(expired.count, 15)
        XCTAssertEqual(shelf.count, 5)
        XCTAssertEqual(shelf.earliestExpiry(after: at24h), oneHourLater.addingTimeInterval(24 * 3600))

        // At t+25h, all remaining items expire leaving nil next deadline.
        let at25h = oneHourLater.addingTimeInterval(24 * 3600)
        XCTAssertEqual(shelf.purgeExpired(now: at25h).count, 5)
        XCTAssertTrue(shelf.isEmpty)
        XCTAssertNil(shelf.earliestExpiry(after: at25h))
    }

    func testShelfMarksMissingOriginalFilesStaleWithoutCrashing() {
        var shelf = ShelfState()
        let existingURL = URL(fileURLWithPath: "/tmp/existing.txt")
        let deletedURL = URL(fileURLWithPath: "/tmp/deleted.txt")

        _ = shelf.add([
            DropItem(kind: .file, displayName: "existing.txt", fileURL: existingURL),
            DropItem(kind: .file, displayName: "deleted.txt", fileURL: deletedURL),
            DropItem(kind: .webURL, displayName: "apple.com", webURL: URL(string: "https://apple.com")!),
        ], now: baseDate)

        let changed = shelf.refreshStaleness { url in
            url == existingURL
        }
        XCTAssertTrue(changed)
        XCTAssertFalse(shelf.items.first(where: { $0.fileURL == existingURL })!.isStale)
        XCTAssertTrue(shelf.items.first(where: { $0.fileURL == deletedURL })!.isStale)
        XCTAssertFalse(shelf.items.first(where: { $0.kind == .webURL })!.isStale)
    }

    func testThumbnailLRUCacheEvictsLeastRecentlyUsedAtCapacityTwenty() {
        var cache = ThumbnailLRUCache<Int, String>(capacity: 20)

        for i in 1...20 {
            XCTAssertNil(cache.set("img-\(i)", for: i))
        }
        XCTAssertEqual(cache.count, 20)

        // Touch key 1 so key 2 becomes the least recently used entry.
        XCTAssertEqual(cache.get(1), "img-1")

        let evicted = cache.set("img-21", for: 21)
        XCTAssertEqual(evicted, 2, "LRU cache must evict untouched oldest key 2, keeping recently accessed key 1")
        XCTAssertEqual(cache.count, 20)
        XCTAssertNotNil(cache.get(1))
        XCTAssertNil(cache.get(2))
        XCTAssertEqual(cache.get(21), "img-21")

        cache.removeAll()
        XCTAssertTrue(cache.isEmpty)
    }

    // MARK: - 3. Drop-Zone Hit Testing (Notched, Notchless, Multi-Display)

    func testDropZoneHitTestingAcrossNotchedNotchlessAndMultiDisplayGeometry() {
        let notchedScreen = ScreenDescriptor(
            displayID: 1,
            localizedName: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 664, height: 32),
            auxiliaryTopRightArea: CGRect(x: 848, y: 950, width: 664, height: 32),
            isBuiltIn: true,
            isPrimary: true
        )
        let externalScreen = ScreenDescriptor(
            displayID: 2,
            localizedName: "External Monitor",
            frame: CGRect(x: 1512, y: 200, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 1512, y: 200, width: 1920, height: 1055),
            safeAreaTop: 0,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil,
            isBuiltIn: false,
            isPrimary: false
        )

        let notchedLayout = ScreenGeometryCalculator.computeLayout(for: notchedScreen)
        let notchedActivation = DropZoneGeometry.activationRect(for: notchedLayout)

        // Centered around notch, extends below the notch bezel so activation happens before top-edge dwell.
        XCTAssertEqual(notchedActivation.midX, notchedLayout.anchorCenterX, accuracy: 0.5)
        XCTAssertEqual(notchedActivation.maxY, notchedScreen.frame.maxY, accuracy: 0.5)
        XCTAssertTrue(DropZoneGeometry.containsActivationPoint(CGPoint(x: 756, y: 960), in: notchedLayout))
        XCTAssertTrue(DropZoneGeometry.containsActivationPoint(CGPoint(x: 756, y: 905), in: notchedLayout))
        XCTAssertFalse(DropZoneGeometry.containsActivationPoint(CGPoint(x: 120, y: 960), in: notchedLayout))
        XCTAssertFalse(DropZoneGeometry.containsActivationPoint(CGPoint(x: 756, y: 500), in: notchedLayout))

        // Deactivation rect wraps the expanded drop island with hysteresis margin.
        let notchedDropIsland = DropZoneGeometry.activeDropIslandScreenRect(for: notchedLayout)
        let notchedDeactivation = DropZoneGeometry.deactivationRect(for: notchedLayout)
        XCTAssertTrue(notchedDeactivation.contains(notchedDropIsland))
        XCTAssertFalse(notchedDeactivation.contains(CGPoint(x: 756, y: notchedDropIsland.minY - 40)))

        // Target splitting: left half -> AirDrop, right half -> Shelf, outside -> nil.
        let localBounds = CGRect(x: 0, y: 0, width: 404, height: 184)
        XCTAssertEqual(DropZoneGeometry.target(atLocalPoint: CGPoint(x: 100, y: 80), in: localBounds), .airDrop)
        XCTAssertEqual(DropZoneGeometry.target(atLocalPoint: CGPoint(x: 300, y: 80), in: localBounds), .shelf)
        XCTAssertNil(DropZoneGeometry.target(atLocalPoint: CGPoint(x: -5, y: 80), in: localBounds))

        // Notchless external display offset in multi-display space (x: 1512..3432, y: 200..1280).
        let externalLayout = ScreenGeometryCalculator.computeLayout(for: externalScreen)
        let externalActivation = DropZoneGeometry.activationRect(for: externalLayout)
        XCTAssertEqual(externalActivation.midX, externalScreen.frame.midX, accuracy: 0.5)
        XCTAssertEqual(externalActivation.maxY, externalScreen.frame.maxY, accuracy: 0.5)
        XCTAssertTrue(DropZoneGeometry.containsActivationPoint(CGPoint(x: 2472, y: 1240), in: externalLayout))
        // Points on the built-in display must NOT hit-test the external display's drop zone (and vice versa).
        XCTAssertFalse(DropZoneGeometry.containsActivationPoint(CGPoint(x: 756, y: 960), in: externalLayout))
        XCTAssertFalse(DropZoneGeometry.containsActivationPoint(CGPoint(x: 2472, y: 1240), in: notchedLayout))

        // AirDrop anchor frames stay completely inside each display and cleanly below the top notch / menu bar.
        let notchedAnchor = DropZoneGeometry.airDropAnchorFrame(for: notchedLayout)
        XCTAssertTrue(notchedScreen.frame.contains(notchedAnchor))
        XCTAssertLessThan(notchedAnchor.maxY, notchedScreen.frame.maxY - notchedScreen.safeAreaTop)
        XCTAssertEqual(notchedAnchor.midX, notchedLayout.anchorCenterX, accuracy: 0.5)

        let externalAnchor = DropZoneGeometry.airDropAnchorFrame(for: externalLayout)
        XCTAssertTrue(externalScreen.frame.contains(externalAnchor))
        XCTAssertLessThan(externalAnchor.maxY, externalScreen.frame.maxY - 24)
        XCTAssertEqual(externalAnchor.midX, externalLayout.anchorCenterX, accuracy: 0.5)
    }

    // MARK: - 4. Drag Gesture State Machine (start, enter, exit, cancel, drop)

    func testDragGestureStateMachineReadsPasteboardOnceAndHandlesFullLifecycle() {
        var fsm = DragGestureStateMachine()
        let activation = CGRect(x: 600, y: 890, width: 320, height: 92)
        let deactivation = CGRect(x: 520, y: 760, width: 480, height: 222)
        var probeCount = 0

        // Start drag away from notch -> probes pasteboard ONCE and caches supported.
        let startEffect = fsm.handleGlobalDrag(
            at: CGPoint(x: 200, y: 300),
            triggerMode: .nearNotch,
            activationRect: activation,
            deactivationRect: deactivation
        ) {
            probeCount += 1
            return .supported
        }
        XCTAssertEqual(probeCount, 1)
        XCTAssertEqual(startEffect, .none)
        XCTAssertEqual(fsm.phase, .trackingOutside)

        // Continued drags outside drop zone NEVER re-read the pasteboard.
        _ = fsm.handleGlobalDrag(
            at: CGPoint(x: 400, y: 600),
            triggerMode: .nearNotch,
            activationRect: activation,
            deactivationRect: deactivation
        ) {
            probeCount += 1
            return .supported
        }
        XCTAssertEqual(probeCount, 1)
        XCTAssertFalse(fsm.isDropModeActive)

        // Enter drop zone -> activates drop mode without re-reading pasteboard.
        let enterEffect = fsm.handleGlobalDrag(
            at: CGPoint(x: 756, y: 920),
            triggerMode: .nearNotch,
            activationRect: activation,
            deactivationRect: deactivation
        ) {
            probeCount += 1
            return .supported
        }
        XCTAssertEqual(probeCount, 1)
        XCTAssertEqual(enterEffect.dropModeChanged, true)
        XCTAssertTrue(fsm.isDropModeActive)

        // Window takes over while pointer is over the island; hovering AirDrop triggers haptic.
        let hoverAirDrop = fsm.handleWindowDragEntered(target: .airDrop)
        XCTAssertEqual(hoverAirDrop.hoveredTargetChanged, .some(.airDrop))
        XCTAssertTrue(hoverAirDrop.triggerTargetHaptic)

        // Staying over AirDrop emits no redundant haptic or state churn.
        XCTAssertEqual(fsm.handleWindowDragUpdated(target: .airDrop), .none)

        // Moving to Shelf triggers target haptic and updates highlight.
        let hoverShelf = fsm.handleWindowDragUpdated(target: .shelf)
        XCTAssertEqual(hoverShelf.hoveredTargetChanged, .some(.shelf))
        XCTAssertTrue(hoverShelf.triggerTargetHaptic)

        // Dragging away from window in nearNotch mode exits drop mode and keeps tracking outside.
        let exitEffect = fsm.handleWindowDragExited(triggerMode: .nearNotch)
        XCTAssertEqual(exitEffect.dropModeChanged, false)
        XCTAssertEqual(exitEffect.hoveredTargetChanged, .some(nil))
        XCTAssertEqual(fsm.phase, .trackingOutside)

        // Re-entering and pressing Escape cancels immediately and ignores remainder of gesture until mouse-up.
        _ = fsm.handleWindowDragEntered(target: .airDrop)
        let escEffect = fsm.handleEscape()
        XCTAssertEqual(escEffect.dropModeChanged, false)
        XCTAssertTrue(escEffect.exitImmediately)
        XCTAssertEqual(fsm.phase, .trackingUnsupported)

        // Further drags after Esc stay ignored until mouse-up.
        let postEsc = fsm.handleGlobalDrag(
            at: CGPoint(x: 756, y: 950),
            triggerMode: .nearNotch,
            activationRect: activation,
            deactivationRect: deactivation
        ) {
            probeCount += 1
            return .supported
        }
        XCTAssertEqual(postEsc, .none)
        XCTAssertEqual(probeCount, 1)

        // Mouse-up resets cleanly to idle for the next gesture.
        XCTAssertEqual(fsm.handleGlobalMouseUp(), .none)
        XCTAssertEqual(fsm.phase, .idle)

        // "As soon as a file drag starts" expands immediately even far from the notch, then closes on drop.
        let immediateStart = fsm.handleGlobalDrag(
            at: CGPoint(x: 100, y: 100),
            triggerMode: .onDragStart,
            activationRect: activation,
            deactivationRect: deactivation
        ) {
            probeCount += 1
            return .supported
        }
        XCTAssertEqual(probeCount, 2)
        XCTAssertEqual(immediateStart.dropModeChanged, true)
        XCTAssertTrue(fsm.isDropModeActive)

        // Exiting the window in `.onDragStart` clears target hover without collapsing until drop or mouse-up.
        _ = fsm.handleWindowDragEntered(target: .airDrop)
        let exitImmediate = fsm.handleWindowDragExited(triggerMode: .onDragStart)
        XCTAssertNil(exitImmediate.dropModeChanged)
        XCTAssertEqual(exitImmediate.hoveredTargetChanged, .some(nil))
        XCTAssertTrue(fsm.isDropModeActive)

        // Accepting the drop exits immediately and resets to idle.
        let dropEffect = fsm.handleDropAccepted()
        XCTAssertEqual(dropEffect.dropModeChanged, false)
        XCTAssertTrue(dropEffect.exitImmediately)
        XCTAssertEqual(fsm.phase, .idle)
    }

    func testDragGestureIgnoresUnsupportedDragsForRestOfGesture() {
        var fsm = DragGestureStateMachine()
        let rect = CGRect(x: 600, y: 890, width: 320, height: 92)
        var probes = 0

        for step in 0..<20 {
            let effect = fsm.handleGlobalDrag(
                at: CGPoint(x: 700 + CGFloat(step), y: 920),
                triggerMode: .onDragStart,
                activationRect: rect,
                deactivationRect: rect
            ) {
                probes += 1
                return .unsupported
            }
            XCTAssertEqual(effect, .none)
        }
        XCTAssertEqual(probes, 1, "Unsupported drag must probe pasteboard once and ignore the rest of the gesture")
        XCTAssertFalse(fsm.isDropModeActive)
    }

    // MARK: - 5. Temp-File Cleanup & Orphan Sweeping

    func testTempStorageRefCountingCleanupAndOrphanSweep() throws {
        let fm = FileManager.default

        // Simulate an orphaned folder from a prior crashed launch.
        let orphanDir = try tempStorage.createBatchDirectory()
        let orphanFile = orphanDir.appendingPathComponent("stale.png")
        try Data([1, 2, 3]).write(to: orphanFile)
        XCTAssertTrue(fm.fileExists(atPath: orphanDir.path))

        // Active retained folder must survive launch sweep while orphan is removed.
        let activeDir = try tempStorage.createBatchDirectory()
        tempStorage.retainBatch(activeDir)
        let textFile = try tempStorage.writeTextFile("hello", in: activeDir, index: 0)
        XCTAssertTrue(fm.fileExists(atPath: textFile.path))

        let swept = tempStorage.sweepOrphanedDirectories()
        XCTAssertEqual(swept, 1)
        XCTAssertFalse(fm.fileExists(atPath: orphanDir.path))
        XCTAssertTrue(fm.fileExists(atPath: activeDir.path))

        // Shared ownership (e.g. Shelf + in-flight AirDrop) only deletes once both release.
        tempStorage.retainBatch(activeDir)
        tempStorage.releaseBatch(activeDir)
        XCTAssertTrue(fm.fileExists(atPath: activeDir.path), "Batch must remain while second owner holds it")

        tempStorage.releaseBatch(activeDir)
        XCTAssertFalse(fm.fileExists(atPath: activeDir.path), "Batch must be deleted immediately once last owner releases")

        // Guardrail: must never delete a directory outside `baseDirectoryURL`.
        let outsideDir = testRootDir.appendingPathComponent("UserFiles", isDirectory: true)
        try fm.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        tempStorage.releaseBatch(outsideDir)
        XCTAssertTrue(fm.fileExists(atPath: outsideDir.path))
    }

    // MARK: - 6. Mapping Delegate Callbacks to Truthful UI States

    func testAirDropDelegateCallbacksMapTruthfullyToUIOutcomes() {
        // willShare opens picker — must not claim "Sent".
        XCTAssertEqual(AirDropResultMapper.map(.willShare), .none)

        // didShare is the ONLY callback that maps to "Sent".
        XCTAssertEqual(AirDropResultMapper.map(.didShare(itemCount: 3)), .sent(itemCount: 3))

        // User closing AirDrop panel without picking anyone -> show nothing, not an error.
        let cocoaCancel = NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        XCTAssertTrue(AirDropResultMapper.isUserCancellation(cocoaCancel))
        XCTAssertEqual(
            AirDropResultMapper.map(.didFail(isCancelled: AirDropResultMapper.isUserCancellation(cocoaCancel), errorDescription: "Cancelled")),
            .none
        )

        let carbonCancel = NSError(domain: NSOSStatusErrorDomain, code: -128)
        XCTAssertTrue(AirDropResultMapper.isUserCancellation(carbonCancel))
        XCTAssertTrue(AirDropResultMapper.isUserCancellation(CancellationError()))

        // Nested underlying user cancellation is also detected.
        let wrappedCancel = NSError(
            domain: "com.apple.Sharing",
            code: 99,
            userInfo: [NSUnderlyingErrorKey: cocoaCancel]
        )
        XCTAssertTrue(AirDropResultMapper.isUserCancellation(wrappedCancel))

        // Real error maps to truthful error outcome.
        let realError = NSError(
            domain: "com.apple.Sharing",
            code: 500,
            userInfo: [NSLocalizedDescriptionKey: "Transfer timed out"]
        )
        XCTAssertFalse(AirDropResultMapper.isUserCancellation(realError))
        XCTAssertEqual(
            AirDropResultMapper.map(.didFail(isCancelled: false, errorDescription: realError.localizedDescription)),
            .error(title: "AirDrop failed", detail: "Transfer timed out")
        )

        // Unavailable maps to the exact guidance message.
        XCTAssertEqual(
            AirDropResultMapper.map(.unavailable),
            .unavailable(message: "AirDrop unavailable (check Wi-Fi, Bluetooth and AirDrop settings)")
        )
    }

    // MARK: - 7. Click-Through & Dragged-Type Restoration

    @MainActor
    func testPassthroughContainerRegistersDraggedTypesOnlyInDropModeAndRestoresClickThrough() {
        let panel = IslandWindow(contentRect: NSRect(x: 0, y: 0, width: 450, height: 220))
        let container = PassthroughContainerView(rootView: Color.clear, frame: NSRect(x: 0, y: 0, width: 450, height: 220))
        panel.contentView = container

        // Idle compact: click-through enabled and dragged types unregistered.
        container.updateInteractiveArea(interactiveRect: .zero, trackingRect: .zero, isSuppressed: true, isDropMode: false)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertFalse(container.isDropDestinationRegistered)

        // Drop mode active: click-through disabled and dragged types registered.
        let dropRect = CGRect(x: 23, y: 36, width: 404, height: 184)
        container.updateInteractiveArea(interactiveRect: dropRect, trackingRect: .zero, isSuppressed: false, isDropMode: true)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertTrue(container.isDropDestinationRegistered)

        // Exit drop mode back to compact: click-through immediately restored and dragged types unregistered.
        container.updateInteractiveArea(interactiveRect: .zero, trackingRect: .zero, isSuppressed: true, isDropMode: false)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertFalse(container.isDropDestinationRegistered)
    }

    // MARK: - Helpers

    private func makeSamplePNGData() throws -> Data {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 8,
                pixelsHigh: 8,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}
