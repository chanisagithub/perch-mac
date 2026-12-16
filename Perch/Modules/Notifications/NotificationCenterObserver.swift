import AppKit
import ApplicationServices
import Foundation
import OSLog

/// Event-driven Accessibility (`AXObserver`) bridge targeting `com.apple.notificationcenterui`.
/// Uses strictly zero polling loops: sleeps on the main `CFRunLoop` until Notification Center emits
/// an AX event, then performs a coalesced, timeout-bounded tree inspection on a serial utility queue.
@MainActor
final class NotificationCenterObserver {
    nonisolated static let notificationCenterBundleID = "com.apple.notificationcenterui"

    private nonisolated static let bannerSubroles: Set<String> = [
        "AXNotificationCenterBanner",
        "AXNotificationCenterBannerStack",
        "AXNotificationCenterAlert",
        "AXNotificationCenterAlertStack",
    ]

    private nonisolated static let drawerMarkerIdentifiers: Set<String> = [
        "AXShowHistoryButton",
        "AXNotificationListItems",
    ]

    private let axQueue = DispatchQueue(label: "com.perch.notificationGlow.ax", qos: .utility)

    private var observer: AXObserver?
    private var observedAppElement: AXUIElement?
    private var observedPID: pid_t?
    private var isStarted: Bool = false

    private var workspaceTokens: [NSObjectProtocol] = []
    private var distributedTokens: [NSObjectProtocol] = []
    private var appTokens: [NSObjectProtocol] = []
    private var scanWorkItem: DispatchWorkItem?
    private var hydrationRetryWorkItem: DispatchWorkItem?

    private var onBannersSnapshot: (@MainActor ([ExtractedNotificationBanner], Bool) -> Void)?
    private var onHealthChanged: (@MainActor (NotificationGlowHealth) -> Void)?
    private var lastReportedHealth: NotificationGlowHealth?

    // MARK: - Permission Helpers

    nonisolated static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// Shows macOS's standard Accessibility prompt dialog and returns current trust state.
    static func requestAccessibilityPermissionPrompt() -> Bool {
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: kCFBooleanTrue as Any] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Opens System Settings directly to Privacy & Security → Accessibility.
    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Lifecycle

    func start(
        onBannersSnapshot: @escaping @MainActor ([ExtractedNotificationBanner], Bool) -> Void,
        onHealthChanged: @escaping @MainActor (NotificationGlowHealth) -> Void
    ) {
        guard !isStarted else { return }
        isStarted = true
        self.onBannersSnapshot = onBannersSnapshot
        self.onHealthChanged = onHealthChanged

        registerSystemObservers()
        recheckPermissionAndAttach()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        cancelPendingScans()
        detachAXObserver()
        removeSystemObservers()

        onBannersSnapshot = nil
        let healthCallback = onHealthChanged
        onHealthChanged = nil
        lastReportedHealth = nil
        healthCallback?(.stopped)
    }

    func recheckPermissionAndAttach() {
        guard isStarted else { return }

        guard Self.isAccessibilityTrusted() else {
            detachAXObserver()
            reportHealth(.waitingForPermission)
            return
        }

        guard let ncApp = NSRunningApplication.runningApplications(
            withBundleIdentifier: Self.notificationCenterBundleID
        ).first else {
            detachAXObserver()
            reportHealth(.notificationCenterUnavailable)
            return
        }

        let pid = ncApp.processIdentifier
        if observedPID == pid, observer != nil {
            reportHealth(.watching)
            return
        }

        attachAXObserver(to: pid)
    }

    // MARK: - System Observers (Zero Polling)

