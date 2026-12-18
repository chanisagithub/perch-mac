import AppKit
import CoreGraphics
import Foundation
import OSLog

/// Pure value representation of an `NSScreen` for deterministic geometry calculations and tests.
struct ScreenDescriptor: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let localizedName: String
    let frame: CGRect
    let visibleFrame: CGRect
    let safeAreaTop: CGFloat
    let auxiliaryTopLeftArea: CGRect?
    let auxiliaryTopRightArea: CGRect?
    let isBuiltIn: Bool
    let isPrimary: Bool
    let backingScaleFactor: CGFloat

    @MainActor
    init(screen: NSScreen, isPrimary: Bool) {
        let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        self.displayID = CGDirectDisplayID(number)
        self.localizedName = screen.localizedName
        self.frame = screen.frame
        self.visibleFrame = screen.visibleFrame
        self.safeAreaTop = screen.safeAreaInsets.top
        self.auxiliaryTopLeftArea = screen.auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = screen.auxiliaryTopRightArea
        self.isBuiltIn = CGDisplayIsBuiltin(self.displayID) != 0
        self.isPrimary = isPrimary
        self.backingScaleFactor = screen.backingScaleFactor
    }

    init(
        displayID: CGDirectDisplayID,
        localizedName: String,
        frame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeftArea: CGRect?,
        auxiliaryTopRightArea: CGRect?,
        isBuiltIn: Bool,
        isPrimary: Bool,
        backingScaleFactor: CGFloat = 2.0
    ) {
        self.displayID = displayID
        self.localizedName = localizedName
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = auxiliaryTopRightArea
        self.isBuiltIn = isBuiltIn
        self.isPrimary = isPrimary
        self.backingScaleFactor = backingScaleFactor
    }
}

/// Physical camera / display cutout topology detected on an `NSScreen`.
enum DisplayCutoutKind: String, Equatable, Sendable {
    /// External monitor or legacy display with no top camera cutout.
    case none
    /// Classic 2021–2025 MacBook Pro / Air wide bezel-attached notch (`safeAreaTop > 0`, width >= 130 pt, flush with top edge).
    case bezelNotch
    /// 2026+ MacBook Pro PROLED XDR floating / hole-punch camera cutout.
    case dynamicIsland
}

/// Resolved visual shell geometry rendered by Perch.
enum IslandShellStyle: String, Equatable, Sendable {
    /// Attached flush to the top screen edge with concave top flares (`NotchMergedShape`).
    case bezelNotch
    /// Floating 4-corner rounded OLED-black pill below the top screen bezel.
    case dynamicIsland
}

