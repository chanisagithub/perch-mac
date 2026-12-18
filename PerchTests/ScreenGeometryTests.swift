import CoreGraphics
import XCTest
@testable import Perch

final class ScreenGeometryTests: XCTestCase {
    private let notchedBuiltIn = ScreenDescriptor(
        displayID: 1,
        localizedName: "Built-in Retina Display",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
        safeAreaTop: 32,
        auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 664, height: 32),
        auxiliaryTopRightArea: CGRect(x: 848, y: 950, width: 664, height: 32),
        isBuiltIn: true,
        isPrimary: true,
        backingScaleFactor: 2.0
    )

    private let externalNotchless = ScreenDescriptor(
        displayID: 2,
        localizedName: "MSI MP251",
        frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 1512, y: 0, width: 1920, height: 1055),
        safeAreaTop: 0,
        auxiliaryTopLeftArea: nil,
        auxiliaryTopRightArea: nil,
        isBuiltIn: false,
        isPrimary: false,
        backingScaleFactor: 1.0
    )

    func testNotchedScreenDetectsExactHardwareNotchGeometry() {
        let layout = ScreenGeometryCalculator.computeLayout(for: notchedBuiltIn)

        XCTAssertTrue(layout.hasNotch)
        XCTAssertEqual(layout.cutoutKind, .bezelNotch)
        XCTAssertEqual(layout.shellStyle, .bezelNotch)
        XCTAssertTrue(layout.isBezelAttachedShell)
        XCTAssertEqual(layout.hardwareNotchSize, CGSize(width: 184, height: 32))
        XCTAssertEqual(layout.anchorCenterX, 756, accuracy: 0.01)
        XCTAssertEqual(layout.compactTopInset, 0)
        XCTAssertEqual(layout.windowFrame.maxY, notchedBuiltIn.frame.maxY, accuracy: 0.01)

        // Compact idle width = hardware notch + 2 * top flare
        XCTAssertEqual(layout.compactSize(hasActiveEvent: false).width, 196, accuracy: 0.01)
        // Compact active width extends symmetrical wings around the physical notch
        XCTAssertGreaterThan(layout.compactSize(hasActiveEvent: true).width, layout.compactSize(hasActiveEvent: false).width)

        let compactRect = layout.islandRectInWindow(for: .compact, hasActiveEvent: false)
        XCTAssertEqual(compactRect.maxY, layout.windowFrame.height, accuracy: 0.01)
        XCTAssertEqual(compactRect.midX, layout.windowFrame.width / 2.0, accuracy: 0.01)

        // Collapsed hover sensor must stay strictly inside the hardware notch and never overlap side menu bars.
        XCTAssertEqual(layout.hoverTriggerFrame.minX, 664, accuracy: 0.01)
        XCTAssertEqual(layout.hoverTriggerFrame.maxX, 848, accuracy: 0.01)
        XCTAssertEqual(layout.hoverTriggerFrame.height, 32, accuracy: 0.01)
        XCTAssertFalse(layout.hoverTriggerFrame.intersects(notchedBuiltIn.auxiliaryTopLeftArea!))
        XCTAssertFalse(layout.hoverTriggerFrame.intersects(notchedBuiltIn.auxiliaryTopRightArea!))

        // Horizontal peek must leave readable wings on both sides of the physical notch,
        // keep exact hardware notch height, and fit inside the window.
        let wingWidthEachSide = (layout.peekSize.width - 184) / 2.0
        XCTAssertGreaterThanOrEqual(wingWidthEachSide, 150)
        XCTAssertLessThanOrEqual(layout.peekSize.width, layout.windowFrame.width)
        XCTAssertEqual(layout.peekSize.height, layout.hardwareNotchSize?.height)
    }

    func testNotchlessScreenProducesCenteredFallbackPill() {
        let layout = ScreenGeometryCalculator.computeLayout(for: externalNotchless)

        XCTAssertFalse(layout.hasNotch)
        XCTAssertEqual(layout.cutoutKind, .none)
        XCTAssertEqual(layout.shellStyle, .dynamicIsland)
        XCTAssertTrue(layout.isFloatingDynamicIslandShell)
        XCTAssertNil(layout.hardwareNotchSize)
        XCTAssertEqual(layout.anchorCenterX, externalNotchless.frame.midX, accuracy: 0.01)
        XCTAssertGreaterThan(layout.compactTopInset, 0)
        XCTAssertEqual(layout.windowFrame.maxY, externalNotchless.frame.maxY, accuracy: 0.01)

        let compactRect = layout.islandRectInWindow(for: .compact)
        XCTAssertEqual(compactRect.size, ScreenGeometryCalculator.fallbackCompactSize)
        XCTAssertEqual(compactRect.maxY, layout.windowFrame.height - layout.compactTopInset, accuracy: 0.01)
    }

    func testMultiDisplaySelectionAndClamshellFallback() {
        let screens = [notchedBuiltIn, externalNotchless]

        // Open MacBook picks built-in display.
        let builtInChoice = ScreenGeometryCalculator.selectScreen(
            from: screens,
            preference: .builtInWithFallback,
            mouseLocation: CGPoint(x: 2000, y: 500)
        )
        XCTAssertEqual(builtInChoice?.displayID, notchedBuiltIn.displayID)

        // Clamshell mode (only external display online) falls back to external display.
        let externalPrimary = ScreenDescriptor(
            displayID: 2,
            localizedName: "MSI MP251",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055),
            safeAreaTop: 0,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil,
            isBuiltIn: false,
            isPrimary: true,
            backingScaleFactor: 1.0
        )
        let clamshellChoice = ScreenGeometryCalculator.selectScreen(
            from: [externalPrimary],
            preference: .builtInWithFallback,
            mouseLocation: nil
        )
        XCTAssertEqual(clamshellChoice?.displayID, externalPrimary.displayID)

        // External preference picks notchless external display while built-in is also open.
        let externalChoice = ScreenGeometryCalculator.selectScreen(
            from: screens,
            preference: .externalWithFallback,
            mouseLocation: nil
        )
        XCTAssertEqual(externalChoice?.displayID, externalNotchless.displayID)

        // Active display follows mouse location.
        let activeChoice = ScreenGeometryCalculator.selectScreen(
            from: screens,
            preference: .activeDisplay,
            mouseLocation: CGPoint(x: 2200, y: 500)
        )
        XCTAssertEqual(activeChoice?.displayID, externalNotchless.displayID)
    }

    func testContentAwarePeekWidthScalesWithTrackLengthAndRespectsBounds() {
        let notchedLayout = ScreenGeometryCalculator.computeLayout(for: notchedBuiltIn)

        let shortPeek = ScreenGeometryCalculator.contentAwarePeekSize(
            for: notchedLayout,
            primaryText: "Halo",
            secondaryText: "SZA",
            hasArtwork: true,
            isVolumePeek: false
        )
        let mediumPeek = ScreenGeometryCalculator.contentAwarePeekSize(
            for: notchedLayout,
            primaryText: "Bohemian Rhapsody",
            secondaryText: "Queen",
            hasArtwork: true,
            isVolumePeek: false
        )
        let veryLongPeek = ScreenGeometryCalculator.contentAwarePeekSize(
            for: notchedLayout,
            primaryText: "A Very Long Track Title That Should Cap Cleanly Before Crowding Menu Bar Icons",
            secondaryText: "An Equally Long Artist Name",
            hasArtwork: true,
            isVolumePeek: false
        )

        // Height must stay locked to the physical hardware notch height across all lengths.
        XCTAssertEqual(shortPeek.height, notchedLayout.hardwareNotchSize?.height)
        XCTAssertEqual(mediumPeek.height, notchedLayout.hardwareNotchSize?.height)
        XCTAssertEqual(veryLongPeek.height, notchedLayout.hardwareNotchSize?.height)

        // Short tracks stay compact; medium tracks expand to fit; very long tracks cap cleanly.
        XCTAssertLessThan(shortPeek.width, mediumPeek.width)
        XCTAssertLessThan(mediumPeek.width, veryLongPeek.width)
        XCTAssertEqual(veryLongPeek.width, notchedLayout.peekSize.width)
        XCTAssertLessThanOrEqual(veryLongPeek.width, notchedLayout.windowFrame.width)

        // Notchless floating pill also adapts proportionally within its cap.
        let notchlessLayout = ScreenGeometryCalculator.computeLayout(for: externalNotchless)
        let shortPill = ScreenGeometryCalculator.contentAwarePeekSize(
            for: notchlessLayout,
            primaryText: "Halo",
            secondaryText: "SZA",
            hasArtwork: true,
            isVolumePeek: false
        )
        let longPill = ScreenGeometryCalculator.contentAwarePeekSize(
            for: notchlessLayout,
            primaryText: "A Very Long Track Title That Should Cap Cleanly On External Displays",
            secondaryText: "Artist",
            hasArtwork: true,
            isVolumePeek: false
        )
        XCTAssertLessThan(shortPill.width, longPill.width)
        XCTAssertEqual(longPill.width, notchlessLayout.peekSize.width)
    }

    func testFullScreenDetectionOnSecondaryAndBuiltInDisplaysHandlesNativeAndLegacyPlayers() {
        // Matches real dual-monitor geometry: Built-in 1512x982 + secondary MSI MP251 at (1512, 399, 1920, 1080)
        // Quartz bounds for secondary screen: (1512, 982 - 1479 = -497, 1920, 1080)
        let secondaryOffsetScreen = ScreenDescriptor(
            displayID: 2,
            localizedName: "MSI MP251",
            frame: CGRect(x: 1512, y: 399, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 1512, y: 399, width: 1920, height: 1050),
            safeAreaTop: 0,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil,
            isBuiltIn: false,
            isPrimary: false,
            backingScaleFactor: 1.0
        )
        let primaryHeight: CGFloat = 982
        let ownPID: pid_t = 9999

        // Normal maximized windows (below the 30 pt menu bar) must NOT hide the pill.
        let normalDesktopWindows = [
            OnScreenWindowInfo(ownerPID: 100, ownerName: "Window Server", layer: 24, alpha: 1.0, bounds: CGRect(x: 1512, y: -497, width: 1920, height: 30)),
            OnScreenWindowInfo(ownerPID: 201, ownerName: "Google Chrome", layer: 0, alpha: 1.0, bounds: CGRect(x: 1512, y: -467, width: 1920, height: 1050)),
            OnScreenWindowInfo(ownerPID: 202, ownerName: "Discord", layer: 0, alpha: 1.0, bounds: CGRect(x: 1512, y: -467, width: 1920, height: 1050)),
            OnScreenWindowInfo(ownerPID: 203, ownerName: "IINA", layer: 0, alpha: 0.0, bounds: CGRect(x: 1512, y: -497, width: 1920, height: 1080)),
        ]
        XCTAssertFalse(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: secondaryOffsetScreen,
                primaryScreenHeight: primaryHeight,
                windows: normalDesktopWindows,
                ownPID: ownPID
            ),
            "Normal maximized windows and invisible alpha=0 helpers must not suppress the pill"
        )

        // Native full-screen IINA covering exact secondary screen bounds hides the pill.
        let iinaNativeFullScreen = [
            OnScreenWindowInfo(ownerPID: ownPID, ownerName: "Perch", layer: 27, alpha: 1.0, bounds: CGRect(x: 2254, y: -497, width: 436, height: 226)),
            OnScreenWindowInfo(ownerPID: 203, ownerName: "IINA", layer: 0, alpha: 0.0, bounds: CGRect(x: 1512, y: -541, width: 1920, height: 44)),
            OnScreenWindowInfo(ownerPID: 203, ownerName: "IINA", layer: 0, alpha: 1.0, bounds: CGRect(x: 1512, y: -497, width: 1920, height: 1080)),
        ]
        XCTAssertTrue(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: secondaryOffsetScreen,
                primaryScreenHeight: primaryHeight,
                windows: iinaNativeFullScreen,
                ownPID: ownPID
            ),
            "Native full-screen IINA on secondary notchless display must hide the pill"
        )

        // Legacy/presentation full-screen player (layer above normal, even while Menubar window remains in list) hides the pill.
        let iinaLegacyFullScreen = [
            OnScreenWindowInfo(ownerPID: 100, ownerName: "Window Server", layer: 24, alpha: 1.0, bounds: CGRect(x: 1512, y: -497, width: 1920, height: 30)),
            OnScreenWindowInfo(ownerPID: 203, ownerName: "IINA", layer: 25, alpha: 1.0, bounds: CGRect(x: 1512, y: -497, width: 1920, height: 1080)),
        ]
        XCTAssertTrue(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: secondaryOffsetScreen,
                primaryScreenHeight: primaryHeight,
                windows: iinaLegacyFullScreen,
                ownPID: ownPID
            ),
            "Legacy or elevated-layer full-screen player must hide the pill even if Menubar window is still reported"
        )

        // Translucent overlay or system chrome windows must never trigger suppression.
        let translucentAndChromeWindows = [
            OnScreenWindowInfo(ownerPID: 301, ownerName: "Wallpaper", layer: 0, alpha: 1.0, bounds: CGRect(x: 1512, y: -497, width: 1920, height: 1080)),
            OnScreenWindowInfo(ownerPID: 302, ownerName: "ScreenDimmer", layer: 20, alpha: 0.25, bounds: CGRect(x: 1512, y: -497, width: 1920, height: 1080)),
        ]
        XCTAssertFalse(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: secondaryOffsetScreen,
                primaryScreenHeight: primaryHeight,
                windows: translucentAndChromeWindows,
                ownPID: ownPID
            )
        )

        // Built-in notched Retina display: regular desktop with maximized apps + visible Menubar must stay active.
        let builtInRegularDesktop = [
            OnScreenWindowInfo(ownerPID: 100, ownerName: "Window Server", layer: 24, alpha: 1.0, bounds: CGRect(x: 0, y: 0, width: 1512, height: 33)),
            OnScreenWindowInfo(ownerPID: 204, ownerName: "Antigravity IDE", layer: 0, alpha: 1.0, bounds: CGRect(x: 0, y: 33, width: 1512, height: 949)),
            OnScreenWindowInfo(ownerPID: 205, ownerName: "Acrobat", layer: 0, alpha: 1.0, bounds: CGRect(x: 0, y: 33, width: 1512, height: 949)),
        ]
        XCTAssertFalse(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: notchedBuiltIn,
                primaryScreenHeight: primaryHeight,
                windows: builtInRegularDesktop,
                ownPID: ownPID
            ),
            "Normal maximized windows below the menu bar on the built-in Retina display must NOT suppress Perch"
        )

        // Built-in notched display: full-bleed full-screen video (covering notch strip too) hides Perch & previews.
        let builtInFullBleed = [
            OnScreenWindowInfo(ownerPID: 203, ownerName: "IINA", layer: 0, alpha: 1.0, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982)),
        ]
        XCTAssertTrue(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: notchedBuiltIn,
                primaryScreenHeight: primaryHeight,
                windows: builtInFullBleed,
                ownPID: ownPID
            ),
            "Full-bleed full-screen video on built-in Retina display must hide Perch and previews"
        )

        // Built-in notched display: below-the-notch native macOS full-screen Space (Menubar hidden) hides Perch & previews.
        let builtInBelowNotchNativeFullScreen = [
            OnScreenWindowInfo(ownerPID: 203, ownerName: "IINA", layer: 0, alpha: 1.0, bounds: CGRect(x: 0, y: 32, width: 1512, height: 950)),
        ]
        XCTAssertTrue(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: notchedBuiltIn,
                primaryScreenHeight: primaryHeight,
                windows: builtInBelowNotchNativeFullScreen,
                ownPID: ownPID
            ),
            "Below-the-notch native full-screen Space on built-in Retina display must hide Perch and previews"
        )

        // Built-in notched display: 16:10 below-camera compatibility full-screen (37-38 pt top inset) also hides Perch.
        let builtInCompatBelowNotchFullScreen = [
            OnScreenWindowInfo(ownerPID: 203, ownerName: "IINA", layer: 0, alpha: 1.0, bounds: CGRect(x: 0, y: 38, width: 1512, height: 944)),
        ]
        XCTAssertTrue(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: notchedBuiltIn,
                primaryScreenHeight: primaryHeight,
                windows: builtInCompatBelowNotchFullScreen,
                ownPID: ownPID
            ),
            "16:10 below-camera compatibility full-screen on built-in Retina display must hide Perch and previews"
        )

        // Built-in notched display with global auto-hide Menubar and multiple normal desktop windows must NOT hide Perch.
        let builtInAutoHideMenuBarDesktop = [
            OnScreenWindowInfo(ownerPID: 204, ownerName: "Antigravity IDE", layer: 0, alpha: 1.0, bounds: CGRect(x: 0, y: 32, width: 1512, height: 950)),
            OnScreenWindowInfo(ownerPID: 205, ownerName: "Finder", layer: 0, alpha: 1.0, bounds: CGRect(x: 180, y: 100, width: 1100, height: 700)),
        ]
        XCTAssertFalse(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: notchedBuiltIn,
                primaryScreenHeight: primaryHeight,
                windows: builtInAutoHideMenuBarDesktop,
                ownPID: ownPID,
                menuBarAlwaysAutoHidden: true
            ),
            "Regular desktop with global auto-hide menu bar and multiple apps must not falsely trigger full-screen suppression"
        )
    }

    func testManagedDisplaySpacesDetectorIdentifiesFullScreenPerDisplay() {
        let managedDisplays: [[String: Any]] = [
            [
                "Display Identifier": "37D8832A-2D66-02CA-B9F7-8F30A301B230",
                "Current Space": ["type": 4, "id64": 1132],
            ],
            [
                "Display Identifier": "DC71A818-4A93-4277-8856-A72E3059861D",
                "Current Space": ["type": 0, "id64": 3],
            ],
        ]

        XCTAssertTrue(
            ManagedDisplaySpacesDetector.isDisplayInFullScreenSpace(
                displayUUID: "37D8832A-2D66-02CA-B9F7-8F30A301B230",
                isPrimary: true,
                managedDisplays: managedDisplays
            )
        )
        XCTAssertFalse(
            ManagedDisplaySpacesDetector.isDisplayInFullScreenSpace(
                displayUUID: "DC71A818-4A93-4277-8856-A72E3059861D",
                isPrimary: false,
                managedDisplays: managedDisplays
            )
        )

        // Single-Space ("Main") fallback on primary display when Displays Have Separate Spaces is off.
        let singleSpaceDisplays: [[String: Any]] = [
            [
                "Display Identifier": "Main",
                "Current Space": ["type": 4],
            ],
        ]
        XCTAssertTrue(
            ManagedDisplaySpacesDetector.isDisplayInFullScreenSpace(
                displayUUID: "37D8832A-2D66-02CA-B9F7-8F30A301B230",
                isPrimary: true,
                managedDisplays: singleSpaceDisplays
            )
        )
    }

    func testProledXDR2026HolePunchAndFloatingCutoutDisplaysAdaptAutomatically() {
        // 1. 2026 MacBook Pro PROLED XDR with compact hole-punch camera cutout (36 pt wide)
        //    and live display pixels above the cutout (topGap = 6 pt).
        let proledWithTopGap = ScreenDescriptor(
            displayID: 10,
            localizedName: "Built-in PROLED XDR Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 944, width: 738, height: 32),
            auxiliaryTopRightArea: CGRect(x: 774, y: 944, width: 738, height: 32),
            isBuiltIn: true,
            isPrimary: true,
            backingScaleFactor: 2.0
        )

        let gapLayout = ScreenGeometryCalculator.computeLayout(for: proledWithTopGap)
        XCTAssertTrue(gapLayout.hasPhysicalCutout)
        XCTAssertEqual(gapLayout.cutoutKind, .dynamicIsland)
        XCTAssertEqual(gapLayout.shellStyle, .dynamicIsland)
        XCTAssertTrue(gapLayout.isFloatingDynamicIslandShell)
        XCTAssertFalse(gapLayout.isBezelAttachedShell)
        XCTAssertEqual(gapLayout.anchorCenterX, 756, accuracy: 0.01)
        XCTAssertEqual(gapLayout.compactTopInset, 6, accuracy: 0.01)
        XCTAssertEqual(gapLayout.expandedTopInset, 6, accuracy: 0.01)
        XCTAssertGreaterThan(gapLayout.compactSize(hasActiveEvent: true).width, gapLayout.compactSize.width)
        XCTAssertGreaterThanOrEqual(gapLayout.centerCameraClearanceWidth, 36)
        XCTAssertGreaterThanOrEqual(gapLayout.expandedTopClearance, 22)

        // Content-aware peek wraps symmetrically around the compact camera cutout without widening to 184 pt.
        let shortPeek = ScreenGeometryCalculator.contentAwarePeekSize(
            for: gapLayout,
            primaryText: "Halo",
            secondaryText: "SZA",
            hasArtwork: true,
            isVolumePeek: false
        )
        XCTAssertLessThan(shortPeek.width, 320)
        XCTAssertEqual(shortPeek.height, gapLayout.peekSize.height)

        // 2. 2026 MacBook Pro with narrow hole-punch cutout flush in safeAreaTop (no topGap reported in aux areas).
        let proledFlushSafeArea = ScreenDescriptor(
            displayID: 11,
            localizedName: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleFrame: CGRect(x: 0, y: 0, width: 1728, height: 1081),
            safeAreaTop: 36,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 1081, width: 842, height: 36),
            auxiliaryTopRightArea: CGRect(x: 886, y: 1081, width: 842, height: 36),
            isBuiltIn: true,
            isPrimary: true,
            backingScaleFactor: 2.0
        )

        let flushLayout = ScreenGeometryCalculator.computeLayout(for: proledFlushSafeArea)
        XCTAssertEqual(flushLayout.cutoutKind, .dynamicIsland)
        XCTAssertEqual(flushLayout.shellStyle, .dynamicIsland)
        XCTAssertEqual(flushLayout.hardwareNotchSize?.width ?? 0, 44, accuracy: 0.01)
        XCTAssertEqual(flushLayout.compactTopInset, ScreenGeometryCalculator.dynamicIslandTopInset, accuracy: 0.01)
        XCTAssertEqual(flushLayout.expandedTopInset, ScreenGeometryCalculator.dynamicIslandTopInset, accuracy: 0.01)

        // Full-screen detection still suppresses Perch on PROLED XDR displays (below safeAreaTop and full-bleed).
        XCTAssertTrue(
            ScreenGeometryCalculator.isScreenInFullScreen(
                screen: proledWithTopGap,
                primaryScreenHeight: proledWithTopGap.frame.height,
                windows: [
                    OnScreenWindowInfo(ownerPID: 200, ownerName: "IINA", layer: 0, alpha: 1.0, bounds: CGRect(x: 0, y: 38, width: 1512, height: 944)),
                ],
                ownPID: 9999
            )
        )
    }

    func testIslandStylePreferenceOverridesShellGeometrySafely() {
        // Forcing Dynamic Island style on a classic 2021-2025 notched MacBook keeps physical cutout clearance
        // and keeps collapsed hover trigger strictly inside the hardware notch.
        let forcedIslandOnNotch = ScreenGeometryCalculator.computeLayout(
            for: notchedBuiltIn,
            islandStyle: .dynamicIsland
        )
        XCTAssertEqual(forcedIslandOnNotch.cutoutKind, .bezelNotch)
        XCTAssertEqual(forcedIslandOnNotch.shellStyle, .dynamicIsland)
        XCTAssertTrue(forcedIslandOnNotch.isFloatingDynamicIslandShell)
        XCTAssertEqual(forcedIslandOnNotch.expandedTopInset, ScreenGeometryCalculator.dynamicIslandTopInset, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(
            forcedIslandOnNotch.expandedTopInset + forcedIslandOnNotch.expandedTopClearance,
            32
        )
        XCTAssertEqual(forcedIslandOnNotch.hoverTriggerFrame.width, 184, accuracy: 0.01)
        XCTAssertFalse(forcedIslandOnNotch.hoverTriggerFrame.intersects(notchedBuiltIn.auxiliaryTopLeftArea!))
        XCTAssertFalse(forcedIslandOnNotch.hoverTriggerFrame.intersects(notchedBuiltIn.auxiliaryTopRightArea!))

        // Forcing Classic Notch on a notchless display attaches flush to top bezel (topInset = 0).
        let forcedNotchOnExternal = ScreenGeometryCalculator.computeLayout(
            for: externalNotchless,
            islandStyle: .classicNotch
        )
        XCTAssertEqual(forcedNotchOnExternal.cutoutKind, .none)
        XCTAssertEqual(forcedNotchOnExternal.shellStyle, .bezelNotch)
        XCTAssertTrue(forcedNotchOnExternal.isBezelAttachedShell)
        XCTAssertEqual(forcedNotchOnExternal.compactTopInset, 0)
        XCTAssertEqual(forcedNotchOnExternal.expandedTopInset, 0)
    }
}