    private func registerSystemObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(
            wsCenter.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bundleID = app?.bundleIdentifier
                guard bundleID == Self.notificationCenterBundleID else { return }
                Task { @MainActor [weak self] in
                    self?.recheckPermissionAndAttach()
                }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bundleID = app?.bundleIdentifier
                guard bundleID == Self.notificationCenterBundleID else { return }
                Task { @MainActor [weak self] in
                    self?.detachAXObserver()
                    self?.reportHealth(.notificationCenterUnavailable)
                }
            }
        )

        // Event-driven Accessibility permission change notification from macOS.
        distributedTokens.append(
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.accessibility.api"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    // Slight delay lets TCC trust state propagate across processes.
                    try? await Task.sleep(for: .milliseconds(150))
                    self?.recheckPermissionAndAttach()
                }
            }
        )

        appTokens.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.recheckPermissionAndAttach()
                }
            }
        )
    }

    private func removeSystemObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens { wsCenter.removeObserver(token) }
        workspaceTokens.removeAll()

        let distCenter = DistributedNotificationCenter.default()
        for token in distributedTokens { distCenter.removeObserver(token) }
        distributedTokens.removeAll()

        let appCenter = NotificationCenter.default
        for token in appTokens { appCenter.removeObserver(token) }
        appTokens.removeAll()
    }

    // MARK: - AXObserver Attachment

    private func attachAXObserver(to pid: pid_t) {
        detachAXObserver()

        var createdObserver: AXObserver?
        let createError = AXObserverCreate(pid, notificationCenterAXCallback, &createdObserver)
        guard createError == .success, let observer = createdObserver else {
            if createError == .apiDisabled {
                reportHealth(.waitingForPermission)
            } else {
                PerchLog.modules.error("NotificationGlow AXObserverCreate failed: \(createError.rawValue)")
                reportHealth(.failed("AX error \(createError.rawValue)"))
            }
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let notificationNames: [String] = [
            kAXWindowCreatedNotification,
            kAXLayoutChangedNotification,
            kAXCreatedNotification,
            kAXUIElementDestroyedNotification,
        ]

        var registeredCount = 0
        for name in notificationNames {
            let err = AXObserverAddNotification(observer, appElement, name as CFString, refcon)
            if err == .success || err == .notificationAlreadyRegistered {
                registeredCount += 1
            } else if err == .apiDisabled {
                reportHealth(.waitingForPermission)
                return
            }
        }

        guard registeredCount > 0 else {
            PerchLog.modules.error("NotificationGlow failed to register any AX notifications on pid \(pid)")
            reportHealth(.failed("AX registration failed"))
            return
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)

        self.observer = observer
        self.observedAppElement = appElement
        self.observedPID = pid

        reportHealth(.watching)
        PerchLog.modules.info("Attached NotificationCenter AXObserver to pid \(pid)")

        // Seed currently visible banners so pre-existing notifications never spuriously glow on launch.
        scheduleScan(for: pid, delay: 0.05, isInitialSeed: true, allowHydrationRetry: false)
    }

    private func detachAXObserver() {
        cancelPendingScans()

        if let observer {
            if let appElement = observedAppElement {
                let names = [
                    kAXWindowCreatedNotification,
                    kAXLayoutChangedNotification,
                    kAXCreatedNotification,
                    kAXUIElementDestroyedNotification,
                ]
                for name in names {
                    AXObserverRemoveNotification(observer, appElement, name as CFString)
                }
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }

        observer = nil
        observedAppElement = nil
        observedPID = nil
    }

    fileprivate func handleAXEvent(notificationName: String) {
        guard isStarted, let pid = observedPID else { return }
        let isDestroyed = (notificationName == kAXUIElementDestroyedNotification)
        // Coalesce rapid animation/layout bursts into a single off-main-thread tree inspection.
        scheduleScan(
            for: pid,
            delay: isDestroyed ? 0.12 : 0.05,
            isInitialSeed: false,
            allowHydrationRetry: !isDestroyed
        )
    }

    private func scheduleScan(
        for pid: pid_t,
        delay: TimeInterval,
        isInitialSeed: Bool,
        allowHydrationRetry: Bool
    ) {
        scanWorkItem?.cancel()
        hydrationRetryWorkItem?.cancel()
        hydrationRetryWorkItem = nil

        let work = DispatchWorkItem { [weak self] in
            let scanResult = Self.scanNotificationCenterBanners(pid: pid)
            Task { @MainActor [weak self] in
                guard let self, self.isStarted, self.observedPID == pid else { return }
                if scanResult.apiDisabled {
                    self.detachAXObserver()
                    self.reportHealth(.waitingForPermission)
                    return
                }
                self.onBannersSnapshot?(scanResult.banners, isInitialSeed)

                if allowHydrationRetry && scanResult.needsHydrationRetry {
                    self.scheduleHydrationRetry(for: pid)
                }
            }
        }
        scanWorkItem = work
        axQueue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleHydrationRetry(for pid: pid_t) {
        hydrationRetryWorkItem?.cancel()
        let retry = DispatchWorkItem { [weak self] in
            let scanResult = Self.scanNotificationCenterBanners(pid: pid)
            Task { @MainActor [weak self] in
                guard let self, self.isStarted, self.observedPID == pid else { return }
                if !scanResult.apiDisabled {
                    self.onBannersSnapshot?(scanResult.banners, false)
                }
            }
        }
        hydrationRetryWorkItem = retry
        axQueue.asyncAfter(deadline: .now() + 0.18, execute: retry)
    }

    private func cancelPendingScans() {
        scanWorkItem?.cancel()
        scanWorkItem = nil
        hydrationRetryWorkItem?.cancel()
        hydrationRetryWorkItem = nil
    }

    private func reportHealth(_ health: NotificationGlowHealth) {
        guard health != lastReportedHealth else { return }
        lastReportedHealth = health
        onHealthChanged?(health)
    }

    // MARK: - Bounded Off-Main-Thread AX Traversal

    private struct ScanResult: Sendable {
        let banners: [ExtractedNotificationBanner]
        let needsHydrationRetry: Bool
        let apiDisabled: Bool
    }

    private nonisolated static func scanNotificationCenterBanners(pid: pid_t) -> ScanResult {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        var windowsRef: CFTypeRef?
        let winErr = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)
        if winErr == .apiDisabled {
            return ScanResult(banners: [], needsHydrationRetry: false, apiDisabled: true)
        }
        guard winErr == .success, let windows = windowsRef as? [AXUIElement], !windows.isEmpty else {
            return ScanResult(banners: [], needsHydrationRetry: false, apiDisabled: false)
        }

        var banners: [ExtractedNotificationBanner] = []
        var needsHydrationRetry = false
        var visitedNodes = 0
        let maxNodes = 160

        for window in windows {
            guard visitedNodes < maxNodes else { break }
            // Skip the Notification Center sidebar drawer / Today widgets window to prevent false triggers.
            if isNotificationDrawerWindow(window) {
                continue
            }
            collectBanners(
                from: window,
                depth: 0,
                maxDepth: 12,
                visitedNodes: &visitedNodes,
                maxNodes: maxNodes,
                into: &banners,
                needsHydrationRetry: &needsHydrationRetry
            )
        }

        return ScanResult(
            banners: banners,
            needsHydrationRetry: needsHydrationRetry,
            apiDisabled: false
        )
    }

    private nonisolated static func isNotificationDrawerWindow(_ window: AXUIElement) -> Bool {
        if let identifier = copyStringAttribute(window, attribute: kAXIdentifierAttribute),
           drawerMarkerIdentifiers.contains(identifier) {
            return true
        }
        // Quick shallow probe (depth <= 4, max 24 nodes) for drawer-only controls like AXShowHistoryButton.
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var inspected = 0
        while !queue.isEmpty && inspected < 24 {
            let (node, depth) = queue.removeFirst()
            inspected += 1

            if let identifier = copyStringAttribute(node, attribute: kAXIdentifierAttribute),
               drawerMarkerIdentifiers.contains(identifier) {
                return true
            }
            if let subrole = copyStringAttribute(node, attribute: kAXSubroleAttribute),
               bannerSubroles.contains(subrole) {
                // Live banner found directly; do not classify as drawer.
                return false
            }

            if depth < 4, let children = copyChildren(node) {
                for child in children.prefix(8) {
                    queue.append((child, depth + 1))
                }
            }
        }
        return false
    }

    private nonisolated static func collectBanners(
        from element: AXUIElement,
        depth: Int,
        maxDepth: Int,
        visitedNodes: inout Int,
        maxNodes: Int,
        into banners: inout [ExtractedNotificationBanner],
        needsHydrationRetry: inout Bool
    ) {
        guard depth <= maxDepth, visitedNodes < maxNodes else { return }
        visitedNodes += 1

        if let identifier = copyStringAttribute(element, attribute: kAXIdentifierAttribute),
           drawerMarkerIdentifiers.contains(identifier) {
            return
        }

        if let subrole = copyStringAttribute(element, attribute: kAXSubroleAttribute),
           bannerSubroles.contains(subrole) {
            let extracted = extractBannerMetadata(from: element, subrole: subrole)
            if extracted.description == nil
                && extracted.title == nil
                && extracted.staticTexts.isEmpty
                && extracted.imageDescriptions.isEmpty {
                needsHydrationRetry = true
            } else {
                banners.append(extracted)
            }
            // Do not descend into child banners inside a stack to avoid duplicate emissions.
            return
        }

        guard depth < maxDepth, let children = copyChildren(element) else { return }
        for child in children {
            guard visitedNodes < maxNodes else { break }
            collectBanners(
                from: child,
                depth: depth + 1,
                maxDepth: maxDepth,
                visitedNodes: &visitedNodes,
                maxNodes: maxNodes,
                into: &banners,
                needsHydrationRetry: &needsHydrationRetry
            )
        }
    }

    private nonisolated static func extractBannerMetadata(
        from element: AXUIElement,
        subrole: String
    ) -> ExtractedNotificationBanner {
        let description = copyStringAttribute(element, attribute: kAXDescriptionAttribute)
        let title = copyStringAttribute(element, attribute: kAXTitleAttribute)

        var staticTexts: [String] = []
        var imageDescriptions: [String] = []
        var visited = 0

        collectBannerContent(
            from: element,
            depth: 0,
            maxDepth: 5,
            visited: &visited,
            maxNodes: 24,
            staticTexts: &staticTexts,
            imageDescriptions: &imageDescriptions
        )

        // Hash metadata in-memory for deduplication without ever storing raw notification text.
        let rawSignature = [
            subrole,
            description ?? "",
            title ?? "",
            staticTexts.prefix(2).joined(separator: "|"),
            imageDescriptions.prefix(2).joined(separator: "|"),
        ].joined(separator: "::")

        let fingerprint = fnv1aHex(rawSignature)

        return ExtractedNotificationBanner(
            subrole: subrole,
            description: description,
            title: title,
            staticTexts: staticTexts,
            imageDescriptions: imageDescriptions,
            fingerprint: fingerprint
        )
    }

    private nonisolated static func collectBannerContent(
        from element: AXUIElement,
        depth: Int,
        maxDepth: Int,
        visited: inout Int,
        maxNodes: Int,
        staticTexts: inout [String],
        imageDescriptions: inout [String]
    ) {
        guard depth <= maxDepth, visited < maxNodes else { return }
        visited += 1

        if depth > 0 {
            let role = copyStringAttribute(element, attribute: kAXRoleAttribute)
            if role == kAXStaticTextRole {
                let text = copyStringAttribute(element, attribute: kAXValueAttribute)
                    ?? copyStringAttribute(element, attribute: kAXTitleAttribute)
                    ?? copyStringAttribute(element, attribute: kAXDescriptionAttribute)
                if let text, !text.isEmpty, staticTexts.count < 4 {
                    staticTexts.append(text)
                }
            } else if role == kAXImageRole {
                if let desc = copyStringAttribute(element, attribute: kAXDescriptionAttribute),
                   !desc.isEmpty,
                   imageDescriptions.count < 4 {
                    imageDescriptions.append(desc)
                }
            }
        }

        guard depth < maxDepth, let children = copyChildren(element) else { return }
        for child in children {
            guard visited < maxNodes else { break }
            collectBannerContent(
                from: child,
                depth: depth + 1,
                maxDepth: maxDepth,
                visited: &visited,
                maxNodes: maxNodes,
                staticTexts: &staticTexts,
                imageDescriptions: &imageDescriptions
            )
        }
    }

    private nonisolated static func copyStringAttribute(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success else { return nil }
        if let str = value as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let attributed = value as? NSAttributedString {
            let trimmed = attributed.string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    private nonisolated static func copyChildren(_ element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        guard err == .success, let children = value as? [AXUIElement], !children.isEmpty else {
            return nil
        }
        return children
    }

    /// Fast 64-bit FNV-1a digest for lightweight in-memory banner deduplication.
    private nonisolated static func fnv1aHex(_ string: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        return String(hash, radix: 16)
    }
}

private func notificationCenterAXCallback(
    _ observer: AXObserver,
    _ element: AXUIElement,
    _ notification: CFString,
    _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let name = notification as String
    let watcher = Unmanaged<NotificationCenterObserver>.fromOpaque(refcon).takeUnretainedValue()
    // AXObserver's run loop source is registered exclusively on CFRunLoopGetMain().
    MainActor.assumeIsolated {
        watcher.handleAXEvent(notificationName: name)
    }
}