/// Resolved metrics for the fixed-size transparent `IslandWindow` and all presentation shapes.
struct IslandScreenLayout: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let displayName: String
    let hasNotch: Bool
    let cutoutKind: DisplayCutoutKind
    let shellStyle: IslandShellStyle
    let screenFrame: CGRect
    let anchorCenterX: CGFloat
    let hardwareNotchSize: CGSize?
    let compactSize: CGSize
    let compactTopInset: CGFloat
    let peekSize: CGSize
    let peekTopInset: CGFloat
    let expandedSize: CGSize
    let expandedTopInset: CGFloat
    let dropModeSize: CGSize
    let dropModeTopInset: CGFloat
    let windowFrame: CGRect

    var hasPhysicalCutout: Bool {
        cutoutKind != .none
    }

    var isBezelAttachedShell: Bool {
        shellStyle == .bezelNotch
    }

    var isFloatingDynamicIslandShell: Bool {
        shellStyle == .dynamicIsland
    }

    /// Horizontal center gap kept clear of the physical camera cutout inside compact, peek, and header rows.
    var centerCameraClearanceWidth: CGFloat {
        switch cutoutKind {
        case .bezelNotch:
            return hardwareNotchSize?.width ?? 184
        case .dynamicIsland:
            return max(36, (hardwareNotchSize?.width ?? 34) + 8)
        case .none:
            return 0
        }
    }

    /// Top content padding inside `ExpandedContentView` so header/cards stay clear of any physical cutout.
    var expandedTopClearance: CGFloat {
        switch cutoutKind {
        case .bezelNotch:
            let notchHeight = hardwareNotchSize?.height ?? 32
            return max(10, notchHeight + 4 - expandedTopInset)
        case .dynamicIsland:
            let cutoutHeight = hardwareNotchSize?.height ?? 24
            return max(22, cutoutHeight + 2)
        case .none:
            return 12
        }
    }

    /// Top content padding inside `DropModeContentView` so drop cards stay clear of any physical cutout.
    var dropModeTopClearance: CGFloat {
        switch cutoutKind {
        case .bezelNotch:
            let notchHeight = hardwareNotchSize?.height ?? 32
            return max(12, notchHeight + 8 - dropModeTopInset)
        case .dynamicIsland:
            let cutoutHeight = hardwareNotchSize?.height ?? 24
            return max(34, cutoutHeight + 12)
        case .none:
            return 14
        }
    }

    /// Horizontal offset of the island anchor relative to the window's horizontal center.
    var anchorOffsetInWindow: CGFloat {
        (anchorCenterX - windowFrame.minX) - (windowFrame.width / 2.0)
    }

    func compactSize(hasActiveEvent: Bool) -> CGSize {
        guard hasActiveEvent else { return compactSize }
        let maxAvailable = max(compactSize.width, screenFrame.width - 48)
        if hasPhysicalCutout {
            return CGSize(width: min(maxAvailable, compactSize.width + 64), height: compactSize.height)
        }
        return CGSize(
            width: min(maxAvailable, max(compactSize.width, 184)),
            height: max(compactSize.height, 26)
        )
    }

    func size(for state: IslandPresentationState, hasActiveEvent: Bool = false) -> CGSize {
        switch state {
        case .hidden:
            return .zero
        case .compact:
            return compactSize(hasActiveEvent: hasActiveEvent)
        case .peek:
            return peekSize
        case .expanded:
            return expandedSize
        case .dropMode:
            return dropModeSize
        }
    }

    func topInset(for state: IslandPresentationState) -> CGFloat {
        switch state {
        case .hidden:
            return 0
        case .compact:
            return compactTopInset
        case .peek:
            return peekTopInset
        case .expanded:
            return expandedTopInset
        case .dropMode:
            return dropModeTopInset
        }
    }

    /// Returns the exact island frame in AppKit window coordinates (bottom-left origin).
    func islandRectInWindow(for state: IslandPresentationState, hasActiveEvent: Bool = false) -> CGRect {
        let targetSize = size(for: state, hasActiveEvent: hasActiveEvent)
        guard targetSize.width > 0, targetSize.height > 0 else { return .zero }

        let centerXInWindow = anchorCenterX - windowFrame.minX
        let insetFromTop = topInset(for: state)
        let originX = centerXInWindow - (targetSize.width / 2.0)
        let originY = windowFrame.height - insetFromTop - targetSize.height
        return CGRect(x: originX, y: originY, width: targetSize.width, height: targetSize.height)
    }

    /// Exact global screen rect for the collapsed hover sensor.
    /// On classic bezel-notched displays, stays strictly inside the physical hardware notch bezel
    /// so zero menu bar items to the left or right are ever covered.
    var hoverTriggerFrame: CGRect {
        if cutoutKind == .bezelNotch, let notch = hardwareNotchSize {
            return CGRect(
                x: anchorCenterX - (notch.width / 2.0),
                y: screenFrame.maxY - notch.height,
                width: notch.width,
                height: notch.height
            )
        }
        return CGRect(
            x: anchorCenterX - (compactSize.width / 2.0),
            y: screenFrame.maxY - compactTopInset - compactSize.height,
            width: compactSize.width,
            height: compactSize.height
        )
    }

    var geometryModeLabel: String {
        switch (cutoutKind, shellStyle) {
        case (.bezelNotch, .bezelNotch):
            return "Notch"
        case (.bezelNotch, .dynamicIsland):
            return "Dynamic Island (Notch)"
        case (.dynamicIsland, .dynamicIsland):
            return "Dynamic Island · PROLED"
        case (.dynamicIsland, .bezelNotch):
            return "Classic Notch · PROLED"
        case (.none, .bezelNotch):
            return "Classic Notch"
        case (.none, .dynamicIsland):
            return "Dynamic Island"
        }
    }

    var geometryBadgeText: String {
        switch cutoutKind {
        case .bezelNotch:
            if let notch = hardwareNotchSize {
                return "Notch · \(Int(notch.width.rounded()))×\(Int(notch.height.rounded())) pt"
            }
            return "Notch"
        case .dynamicIsland:
            if let cutout = hardwareNotchSize {
                return "Dynamic Island · \(Int(cutout.width.rounded()))×\(Int(cutout.height.rounded())) pt"
            }
            return "Dynamic Island"
        case .none:
            return "Pill · \(Int(screenFrame.width.rounded()))×\(Int(screenFrame.height.rounded()))"
        }
    }
}

/// Pure value representation of an on-screen Quartz window for deterministic full-screen detection & tests.
struct OnScreenWindowInfo: Equatable, Sendable {
    let ownerPID: pid_t
    let ownerName: String
    let layer: Int
    let alpha: Double
    let bounds: CGRect
}

/// Pure screen selection and geometry calculator.
enum ScreenGeometryCalculator {
    private static let systemChromeWindowOwners: Set<String> = [
        "Dock",
        "Window Server",
        "Wallpaper",
        "Control Center",
        "Notification Center",
        "SystemUIServer",
        "Spotlight",
        "WindowManager",
        "ScreenSaverEngine",
        "loginwindow",
    ]

