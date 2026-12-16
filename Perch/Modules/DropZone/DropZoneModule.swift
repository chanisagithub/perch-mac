import AppKit
import ApplicationServices
import Foundation
import OSLog

/// Event-driven AirDrop & Shelf drop-zone module conforming to `IslandModule`.
///
/// Design & performance invariants:
/// - Global mouse monitor (`.leftMouseDragged` / `.leftMouseUp`) is registered strictly while enabled
///   and requires zero Accessibility permission.
/// - Zero repeating timers; shelf expiry uses a single one-shot `DispatchWorkItem` at the earliest deadline.
/// - Hot drag handler performs zero allocations, zero logging, and zero pasteboard reads after the initial check.
/// - Never logs file names or contents — counts only.
/// - Zero connection to `CodingAgentsModule` and zero auto-send paths.
@MainActor
final class DropZoneModule: IslandModule {
    static let moduleID = "dropZone"
    static let preparingEventID = "dropZone.preparing"
    static let feedbackEventID = "dropZone.feedback"

    let id: String = DropZoneModule.moduleID
    let displayName: String = "AirDrop Drop Zone"

    private let layoutProvider: @MainActor () -> IslandScreenLayout?
    private let triggerModeProvider: @MainActor () -> DropZoneTriggerMode
    private let shelfExpiryProvider: @MainActor () -> TimeInterval
    private let onDropModeChanged: @MainActor (Bool) -> Void
    private let onViewStateChanged: @MainActor (DropZoneViewState) -> Void
    private let onShelfItemsChanged: @MainActor ([DropItem], Int) -> Void
    private let onHealthChanged: @MainActor (DropZoneHealth) -> Void
    private let onTriggerTargetHaptic: @MainActor () -> Void

    let tempStorage: DropTempStorage
    let thumbnailManager = ShelfThumbnailManager()
    private let airDropService: AirDropService
    private let dragPasteboard = NSPasteboard(name: .drag)

    private var publishAction: (@MainActor (ModuleAction) -> Void)?
    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?

    private var gestureMachine = DragGestureStateMachine()
    private var shelfState: ShelfState
    private var viewState = DropZoneViewState()

    private var cachedActivationRect: CGRect = .zero
    private var cachedDeactivationRect: CGRect = .zero
    private var cachedHasLayout: Bool = false
    private var cachedTriggerMode: DropZoneTriggerMode = .nearNotch
    private var lastKnownDragPasteboardChangeCount: Int = 0
    private var isHardSuppressed: Bool = false
    private var isOutgoingShelfDragActive: Bool = false
    private var isStarted: Bool = false

    private var exitGraceWorkItem: DispatchWorkItem?
    private var shelfExpiryWorkItem: DispatchWorkItem?
    private var promiseQueue: OperationQueue?
    private var activePromiseBatchID: UUID?

    init(
        tempStorage: DropTempStorage = DropTempStorage(),
        layoutProvider: @escaping @MainActor () -> IslandScreenLayout?,
        triggerModeProvider: @escaping @MainActor () -> DropZoneTriggerMode,
        shelfExpiryProvider: @escaping @MainActor () -> TimeInterval,
        onDropModeChanged: @escaping @MainActor (Bool) -> Void,
        onViewStateChanged: @escaping @MainActor (DropZoneViewState) -> Void,
        onShelfItemsChanged: @escaping @MainActor ([DropItem], Int) -> Void,
        onHealthChanged: @escaping @MainActor (DropZoneHealth) -> Void,
        onTriggerTargetHaptic: @escaping @MainActor () -> Void
    ) {
        self.tempStorage = tempStorage
        self.airDropService = AirDropService(tempStorage: tempStorage)
        self.layoutProvider = layoutProvider
        self.triggerModeProvider = triggerModeProvider
        self.shelfExpiryProvider = shelfExpiryProvider
        self.onDropModeChanged = onDropModeChanged
        self.onViewStateChanged = onViewStateChanged
        self.onShelfItemsChanged = onShelfItemsChanged
        self.onHealthChanged = onHealthChanged
        self.onTriggerTargetHaptic = onTriggerTargetHaptic
        self.shelfState = ShelfState(expiryInterval: shelfExpiryProvider())
    }

