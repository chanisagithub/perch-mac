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
}