    /// Pure full-screen detector for both notched built-in displays and notchless external displays.
    /// - Detects full-bleed full-screen windows covering the entire display (`screenQuartzRect`, e.g.,
    ///   native/legacy IINA, VLC, games, presentations) across normal, floating, and presentation layers.
    /// - On notched displays (`safeAreaTop > 0.5`), also detects macOS's default below-the-notch native
    ///   full-screen layout (`y ≈ safeAreaTop`, `height ≈ frame.height - safeAreaTop`) when the top
    ///   `Window Server` menu bar window is absent (with an extra single-app guard if global menu bar
    ///   auto-hide is enabled).
    static func isScreenInFullScreen(
        screen: ScreenDescriptor,
        primaryScreenHeight: CGFloat,
        windows: [OnScreenWindowInfo],
        ownPID: pid_t,
        menuBarAlwaysAutoHidden: Bool = false
    ) -> Bool {
        let screenQuartzRect = CGRect(
            x: screen.frame.minX,
            y: primaryScreenHeight - screen.frame.maxY,
            width: screen.frame.width,
            height: screen.frame.height
        )
        let mainMenuLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
        let maxEligibleLayer = Int(CGWindowLevelForKey(.screenSaverWindow))
        let topStrip = CGRect(
            x: screenQuartzRect.minX,
            y: screenQuartzRect.minY,
            width: screenQuartzRect.width,
            height: max(36, screen.safeAreaTop + 4)
        )

        var menuBarWindowVisible = false
        var hasBelowNotchFullScreenWindow = false
        var normalAppPIDsOnScreen: Set<pid_t> = []

        for window in windows {
            if window.layer == mainMenuLayer,
               window.alpha > 0.01,
               window.bounds.height >= 18,
               window.bounds.intersects(topStrip) {
                menuBarWindowVisible = true
                continue
            }

            guard window.ownerPID != ownPID else { continue }
            guard window.alpha >= 0.9 else { continue }
            guard window.layer >= 0 && window.layer <= maxEligibleLayer else { continue }
            guard !systemChromeWindowOwners.contains(window.ownerName) else { continue }

            let bounds = window.bounds
            if window.layer == 0, bounds.intersects(screenQuartzRect), bounds.width >= 100, bounds.height >= 100 {
                normalAppPIDsOnScreen.insert(window.ownerPID)
            }

            // 1. Full-bleed full-screen window covering the entire screen (notched or notchless).
            if abs(bounds.minX - screenQuartzRect.minX) <= 2,
               abs(bounds.minY - screenQuartzRect.minY) <= 2,
               bounds.width >= screenQuartzRect.width - 2,
               bounds.height >= screenQuartzRect.height - 2 {
                return true
            }

            // 2. Notched display below-the-notch native/compat full-screen window (macOS hides the
            //    Menubar and sizes the window below `safeAreaTop` — 32..38 pt including 16:10 compat mode).
            if screen.safeAreaTop > 0.5 {
                let expectedTop = screenQuartzRect.minY + screen.safeAreaTop
                let expectedHeight = screenQuartzRect.height - screen.safeAreaTop
                if abs(bounds.minX - screenQuartzRect.minX) <= 2,
                   bounds.minY >= expectedTop - 2,
                   bounds.minY <= expectedTop + 8,
                   bounds.width >= screenQuartzRect.width - 2,
                   bounds.height >= expectedHeight - 8 {
                    hasBelowNotchFullScreenWindow = true
                }
            }
        }

        if hasBelowNotchFullScreenWindow && !menuBarWindowVisible {
            if menuBarAlwaysAutoHidden {
                return normalAppPIDsOnScreen.count <= 1
            }
            return true
        }

        return false
    }

    static let notchTopFlareCompact: CGFloat = 6
    static let fallbackCompactSize = CGSize(width: 148, height: 22)
    static let fallbackCompactTopInset: CGFloat = 2
    static let dynamicIslandTopInset: CGFloat = 5
    static let fallbackExpandedTopInset: CGFloat = 5
    static let windowHorizontalPadding: CGFloat = 24
    static let windowBottomPadding: CGFloat = 34
    static let dynamicIslandCutoutWidthThreshold: CGFloat = 130

    private struct DetectedCutout {
        let kind: DisplayCutoutKind
        let size: CGSize?
        let anchorCenterX: CGFloat
        let topGap: CGFloat
    }

    private static func isPROLEDDisplayName(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered.contains("proled") || lowered.contains("oled") || lowered.contains("tandem")
    }

    private static func detectCutout(for screen: ScreenDescriptor) -> DetectedCutout {
        if screen.safeAreaTop > 0.5 {
            if let left = screen.auxiliaryTopLeftArea,
               let right = screen.auxiliaryTopRightArea,
               right.minX > left.maxX {
                let cutoutWidth = right.minX - left.maxX
                let anchorCenterX = (left.maxX + right.minX) / 2.0
                let topGap = max(0, screen.frame.maxY - min(left.maxY, right.maxY))

                // 2026 MacBook Pro PROLED XDR displays expose either live pixels above the camera
                // cutout (`topGap > 0.5`) or a compact hole-punch/pill cutout (`cutoutWidth < 130`).
                if topGap > 0.5 || cutoutWidth < dynamicIslandCutoutWidthThreshold || (screen.isBuiltIn && isPROLEDDisplayName(screen.localizedName)) {
                    let cutoutHeight = max(20, min(screen.safeAreaTop, max(left.height, right.height)))
                    return DetectedCutout(
                        kind: .dynamicIsland,
                        size: CGSize(width: cutoutWidth, height: cutoutHeight),
                        anchorCenterX: anchorCenterX,
                        topGap: topGap
                    )
                }

                let notchHeight = max(24, screen.safeAreaTop)
                return DetectedCutout(
                    kind: .bezelNotch,
                    size: CGSize(width: cutoutWidth, height: notchHeight),
                    anchorCenterX: anchorCenterX,
                    topGap: 0
                )
            }

            if screen.isBuiltIn && isPROLEDDisplayName(screen.localizedName) {
                let cutoutHeight = max(20, min(28, screen.safeAreaTop - 6))
                return DetectedCutout(
                    kind: .dynamicIsland,
                    size: CGSize(width: 36, height: cutoutHeight),
                    anchorCenterX: screen.frame.midX,
                    topGap: dynamicIslandTopInset
                )
            }

            return DetectedCutout(
                kind: .bezelNotch,
                size: CGSize(width: 184, height: max(24, screen.safeAreaTop)),
                anchorCenterX: screen.frame.midX,
                topGap: 0
            )
        }

        if screen.isBuiltIn && isPROLEDDisplayName(screen.localizedName) {
            return DetectedCutout(
                kind: .dynamicIsland,
                size: CGSize(width: 36, height: 24),
                anchorCenterX: screen.frame.midX,
                topGap: dynamicIslandTopInset
            )
        }

        return DetectedCutout(
            kind: .none,
            size: nil,
            anchorCenterX: screen.frame.midX,
            topGap: 0
        )
    }