    // MARK: - IslandModule Lifecycle

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
        guard !isStarted else { return }
        isStarted = true
        self.publishAction = publish

        tempStorage.sweepOrphanedDirectories()
        cachedTriggerMode = triggerModeProvider()
        shelfState.expiryInterval = shelfExpiryProvider()
        handleLayoutChanged(layoutProvider())
        lastKnownDragPasteboardChangeCount = dragPasteboard.changeCount

        let axTrusted = AXIsProcessTrusted()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            // Event monitor runs on the main queue; assumeIsolated avoids Task allocation on the hot path.
            MainActor.assumeIsolated {
                self?.handleGlobalMouseEvent(event)
            }
        }

        // Local monitor needs zero permissions and catches Escape if Perch is currently active.
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53, self.gestureMachine.isDropModeActive {
                self.cancelDropModeForEscape()
                return nil
            }
            return event
        }

        if globalMouseMonitor != nil {
            onHealthChanged(.ready(accessibilityTrusted: axTrusted))
            PerchLog.dropZone.info(
                "DropZone started (mouseMonitor=true, axTrusted=\(axTrusted, privacy: .public), mode=\(self.cachedTriggerMode.rawValue, privacy: .public))"
            )
        } else {
            onHealthChanged(.monitorUnavailable)
            PerchLog.dropZone.error("Failed to register global mouse monitor for DropZone")
        }

        notifyShelfChanged()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        cancelExitGraceWork()
        cancelShelfExpiryWork()

        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }

        activePromiseBatchID = nil
        promiseQueue?.cancelAllOperations()
        promiseQueue = nil

        airDropService.cancelPending()

        let effect = gestureMachine.handleExternalCancel()
        if effect.dropModeChanged == false {
            onDropModeChanged(false)
        }

        let clearedItems = shelfState.clear()
        releaseTempBatches(for: clearedItems)
        thumbnailManager.setShelfVisible(false)
        thumbnailManager.cancelAllRequestsAndReleaseCache()
        tempStorage.cleanupAll()

        viewState = DropZoneViewState()
        onViewStateChanged(viewState)
        onShelfItemsChanged([], thumbnailManager.revision)
        onHealthChanged(.stopped)
        publishAction?(.revokeAll)
        publishAction = nil
    }

    // MARK: - Coordinator Signals

    func handleLayoutChanged(_ layout: IslandScreenLayout?) {
        guard let layout else {
            cachedHasLayout = false
            cachedActivationRect = .zero
            cachedDeactivationRect = .zero
            return
        }
        cachedHasLayout = true
        cachedActivationRect = DropZoneGeometry.activationRect(for: layout)
        cachedDeactivationRect = DropZoneGeometry.deactivationRect(for: layout)
    }

    func handleConfigurationChanged() {
        cachedTriggerMode = triggerModeProvider()
        let expired = shelfState.updateExpiryInterval(shelfExpiryProvider(), now: Date())
        if !expired.isEmpty {
            releaseTempBatches(for: expired)
            notifyShelfChanged()
        }
        scheduleNextShelfExpiry()
    }

    func setHardSuppressed(_ suppressed: Bool) {
        isHardSuppressed = suppressed
        if suppressed {
            cancelExitGraceWork()
            let effect = gestureMachine.handleExternalCancel()
            applyGestureEffect(effect)
        }
    }

    func setShelfVisible(_ visible: Bool) {
        thumbnailManager.setShelfVisible(visible)
        if visible {
            let now = Date()
            let expired = shelfState.purgeExpired(now: now)
            if !expired.isEmpty {
                releaseTempBatches(for: expired)
            }
            let stalenessChanged = shelfState.refreshStaleness { url in
                FileManager.default.fileExists(atPath: url.path)
            }
            if !expired.isEmpty || stalenessChanged {
                notifyShelfChanged()
            }
            scheduleNextShelfExpiry()
        }
    }

    func setOutgoingShelfDragActive(_ active: Bool) {
        isOutgoingShelfDragActive = active
        if !active {
            lastKnownDragPasteboardChangeCount = dragPasteboard.changeCount
        }
    }

    func thumbnail(for item: DropItem, scale: CGFloat) -> NSImage? {
        thumbnailManager.thumbnail(for: item, scale: scale) { [weak self] in
            self?.notifyShelfChanged()
        }
    }

    // MARK: - Window NSDraggingDestination Callbacks

    func handleWindowDragEntered(target: DropTarget?) {
        guard isStarted, !isHardSuppressed, !isOutgoingShelfDragActive else { return }
        cancelExitGraceWork()
        let effect = gestureMachine.handleWindowDragEntered(target: target)
        applyGestureEffect(effect)
    }

    func handleWindowDragUpdated(target: DropTarget?) {
        guard isStarted, !isHardSuppressed, !isOutgoingShelfDragActive else { return }
        cancelExitGraceWork()
        let effect = gestureMachine.handleWindowDragUpdated(target: target)
        applyGestureEffect(effect)
    }

    func handleWindowDragExited() {
        guard isStarted else { return }
        let effect = gestureMachine.handleWindowDragExited(triggerMode: cachedTriggerMode)
        if effect.dropModeChanged == false && !effect.exitImmediately {
            // Brief 60 ms grace avoids edge flicker while still returning well inside 200 ms.
            if let hoveredUpdate = effect.hoveredTargetChanged, viewState.hoveredTarget != hoveredUpdate {
                viewState.hoveredTarget = hoveredUpdate
                onViewStateChanged(viewState)
            }
            scheduleDeferredDropModeExit(delay: 0.06)
        } else {
            applyGestureEffect(effect)
        }
    }

    func handleWindowDragEnded() {
        guard isStarted else { return }
        cancelExitGraceWork()
        lastKnownDragPasteboardChangeCount = dragPasteboard.changeCount
        let effect = gestureMachine.handleWindowDragEnded()
        applyGestureEffect(effect)
    }

    func handlePerformDrop(pasteboard: NSPasteboard, target: DropTarget) -> Bool {
        guard isStarted else { return false }
        cancelExitGraceWork()
        lastKnownDragPasteboardChangeCount = dragPasteboard.changeCount

        let sourceFrame = resolvedSourceFrame(for: target)

        // Exit drop mode immediately so click-through and unregistered dragged types are restored on every path.
        let exitEffect = gestureMachine.handleDropAccepted()
        applyGestureEffect(exitEffect)

        let extracted: ExtractedPasteboardDrop
        do {
            extracted = try DropPayloadNormalizer.extractFromPasteboard(pasteboard)
        } catch let error as DropNormalizationError {
            PerchLog.dropZone.info("Drop rejected: \(error.userMessage, privacy: .public)")
            publishFeedback(
                title: error.userMessage,
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return false
        } catch {
            publishFeedback(
                title: "Couldn't read drop",
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return false
        }

        if !extracted.promiseReceivers.isEmpty {
            beginReceivingPromises(
                extracted.promiseReceivers,
                target: target,
                sourceFrame: sourceFrame
            )
            return true
        }

        do {
            let items = try DropPayloadNormalizer.normalize(
                inputs: extracted.synchronousInputs,
                tempStorage: tempStorage,
                now: Date(),
                shelfExpiryInterval: shelfState.expiryInterval
            )
            PerchLog.dropZone.info("Accepted drop of \(items.count, privacy: .public) item(s) onto \(target.rawValue, privacy: .public)")
            deliverNormalizedItems(items, target: target, sourceFrame: sourceFrame, previousFrontmostApp: nil)
            return true
        } catch let error as DropNormalizationError {
            publishFeedback(
                title: error.userMessage,
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return false
        } catch {
            publishFeedback(
                title: "Couldn't prepare items",
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return false
        }
    }

    // MARK: - Non-Drag Accessibility Route (Menu Bar File Picker)

    func openFilePickerAndSendViaAirDrop() {
        switch AirDropFilePicker.present(tempStorage: tempStorage, shelfExpiryInterval: shelfState.expiryInterval) {
        case .cancelled:
            return
        case let .failed(event):
            publishAction?(.publish(event))
        case let .selected(selection):
            sendViaAirDrop(
                items: selection.items,
                sourceFrame: resolvedSourceFrame(for: .airDrop),
                previousFrontmostApp: selection.previousFrontmostApp
            )
        }
    }

    // MARK: - Shelf Actions

    func sendAllShelfItemsViaAirDrop() {
        let now = Date()
        let expired = shelfState.purgeExpired(now: now)
        if !expired.isEmpty {
            releaseTempBatches(for: expired)
        }
        let stalenessChanged = shelfState.refreshStaleness { FileManager.default.fileExists(atPath: $0.path) }
        if !expired.isEmpty || stalenessChanged {
            notifyShelfChanged()
        }

        let validItems = shelfState.items.filter { !$0.isStale }
        guard !validItems.isEmpty else {
            publishFeedback(
                title: "No available items",
                detail: "Original files were moved or deleted",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return
        }

        sendViaAirDrop(items: validItems, sourceFrame: resolvedSourceFrame(for: .shelf), previousFrontmostApp: nil)
    }

    func sendShelfItemViaAirDrop(id: UUID) {
        let stalenessChanged = shelfState.refreshStaleness { FileManager.default.fileExists(atPath: $0.path) }
        if stalenessChanged {
            notifyShelfChanged()
        }
        guard let item = shelfState.items.first(where: { $0.id == id }) else { return }
        guard !item.isStale else {
            publishFeedback(
                title: "Item unavailable",
                detail: "Original file was moved or deleted",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return
        }
        sendViaAirDrop(items: [item], sourceFrame: resolvedSourceFrame(for: .shelf), previousFrontmostApp: nil)
    }

    func removeShelfItem(id: UUID) {
        guard let removed = shelfState.remove(id: id) else { return }
        thumbnailManager.invalidate(itemID: removed.id)
        releaseTempBatches(for: [removed])
        notifyShelfChanged()
        scheduleNextShelfExpiry()
    }

    func clearShelf() {
        let removed = shelfState.clear()
        guard !removed.isEmpty else { return }
        thumbnailManager.cancelAllRequestsAndReleaseCache()
        releaseTempBatches(for: removed)
        notifyShelfChanged()
        scheduleNextShelfExpiry()
    }

    // MARK: - Global Mouse Hot Path (Constant-Time, Zero Allocation, Zero Logging)

    private func handleGlobalMouseEvent(_ event: NSEvent) {
        if event.type == .leftMouseUp {
            cancelExitGraceWork()
            lastKnownDragPasteboardChangeCount = dragPasteboard.changeCount
            let effect = gestureMachine.handleGlobalMouseUp()
            if effect != .none {
                applyGestureEffect(effect)
            }
            return
        }

        // Fast path for `.leftMouseDragged`: zero allocations, zero logging, single rect test after initial probe.
        guard !isOutgoingShelfDragActive, !isHardSuppressed, cachedHasLayout else {
            return
        }

        let point = NSEvent.mouseLocation
        let effect = gestureMachine.handleGlobalDrag(
            at: point,
            triggerMode: cachedTriggerMode,
            activationRect: cachedActivationRect,
            deactivationRect: cachedDeactivationRect
        ) {
            let count = dragPasteboard.changeCount
            if count == lastKnownDragPasteboardChangeCount {
                return .unchanged
            }
            lastKnownDragPasteboardChangeCount = count
            return DropPayloadNormalizer.pasteboardHasSupportedTypes(dragPasteboard) ? .supported : .unsupported
        }

        if effect != .none {
            cancelExitGraceWork()
            applyGestureEffect(effect)
        }
    }

    private func cancelDropModeForEscape() {
        cancelExitGraceWork()
        let effect = gestureMachine.handleEscape()
        applyGestureEffect(effect)
    }

    private func applyGestureEffect(_ effect: DragGestureEffect) {
        if let hoveredUpdate = effect.hoveredTargetChanged, viewState.hoveredTarget != hoveredUpdate {
            viewState.hoveredTarget = hoveredUpdate
            onViewStateChanged(viewState)
        }
        if let dropModeActive = effect.dropModeChanged {
            if !dropModeActive && viewState.hoveredTarget != nil {
                viewState.hoveredTarget = nil
                onViewStateChanged(viewState)
            }
            onDropModeChanged(dropModeActive)
        }
        if effect.triggerTargetHaptic {
            onTriggerTargetHaptic()
        }
    }

    private func scheduleDeferredDropModeExit(delay: TimeInterval) {
        cancelExitGraceWork()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.exitGraceWorkItem = nil
            guard !self.gestureMachine.isPointerOverWindow else { return }
            self.onDropModeChanged(false)
        }
        exitGraceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelExitGraceWork() {
        exitGraceWorkItem?.cancel()
        exitGraceWorkItem = nil
    }

    // MARK: - Asynchronous NSFilePromiseReceiver Pipeline

    @MainActor
    private final class PromiseBatchTracker {
        let batchID = UUID()
        let batchDir: URL
        let target: DropTarget
        let sourceFrame: NSRect
        var remainingPerReceiver: [Int]
        var totalExpected: Int
        var completedCount: Int = 0
        var receivedURLs: [URL] = []
        var failureCount: Int = 0

        init(batchDir: URL, target: DropTarget, sourceFrame: NSRect, receiverCount: Int) {
            self.batchDir = batchDir
            self.target = target
            self.sourceFrame = sourceFrame
            self.remainingPerReceiver = Array(repeating: 1, count: receiverCount)
            self.totalExpected = receiverCount
        }

        var isComplete: Bool {
            remainingPerReceiver.allSatisfy { $0 == 0 }
        }
    }

    private func beginReceivingPromises(
        _ receivers: [NSFilePromiseReceiver],
        target: DropTarget,
        sourceFrame: NSRect
    ) {
        let batchDir: URL
        do {
            batchDir = try tempStorage.createBatchDirectory()
        } catch {
            publishFeedback(
                title: "Couldn't prepare temp folder",
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return
        }

        tempStorage.retainBatch(batchDir)

        let queue: OperationQueue
        if let existing = promiseQueue {
            queue = existing
        } else {
            let created = OperationQueue()
            created.name = "com.perch.mac.dropZone.promises"
            created.qualityOfService = .userInitiated
            created.maxConcurrentOperationCount = 2
            promiseQueue = created
            queue = created
        }

        let tracker = PromiseBatchTracker(
            batchDir: batchDir,
            target: target,
            sourceFrame: sourceFrame,
            receiverCount: receivers.count
        )
        activePromiseBatchID = tracker.batchID

        updatePreparationProgress(DropPreparationProgress(
            target: target,
            totalCount: tracker.totalExpected,
            completedCount: 0
        ))

        PerchLog.dropZone.info("Receiving \(receivers.count, privacy: .public) promised item(s)")

        for (index, receiver) in receivers.enumerated() {
            receiver.receivePromisedFiles(
                atDestination: batchDir,
                options: [:],
                operationQueue: queue
            ) { [weak self] fileURL, error in
                let deliveredURL: URL? = (error == nil) ? fileURL : nil
                Task { @MainActor [weak self, tracker] in
                    guard let self else { return }
                    self.handlePromiseDelivery(
                        tracker: tracker,
                        receiverIndex: index,
                        deliveredURL: deliveredURL
                    )
                }
            }

            // Legacy multi-file promisers populate `fileNames` immediately once called in.
            let declaredNames = receiver.fileNames.count
            if declaredNames > 1 {
                let extra = declaredNames - 1
                tracker.remainingPerReceiver[index] = declaredNames
                tracker.totalExpected += extra
            }
        }
    }

    private func handlePromiseDelivery(
        tracker: PromiseBatchTracker,
        receiverIndex: Int,
        deliveredURL: URL?
    ) {
        guard isStarted, activePromiseBatchID == tracker.batchID else {
            return
        }

        if let deliveredURL {
            tracker.receivedURLs.append(deliveredURL)
        } else {
            tracker.failureCount += 1
        }

        tracker.remainingPerReceiver[receiverIndex] = max(0, tracker.remainingPerReceiver[receiverIndex] - 1)
        tracker.completedCount += 1

        updatePreparationProgress(DropPreparationProgress(
            target: tracker.target,
            totalCount: tracker.totalExpected,
            completedCount: min(tracker.completedCount, tracker.totalExpected)
        ))

        guard tracker.isComplete else { return }

        activePromiseBatchID = nil
        updatePreparationProgress(nil)

        guard !tracker.receivedURLs.isEmpty else {
            tempStorage.releaseBatch(tracker.batchDir)
            publishFeedback(
                title: "Couldn't read dropped item",
                detail: tracker.failureCount > 0 ? "Source app cancelled export" : "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return
        }

        if tracker.receivedURLs.count > DropPayloadNormalizer.maxDropItems {
            tempStorage.releaseBatch(tracker.batchDir)
            publishFeedback(
                title: "Too many items (limit \(DropPayloadNormalizer.maxDropItems))",
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
            return
        }

        let inputs = tracker.receivedURLs.map {
            RawDropInput.promisedFile(url: $0, batchDirectory: tracker.batchDir)
        }
        do {
            let items = try DropPayloadNormalizer.normalize(
                inputs: inputs,
                tempStorage: tempStorage,
                now: Date(),
                shelfExpiryInterval: shelfState.expiryInterval
            )
            deliverNormalizedItems(
                items,
                target: tracker.target,
                sourceFrame: tracker.sourceFrame,
                previousFrontmostApp: nil
            )
        } catch {
            publishFeedback(
                title: "Couldn't prepare dropped item",
                detail: "",
                symbolName: "exclamationmark.triangle.fill",
                isError: true,
                duration: 3.0
            )
        }

        // Release our in-flight preparation hold; AirDropService or ShelfState now owns any retained ref.
        tempStorage.releaseBatch(tracker.batchDir)
    }

    private func updatePreparationProgress(_ progress: DropPreparationProgress?) {
        viewState.preparation = progress
        onViewStateChanged(viewState)

        guard let progress else {
            publishAction?(.revoke(eventID: Self.preparingEventID))
            return
        }

        let title = (progress.target == .airDrop) ? "Preparing AirDrop…" : "Saving to Shelf…"
        let detail = progress.totalCount > 1
            ? "\(progress.completedCount) of \(progress.totalCount)"
            : "Receiving item"
        let event = IslandEvent(
            id: Self.preparingEventID,
            moduleID: id,
            priority: .userAction,
            kind: .dropNotice(
                title: title,
                detail: detail,
                symbolName: progress.target.symbolName,
                isError: false
            ),
            prefersPeek: true,
            peekDuration: 30.0,
            expiresAt: nil,
            timestamp: Date()
        )
        publishAction?(.publish(event))
    }

    // MARK: - Delivery (AirDrop or Shelf)

    private func deliverNormalizedItems(
        _ items: [DropItem],
        target: DropTarget,
        sourceFrame: NSRect,
        previousFrontmostApp: NSRunningApplication?
    ) {
        switch target {
        case .airDrop:
            sendViaAirDrop(items: items, sourceFrame: sourceFrame, previousFrontmostApp: previousFrontmostApp)
        case .shelf:
            addItemsToShelf(items)
        }
    }

    private func sendViaAirDrop(
        items: [DropItem],
        sourceFrame: NSRect,
        previousFrontmostApp: NSRunningApplication?
    ) {
        let anchorFrame = layoutProvider().map { DropZoneGeometry.airDropAnchorFrame(for: $0) }
        airDropService.send(
            items: items,
            sourceFrame: sourceFrame,
            anchorFrame: anchorFrame,
            previousFrontmostApp: previousFrontmostApp
        ) { [weak self] outcome in
            guard let self, self.isStarted,
                  let event = AirDropFilePicker.feedbackEvent(for: outcome) else { return }
            self.publishAction?(.publish(event))
        }
    }

    private func addItemsToShelf(_ items: [DropItem]) {
        // Retain temp batches for newly added items (one retain per item sharing a batch).
        for item in items where item.isTemporaryCopy {
            if let batchDir = item.tempBatchDirectory {
                tempStorage.retainBatch(batchDir)
            }
        }

        let result = shelfState.add(items, now: Date())

        // Release temp batches for any expired, evicted, or >20 overflow items immediately.
        releaseTempBatches(for: result.allRemovedItems)
        for removed in result.allRemovedItems {
            thumbnailManager.invalidate(itemID: removed.id)
        }

        notifyShelfChanged()
        scheduleNextShelfExpiry()

        let title = result.addedCount == 1 ? "Added to Shelf" : "Added \(result.addedCount) to Shelf"
        let detail: String
        if !result.overflowItems.isEmpty {
            detail = "Shelf limit is \(ShelfState.maxItems) items"
        } else {
            detail = shelfState.count == 1 ? "1 item ready" : "\(shelfState.count) items ready"
        }

        publishFeedback(
            title: title,
            detail: detail,
            symbolName: "tray.and.arrow.down.fill",
            isError: false,
            duration: 2.2
        )
    }

    private func releaseTempBatches(for items: [DropItem]) {
        for item in items where item.isTemporaryCopy {
            if let batchDir = item.tempBatchDirectory {
                tempStorage.releaseBatch(batchDir)
            }
        }
    }

    private func scheduleNextShelfExpiry() {
        cancelShelfExpiryWork()
        guard isStarted else { return }

        let now = Date()
        guard let nextExpiry = shelfState.earliestExpiry(after: now) else {
            return
        }

        let delay = max(1.0, nextExpiry.timeIntervalSince(now))
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isStarted else { return }
            self.shelfExpiryWorkItem = nil
            let expired = self.shelfState.purgeExpired(now: Date())
            if !expired.isEmpty {
                self.releaseTempBatches(for: expired)
                for item in expired {
                    self.thumbnailManager.invalidate(itemID: item.id)
                }
                self.notifyShelfChanged()
            }
            self.scheduleNextShelfExpiry()
        }
        shelfExpiryWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelShelfExpiryWork() {
        shelfExpiryWorkItem?.cancel()
        shelfExpiryWorkItem = nil
    }

    private func notifyShelfChanged() {
        onShelfItemsChanged(shelfState.items, thumbnailManager.revision)
    }

    private func publishFeedback(
        title: String,
        detail: String,
        symbolName: String,
        isError: Bool,
        duration: TimeInterval
    ) {
        let now = Date()
        let event = IslandEvent(
            id: Self.feedbackEventID,
            moduleID: id,
            priority: .userAction,
            kind: .dropNotice(title: title, detail: detail, symbolName: symbolName, isError: isError),
            prefersPeek: true,
            peekDuration: duration,
            expiresAt: now.addingTimeInterval(duration),
            timestamp: now
        )
        publishAction?(.publish(event))
    }

    private func resolvedSourceFrame(for target: DropTarget) -> NSRect {
        if let layout = layoutProvider() {
            return DropZoneGeometry.targetScreenFrame(for: target, in: layout)
        }
        return .zero
    }
}
