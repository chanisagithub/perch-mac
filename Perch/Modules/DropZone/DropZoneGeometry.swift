import CoreGraphics
import Foundation

/// Pure geometry calculations for drag-over activation, hysteresis exit, and drop-target hit testing.
/// Operates in AppKit global screen coordinates (bottom-left origin on primary display, matching `NSEvent.mouseLocation`).
enum DropZoneGeometry {
    /// Generous activation reach below the hardware notch so drop mode opens before the pointer
    /// dwells at the top pixel edge (reducing accidental macOS Mission Control activation).
    static let notchedVerticalReachBelowNotch: CGFloat = 58
    static let notchlessVerticalReachBelowPill: CGFloat = 72
    static let minimumActivationWidth: CGFloat = 320
    static let notchedWidthMargin: CGFloat = 120
    static let exitHysteresisPadding: CGFloat = 28

    /// Global screen rect that opens `.dropMode` when the pointer drags inside it in `.nearNotch` mode.
    static func activationRect(for layout: IslandScreenLayout) -> CGRect {
        let maxAllowedWidth = max(220, layout.screenFrame.width - 48)
        let width: CGFloat
        let height: CGFloat

        if layout.hasPhysicalCutout, let notch = layout.hardwareNotchSize {
            width = min(maxAllowedWidth, max(notch.width + notchedWidthMargin, minimumActivationWidth))
            height = layout.dropModeTopInset + notch.height + notchedVerticalReachBelowNotch
        } else {
            width = min(maxAllowedWidth, minimumActivationWidth)
            height = layout.compactTopInset + layout.compactSize.height + notchlessVerticalReachBelowPill
        }

        let desiredMinX = layout.anchorCenterX - (width / 2.0)
        let clampedMinX = min(
            max(desiredMinX, layout.screenFrame.minX),
            max(layout.screenFrame.minX, layout.screenFrame.maxX - width)
        )
        let originY = layout.screenFrame.maxY - height
        return CGRect(x: clampedMinX, y: originY, width: width, height: height)
    }

    /// Global screen rect of the visible island while `.dropMode` is active.
    static func activeDropIslandScreenRect(for layout: IslandScreenLayout) -> CGRect {
        let rectInWindow = layout.islandRectInWindow(for: .dropMode)
        guard !rectInWindow.isEmpty else { return .zero }
        return rectInWindow.offsetBy(dx: layout.windowFrame.minX, dy: layout.windowFrame.minY)
    }

    /// Global screen rect with hysteresis padding around the active drop island.
    /// Dragging outside this rect in `.nearNotch` mode collapses `.dropMode`.
    static func deactivationRect(for layout: IslandScreenLayout) -> CGRect {
        let islandRect = activeDropIslandScreenRect(for: layout)
        guard !islandRect.isEmpty else { return activationRect(for: layout) }

        let paddedMinX = max(layout.screenFrame.minX, islandRect.minX - exitHysteresisPadding)
        let paddedMaxX = min(layout.screenFrame.maxX, islandRect.maxX + exitHysteresisPadding)
        let paddedMinY = max(layout.screenFrame.minY, islandRect.minY - exitHysteresisPadding)
        let paddedMaxY = layout.screenFrame.maxY

        return CGRect(
            x: paddedMinX,
            y: paddedMinY,
            width: max(0, paddedMaxX - paddedMinX),
            height: max(0, paddedMaxY - paddedMinY)
        )
    }

    /// Constant-time point hit-test against the activation zone.
    @inline(__always)
    static func containsActivationPoint(_ point: CGPoint, in layout: IslandScreenLayout) -> Bool {
        activationRect(for: layout).contains(point)
    }

    /// Constant-time point hit-test against the deactivation zone.
    @inline(__always)
    static func containsDeactivationPoint(_ point: CGPoint, in layout: IslandScreenLayout) -> Bool {
        deactivationRect(for: layout).contains(point)
    }

    /// Resolves which drop target (`AirDrop` on left, `Shelf` on right) contains a point
    /// in the local coordinate space of the drop-mode destination view.
    static func target(atLocalPoint point: CGPoint, in bounds: CGRect) -> DropTarget? {
        guard !bounds.isEmpty, bounds.contains(point) else { return nil }
        return point.x < bounds.midX ? .airDrop : .shelf
    }

    /// Screen-coordinate frame of a specific drop target card, used to anchor the AirDrop panel animation.
    static func targetScreenFrame(for target: DropTarget, in layout: IslandScreenLayout) -> CGRect {
        let islandRect = activeDropIslandScreenRect(for: layout)
        guard !islandRect.isEmpty else { return layout.hoverTriggerFrame }

        let topClearance = layout.dropModeTopClearance
        let horizontalInset: CGFloat = layout.cutoutKind == .bezelNotch ? 22 : 18
        let bottomInset: CGFloat = 14
        let gap: CGFloat = 10

        let contentWidth = max(40, islandRect.width - (horizontalInset * 2))
        let contentHeight = max(40, islandRect.height - topClearance - bottomInset)
        let cardWidth = max(20, (contentWidth - gap) / 2.0)

        let cardX: CGFloat = (target == .airDrop)
            ? (islandRect.minX + horizontalInset)
            : (islandRect.minX + horizontalInset + cardWidth + gap)
        let cardY = islandRect.minY + bottomInset

        return CGRect(x: cardX, y: cardY, width: cardWidth, height: contentHeight)
    }

    /// Screen-coordinate frame for the transient transparent anchor window returned from
    /// `sharingService(_:sourceWindowForShareItems:sharingContentScope:)`.
    ///
    /// Live verification on macOS 27.2.1 showed that returning `IslandWindow` directly (pinned flush
    /// to the top bezel at `height = 238`) causes macOS to center its 260 pt AirDrop sheet vertically
    /// over `IslandWindow`, clipping the top of the sheet off-screen (`y = -11`) behind the notch.
    /// Anchoring to a transient `.floating` window positioned cleanly below the menu bar / notch
    /// keeps the entire AirDrop panel unclipped, centered below the island on the active display,
    /// and above all regular application windows (`layer = 3`).
    static func airDropAnchorFrame(for layout: IslandScreenLayout) -> CGRect {
        let width: CGFloat = min(440, max(320, layout.screenFrame.width - 48))
        let height: CGFloat = min(300, max(260, layout.screenFrame.height - 96))
        let topClearance: CGFloat = layout.hasPhysicalCutout
            ? max(32, layout.hardwareNotchSize?.height ?? 32) + layout.dropModeTopInset + 18
            : layout.compactTopInset + layout.compactSize.height + 26

        let desiredMinX = layout.anchorCenterX - (width / 2.0)
        let clampedMinX = min(
            max(desiredMinX, layout.screenFrame.minX + 16),
            max(layout.screenFrame.minX, layout.screenFrame.maxX - width - 16)
        )
        let desiredMinY = layout.screenFrame.maxY - topClearance - height
        let clampedMinY = max(layout.screenFrame.minY + 16, desiredMinY)
        return CGRect(x: clampedMinX, y: clampedMinY, width: width, height: height)
    }
}