    static func resolveShellStyle(
        cutoutKind: DisplayCutoutKind,
        preference: IslandStylePreference
    ) -> IslandShellStyle {
        switch preference {
        case .automatic:
            switch cutoutKind {
            case .bezelNotch:
                return .bezelNotch
            case .dynamicIsland, .none:
                return .dynamicIsland
            }
        case .dynamicIsland:
            return .dynamicIsland
        case .classicNotch:
            return .bezelNotch
        }
    }

    static func selectScreen(
        from screens: [ScreenDescriptor],
        preference: DisplayPreference,
        mouseLocation: CGPoint?
    ) -> ScreenDescriptor? {
        guard !screens.isEmpty else { return nil }

        switch preference {
        case .builtInWithFallback:
            if let builtIn = screens.first(where: { $0.isBuiltIn }) {
                return builtIn
            }
            return screens.first(where: { $0.isPrimary }) ?? screens.first

        case .externalWithFallback:
            if let external = screens.first(where: { !$0.isBuiltIn }) {
                return external
            }
            return screens.first(where: { $0.isPrimary }) ?? screens.first

        case .mainDisplay:
            return screens.first(where: { $0.isPrimary }) ?? screens.first

        case .activeDisplay:
            if let mouseLocation,
               let hovered = screens.first(where: { $0.frame.contains(mouseLocation) }) {
                return hovered
            }
            return selectScreen(from: screens, preference: .builtInWithFallback, mouseLocation: nil)
        }
    }

    static func computeLayout(
        for screen: ScreenDescriptor,
        islandStyle: IslandStylePreference = .automatic
    ) -> IslandScreenLayout {
        let detected = detectCutout(for: screen)
        let cutoutKind = detected.kind
        let hasNotch = cutoutKind != .none
        let shellStyle = resolveShellStyle(cutoutKind: cutoutKind, preference: islandStyle)
        let maxAvailableWidth = max(240, screen.frame.width - 48)

        let anchorCenterX = detected.anchorCenterX
        let hardwareNotchSize = detected.size
        let compactSize: CGSize
        let compactTopInset: CGFloat
        let peekSize: CGSize
        let peekTopInset: CGFloat
        let expandedSize: CGSize
        let expandedTopInset: CGFloat
        let dropModeSize: CGSize
        let dropModeTopInset: CGFloat

        switch (cutoutKind, shellStyle) {
        case (.bezelNotch, .bezelNotch):
            let notchWidth = hardwareNotchSize?.width ?? 184
            let notchHeight = hardwareNotchSize?.height ?? max(24, screen.safeAreaTop)

            // Include top concave flares on both sides so the main body covers the hardware notch cleanly.
            let compactWidth = min(maxAvailableWidth, notchWidth + (notchTopFlareCompact * 2))
            compactSize = CGSize(width: compactWidth, height: notchHeight)
            compactTopInset = 0

            // Max horizontal peek envelope (exact physical notch height, widening sideways only).
            // Actual peek width adapts dynamically to track title / artist width up to this cap.
            let peekWidth = min(maxAvailableWidth, max(compactWidth + 348, 548))
            peekSize = CGSize(width: peekWidth, height: notchHeight)
            peekTopInset = 0

            let expandedWidth = min(maxAvailableWidth, 404)
            expandedSize = CGSize(width: expandedWidth, height: 204)
            expandedTopInset = 0

            dropModeSize = CGSize(width: expandedWidth, height: 184)
            dropModeTopInset = 0

        case (.bezelNotch, .dynamicIsland):
            let notchWidth = hardwareNotchSize?.width ?? 184
            let notchHeight = hardwareNotchSize?.height ?? max(24, screen.safeAreaTop)

            let compactWidth = min(maxAvailableWidth, notchWidth + 24)
            compactSize = CGSize(width: compactWidth, height: max(26, notchHeight - 4))
            compactTopInset = 4

            let peekWidth = min(maxAvailableWidth, max(notchWidth + 348, 548))
            peekSize = CGSize(width: peekWidth, height: max(30, notchHeight))
            peekTopInset = 2

            let expandedWidth = min(maxAvailableWidth, 404)
            expandedSize = CGSize(width: expandedWidth, height: 208)
            expandedTopInset = dynamicIslandTopInset

            dropModeSize = CGSize(width: expandedWidth, height: 190)
            dropModeTopInset = dynamicIslandTopInset

        case (.dynamicIsland, .dynamicIsland):
            let cutoutWidth = hardwareNotchSize?.width ?? 34
            let cutoutHeight = hardwareNotchSize?.height ?? 24
            let floatingInset = max(dynamicIslandTopInset, detected.topGap)
            let compactHeight = max(28, min(32, cutoutHeight + 4))

            let compactWidth = min(maxAvailableWidth, max(128, cutoutWidth + 76))
            compactSize = CGSize(width: compactWidth, height: compactHeight)
            compactTopInset = floatingInset

            let peekWidth = min(maxAvailableWidth, max(368, cutoutWidth + 360))
            peekSize = CGSize(width: peekWidth, height: max(34, compactHeight + 4))
            peekTopInset = floatingInset

            let expandedWidth = min(maxAvailableWidth, 404)
            expandedSize = CGSize(width: expandedWidth, height: 208)
            expandedTopInset = floatingInset

            dropModeSize = CGSize(width: expandedWidth, height: 192)
            dropModeTopInset = floatingInset

        case (.dynamicIsland, .bezelNotch):
            let cutoutWidth = hardwareNotchSize?.width ?? 34
            let cutoutHeight = hardwareNotchSize?.height ?? 24
            let bezelHeight = max(28, max(screen.safeAreaTop, cutoutHeight + 4))

            let compactWidth = min(maxAvailableWidth, max(128, cutoutWidth + 56))
            compactSize = CGSize(width: compactWidth, height: bezelHeight)
            compactTopInset = 0

            let peekWidth = min(maxAvailableWidth, max(420, cutoutWidth + 340))
            peekSize = CGSize(width: peekWidth, height: max(32, bezelHeight))
            peekTopInset = 0

            let expandedWidth = min(maxAvailableWidth, 404)
            expandedSize = CGSize(width: expandedWidth, height: 204)
            expandedTopInset = 0

            dropModeSize = CGSize(width: expandedWidth, height: 184)
            dropModeTopInset = 0

        case (.none, .dynamicIsland):
            compactSize = fallbackCompactSize
            compactTopInset = fallbackCompactTopInset

            let peekWidth = min(maxAvailableWidth, 368)
            peekSize = CGSize(width: peekWidth, height: 42)
            peekTopInset = fallbackExpandedTopInset

            let expandedWidth = min(maxAvailableWidth, 404)
            expandedSize = CGSize(width: expandedWidth, height: 192)
            expandedTopInset = fallbackExpandedTopInset

            dropModeSize = CGSize(width: expandedWidth, height: 174)
            dropModeTopInset = fallbackExpandedTopInset

        case (.none, .bezelNotch):
            compactSize = CGSize(width: 164, height: 26)
            compactTopInset = 0

            let peekWidth = min(maxAvailableWidth, 404)
            peekSize = CGSize(width: peekWidth, height: 34)
            peekTopInset = 0

            let expandedWidth = min(maxAvailableWidth, 404)
            expandedSize = CGSize(width: expandedWidth, height: 192)
            expandedTopInset = 0

            dropModeSize = CGSize(width: expandedWidth, height: 174)
            dropModeTopInset = 0
        }

        let maxIslandWidth = max(max(expandedSize.width, peekSize.width), dropModeSize.width)
        let windowWidth = min(screen.frame.width, maxIslandWidth + (windowHorizontalPadding * 2))
        let maxContentHeight = max(expandedTopInset + expandedSize.height, dropModeTopInset + dropModeSize.height)
        let windowHeight = maxContentHeight + windowBottomPadding

        let desiredMinX = anchorCenterX - (windowWidth / 2.0)
        let clampedMinX = min(
            max(desiredMinX, screen.frame.minX),
            max(screen.frame.minX, screen.frame.maxX - windowWidth)
        )
        let windowOriginY = screen.frame.maxY - windowHeight
        let windowFrame = CGRect(x: clampedMinX, y: windowOriginY, width: windowWidth, height: windowHeight)

        return IslandScreenLayout(
            displayID: screen.displayID,
            displayName: screen.localizedName,
            hasNotch: hasNotch,
            cutoutKind: cutoutKind,
            shellStyle: shellStyle,
            screenFrame: screen.frame,
            anchorCenterX: anchorCenterX,
            hardwareNotchSize: hardwareNotchSize,
            compactSize: compactSize,
            compactTopInset: compactTopInset,
            peekSize: peekSize,
            peekTopInset: peekTopInset,
            expandedSize: expandedSize,
            expandedTopInset: expandedTopInset,
            dropModeSize: dropModeSize,
            dropModeTopInset: dropModeTopInset,
            windowFrame: windowFrame
        )
    }

    /// Computes a content-length-aware horizontal peek size bounded cleanly inside `layout.peekSize`.
    /// Short titles expand only slightly past the camera cutout; longer titles widen smoothly up to the cap.
    static func contentAwarePeekSize(
        for layout: IslandScreenLayout,
        primaryText: String,
        secondaryText: String?,
        hasArtwork: Bool,
        isVolumePeek: Bool
    ) -> CGSize {
        let maxWidth = layout.peekSize.width
        let height = layout.peekSize.height

        if layout.hasPhysicalCutout {
            let centerGap = layout.centerCameraClearanceWidth
            let defaultMinWing: CGFloat = layout.cutoutKind == .dynamicIsland ? 74 : 86
            let maxWing = max(defaultMinWing, (maxWidth - centerGap) / 2.0)
            let minWing = min(defaultMinWing, maxWing)

            let primaryWidth = measureTextWidth(primaryText, fontSize: 11.5, weight: .semibold)
            let leadingIconWidth: CGFloat = hasArtwork ? 18 : 14
            let edgePad: CGFloat = layout.cutoutKind == .dynamicIsland ? 14 : 18
            // edge padding + icon + 7 gap + text + 8 inner cutout clearance
            let leftWingNeeded = edgePad + 15 + leadingIconWidth + primaryWidth

            let rightWingNeeded: CGFloat
            if isVolumePeek {
                // 8 inner gap + 56 level bar + 7 gap + 34 monospaced % + edge padding
                rightWingNeeded = edgePad + 105
            } else if let secondary = secondaryText, !secondary.isEmpty {
                let secondaryWidth = measureTextWidth(secondary, fontSize: 11.5, weight: .medium)
                // 8 inner gap + text + 7 gap + 6 dot + edge padding
                rightWingNeeded = edgePad + 21 + secondaryWidth
            } else {
                // 8 inner gap + 6 dot + edge padding
                rightWingNeeded = edgePad + 14
            }

            let wing = ceil(min(max(max(leftWingNeeded, rightWingNeeded), minWing), maxWing))
            let totalWidth = min(maxWidth, centerGap + (wing * 2))
            return CGSize(width: totalWidth, height: height)
        } else {
            let minWidth = min(216, maxWidth)
            if isVolumePeek {
                return CGSize(width: min(maxWidth, max(minWidth, 248)), height: height)
            }

            let primaryWidth = measureTextWidth(primaryText, fontSize: 12, weight: .semibold)
            let secondaryWidth = (secondaryText.map { measureTextWidth($0, fontSize: 10.5, weight: .regular) }) ?? 0
            // 10 leading + 26 artwork/icon + 10 spacing + text + 12 spacing + 6 dot + 10 trailing
            let needed = ceil(74 + max(primaryWidth, secondaryWidth))
            return CGSize(width: min(max(needed, minWidth), maxWidth), height: height)
        }
    }

    private static func measureTextWidth(_ text: String, fontSize: CGFloat, weight: NSFont.Weight) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        let size = (text as NSString).size(withAttributes: [.font: font])
        return ceil(size.width)
    }
}

/// Event-driven monitor for display topology, sleep/wake, lock/unlock, full-screen Spaces, and Reduce Motion.
/// Uses zero polling loops or timers.
@MainActor
final class ScreenGeometryMonitor {
    struct Callbacks {
        var onLayoutChanged: @MainActor (IslandScreenLayout?) -> Void
        var onSystemSleepChanged: @MainActor (Bool) -> Void
        var onScreenLockChanged: @MainActor (Bool) -> Void
        var onFullScreenChanged: @MainActor (Bool) -> Void
        var onReduceMotionChanged: @MainActor (Bool) -> Void
        var onReduceTransparencyChanged: @MainActor (Bool) -> Void
    }

    private let settings: SettingsStore
    private let callbacks: Callbacks
    private var defaultTokens: [NSObjectProtocol] = []
    private var workspaceTokens: [NSObjectProtocol] = []
    private var distributedTokens: [NSObjectProtocol] = []
    private var fullScreenFollowUpWorkItems: [DispatchWorkItem] = []

    private var lastLayout: IslandScreenLayout?
    private var lastFullScreenSuppressed: Bool = false
    private var lastReduceMotion: Bool = false
    private var lastReduceTransparency: Bool = false
    private var isStarted: Bool = false

    init(settings: SettingsStore, callbacks: Callbacks) {
        self.settings = settings
        self.callbacks = callbacks
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        let appCenter = NotificationCenter.default
        let wsCenter = NSWorkspace.shared.notificationCenter
        let distCenter = DistributedNotificationCenter.default()

        defaultTokens.append(
            appCenter.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshDisplayState(reason: "screenParameters")
                    self?.scheduleFullScreenFollowUpChecks(reason: "screenParameters")
                }
            }
        )

        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.callbacks.onSystemSleepChanged(true) }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.callbacks.onSystemSleepChanged(false)
                    self?.refreshDisplayState(reason: "didWake")
                }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.callbacks.onSystemSleepChanged(true) }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.callbacks.onSystemSleepChanged(false)
                    self?.refreshDisplayState(reason: "screensDidWake")
                }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.callbacks.onScreenLockChanged(true) }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.callbacks.onScreenLockChanged(false)
                    self?.refreshDisplayState(reason: "sessionActive")
                }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshDisplayState(reason: "activeSpaceChanged")
                    // Native macOS full-screen Space zoom animations take ~0.6–1.0s to settle;
                    // bounded one-shot re-checks catch the settled full-screen window without polling.
                    self?.scheduleFullScreenFollowUpChecks(reason: "activeSpaceChanged")
                }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleActiveApplicationChange() }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.didHideApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleNotchlessWindowLifecycleChange(reason: "appHidden") }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleNotchlessWindowLifecycleChange(reason: "appUnhidden") }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleNotchlessWindowLifecycleChange(reason: "appTerminated") }
            }
        )
        workspaceTokens.append(
            wsCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.refreshAccessibilityDisplayOptions() }
            }
        )

        // UNDOCUMENTED API: macOS DistributedNotificationCenter lock notifications.
        // Observed purely to suppress work and hide the island while the screen is locked.
        // Supplemented by public NSWorkspace session active/resign notifications above.
        distributedTokens.append(
            distCenter.addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.callbacks.onScreenLockChanged(true) }
            }
        )
        distributedTokens.append(
            distCenter.addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.callbacks.onScreenLockChanged(false)
                    self?.refreshDisplayState(reason: "screenUnlocked")
                }
            }
        )

        lastReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        lastReduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        callbacks.onReduceMotionChanged(lastReduceMotion)
        callbacks.onReduceTransparencyChanged(lastReduceTransparency)
        refreshDisplayState(reason: "startup")
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        cancelFullScreenFollowUpChecks()

        let appCenter = NotificationCenter.default
        for token in defaultTokens { appCenter.removeObserver(token) }
        defaultTokens.removeAll()

        let wsCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens { wsCenter.removeObserver(token) }
        workspaceTokens.removeAll()

        let distCenter = DistributedNotificationCenter.default()
        for token in distributedTokens { distCenter.removeObserver(token) }
        distributedTokens.removeAll()
    }

    /// Triggered by `AppCoordinator` when media playback starts, pauses, or switches player app,
    /// catching video players (e.g. IINA, VLC, browser video) that enter legacy/borderless full-screen
    /// without firing an app activation or Space transition notification.
    func notifyMediaActivityChanged() {
        guard isStarted, settings.hideInFullScreenOnNotchless else {
            return
        }
        refreshDisplayState(reason: "mediaActivity")
        scheduleFullScreenFollowUpChecks(reason: "mediaActivity")
    }

    func refreshDisplayState(reason: String) {
        let screens = NSScreen.screens
        let descriptors: [ScreenDescriptor] = screens.enumerated().map { index, screen in
            ScreenDescriptor(screen: screen, isPrimary: index == 0)
        }

        let mouseLocation: CGPoint? = settings.displayPreference == .activeDisplay ? NSEvent.mouseLocation : nil
        guard let selected = ScreenGeometryCalculator.selectScreen(
            from: descriptors,
            preference: settings.displayPreference,
            mouseLocation: mouseLocation
        ) else {
            if lastLayout != nil {
                lastLayout = nil
                callbacks.onLayoutChanged(nil)
            }
            cancelFullScreenFollowUpChecks()
            updateFullScreenSuppressed(false)
            return
        }

        let layout = ScreenGeometryCalculator.computeLayout(
            for: selected,
            islandStyle: settings.islandStylePreference
        )
        if layout != lastLayout {
            lastLayout = layout
            PerchLog.geometry.info(
                "Updated layout (\(reason, privacy: .public)): \(layout.displayName, privacy: .public), cutout=\(layout.cutoutKind.rawValue, privacy: .public), shell=\(layout.shellStyle.rawValue, privacy: .public)"
            )
            callbacks.onLayoutChanged(layout)
        }

        if !settings.hideInFullScreenOnNotchless {
            cancelFullScreenFollowUpChecks()
        }

        let shouldSuppressFullScreen = evaluateFullScreen(for: selected, primaryScreen: descriptors.first)
        updateFullScreenSuppressed(shouldSuppressFullScreen)
    }

    private func handleActiveApplicationChange() {
        guard settings.displayPreference == .activeDisplay || settings.hideInFullScreenOnNotchless else {
            return
        }
        refreshDisplayState(reason: "appActivated")
        scheduleFullScreenFollowUpChecks(reason: "appActivated")
    }

    private func handleNotchlessWindowLifecycleChange(reason: String) {
        guard settings.hideInFullScreenOnNotchless else {
            return
        }
        refreshDisplayState(reason: reason)
        scheduleFullScreenFollowUpChecks(reason: reason)
    }

    private func scheduleFullScreenFollowUpChecks(reason: String) {
        cancelFullScreenFollowUpChecks()
        guard isStarted, settings.hideInFullScreenOnNotchless else {
            return
        }

        let delays: [TimeInterval] = [0.35, 0.90, 1.60]
        for delay in delays {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isStarted, self.settings.hideInFullScreenOnNotchless else { return }
                self.refreshDisplayState(reason: "\(reason).settle")
            }
            fullScreenFollowUpWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func cancelFullScreenFollowUpChecks() {
        for item in fullScreenFollowUpWorkItems {
            item.cancel()
        }
        fullScreenFollowUpWorkItems.removeAll()
    }

    private func refreshAccessibilityDisplayOptions() {
        let currentMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if currentMotion != lastReduceMotion {
            lastReduceMotion = currentMotion
            callbacks.onReduceMotionChanged(currentMotion)
        }

        let currentTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        if currentTransparency != lastReduceTransparency {
            lastReduceTransparency = currentTransparency
            callbacks.onReduceTransparencyChanged(currentTransparency)
        }
    }

    private func updateFullScreenSuppressed(_ suppressed: Bool) {
        guard suppressed != lastFullScreenSuppressed else { return }
        lastFullScreenSuppressed = suppressed
        PerchLog.geometry.info(
            "Full-screen suppression changed: active=\(suppressed, privacy: .public) on \(self.lastLayout?.displayName ?? "none", privacy: .public)"
        )
        callbacks.onFullScreenChanged(suppressed)
    }

    private func evaluateFullScreen(for screen: ScreenDescriptor, primaryScreen: ScreenDescriptor?) -> Bool {
        guard settings.hideInFullScreenOnNotchless else {
            return false
        }

        // 1. Exact per-display native macOS Full-Screen Space check (space type == 4).
        //    Works identically on notched MacBooks and external monitors regardless of window bounds
        //    (32 pt, 37 pt, 38 pt, Split View, or temporarily hovered menu bar).
        if ManagedDisplaySpacesDetector.isDisplayInNativeFullScreenSpace(
            displayID: screen.displayID,
            isPrimary: screen.isPrimary
        ) {
            return true
        }

        // 2. Fallback: public CoreGraphics window geometry check for legacy / borderless full-screen
        //    players and games that cover the display without creating a separate macOS Space.
        guard let primaryHeight = primaryScreen?.frame.height,
              let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let menuBarAlwaysAutoHidden = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["_HIHideMenuBar"] as? Bool ?? false
        var windows: [OnScreenWindowInfo] = []
        windows.reserveCapacity(windowList.count)

        for info in windowList {
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            let pid = (info[kCGWindowOwnerPID as String] as? pid_t) ?? -1
            let owner = (info[kCGWindowOwnerName as String] as? String) ?? ""
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            windows.append(OnScreenWindowInfo(
                ownerPID: pid,
                ownerName: owner,
                layer: layer,
                alpha: alpha,
                bounds: bounds
            ))
        }

        return ScreenGeometryCalculator.isScreenInFullScreen(
            screen: screen,
            primaryScreenHeight: primaryHeight,
            windows: windows,
            ownPID: ownPID,
            menuBarAlwaysAutoHidden: menuBarAlwaysAutoHidden
        )
    }
}

/// Queries macOS WindowServer's per-display managed Space type (`CGSCopyManagedDisplaySpaces`)
/// dynamically via `dlsym` (zero permissions; fails closed to `false` if unavailable so public
/// CoreGraphics window detection acts as a fallback).
///
/// Space type `4` is macOS's native full-screen Space (including Split View full-screen).
enum ManagedDisplaySpacesDetector {
    static let nativeFullScreenSpaceType = 4

    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private struct ResolvedSymbols: @unchecked Sendable {
        let mainConnection: MainConnectionFn
        let copyManagedDisplaySpaces: CopyManagedDisplaySpacesFn
    }

    private static let symbols: ResolvedSymbols? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let mainSym = dlsym(handle, "CGSMainConnectionID"),
              let copySym = dlsym(handle, "CGSCopyManagedDisplaySpaces") else {
            return nil
        }
        return ResolvedSymbols(
            mainConnection: unsafeBitCast(mainSym, to: MainConnectionFn.self),
            copyManagedDisplaySpaces: unsafeBitCast(copySym, to: CopyManagedDisplaySpacesFn.self)
        )
    }()

    static func isDisplayInNativeFullScreenSpace(displayID: CGDirectDisplayID, isPrimary: Bool) -> Bool {
        guard let symbols,
              let uuidRef = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let displayUUID = CFUUIDCreateString(nil, uuidRef) as String?,
              let managedDisplays = symbols.copyManagedDisplaySpaces(symbols.mainConnection())?.takeRetainedValue() as? [[String: Any]] else {
            return false
        }
        return isDisplayInFullScreenSpace(
            displayUUID: displayUUID,
            isPrimary: isPrimary,
            managedDisplays: managedDisplays
        )
    }

    /// Pure, unit-testable evaluator over `CGSCopyManagedDisplaySpaces` dictionaries.
    static func isDisplayInFullScreenSpace(
        displayUUID: String,
        isPrimary: Bool,
        managedDisplays: [[String: Any]]
    ) -> Bool {
        let target = displayUUID.uppercased()
        for entry in managedDisplays {
            guard let identifier = entry["Display Identifier"] as? String else { continue }
            let matchesDisplay = identifier.uppercased() == target
                || (isPrimary && identifier.caseInsensitiveCompare("Main") == .orderedSame)
            guard matchesDisplay else { continue }

            if let currentSpace = entry["Current Space"] as? [String: Any],
               let spaceType = currentSpace["type"] as? Int {
                return spaceType == nativeFullScreenSpaceType
            }
        }
        return false
    }
}
