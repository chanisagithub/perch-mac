import AppKit
import SwiftUI

/// Owns `IslandWindow`, `HoverTriggerWindow`, and `PassthroughContainerView`.
/// Acts as the single choke point for click-through, `NSDraggingDestination` registration,
/// hover-trigger visibility, and full-screen Space collection behavior.
@MainActor
final class IslandWindowController {
    struct Callbacks {
        var onCompactHoverChanged: @MainActor (Bool) -> Void
        var onExpandedHoverChanged: @MainActor (Bool) -> Void
        var dropDestination: DropDestinationView.Callbacks
    }

    private var islandWindow: IslandWindow?
    private var hoverTriggerWindow: HoverTriggerWindow?
    private var containerView: PassthroughContainerView<IslandRootView>?

    func ensureWindows(
        for layout: IslandScreenLayout,
        viewModel: IslandViewModel,
        allowInFullScreen: Bool,
        callbacks: Callbacks
    ) {
        if let islandWindow {
            islandWindow.setAllowedInFullScreen(allowInFullScreen)
            islandWindow.applyScreenFrame(layout.windowFrame)
        } else {
            let panel = IslandWindow(contentRect: layout.windowFrame, allowInFullScreen: allowInFullScreen)
            let rootView = IslandRootView(model: viewModel)
            let container = PassthroughContainerView(
                rootView: rootView,
                frame: NSRect(origin: .zero, size: layout.windowFrame.size)
            )
            container.onHoverChanged = callbacks.onExpandedHoverChanged
            container.dropDestinationCallbacks = callbacks.dropDestination

            panel.contentView = container
            panel.orderFrontRegardless()

            self.islandWindow = panel
            self.containerView = container
        }

        if let hoverTriggerWindow {
            hoverTriggerWindow.setAllowedInFullScreen(allowInFullScreen)
        } else {
            let trigger = HoverTriggerWindow(contentRect: layout.hoverTriggerFrame, allowInFullScreen: allowInFullScreen)
            trigger.onHoverChanged = callbacks.onCompactHoverChanged
            self.hoverTriggerWindow = trigger
        }
    }

    func setAllowedInFullScreen(_ allowed: Bool) {
        islandWindow?.setAllowedInFullScreen(allowed)
        hoverTriggerWindow?.setAllowedInFullScreen(allowed)
    }

    func hideForMissingScreen() {
        islandWindow?.orderOut(nil)
        hoverTriggerWindow?.updateTrigger(frame: .zero, active: false)
    }

    func sync(
        layout: IslandScreenLayout?,
        snapshot: IslandStateSnapshot,
        defaultAllowInFullScreen: Bool
    ) {
        guard let layout,
              let islandWindow,
              let containerView,
              let hoverTriggerWindow else { return }

        switch snapshot.presentation {
        case .hidden:
            islandWindow.setAllowedInFullScreen(defaultAllowInFullScreen)
            containerView.updateInteractiveArea(interactiveRect: .zero, trackingRect: .zero, isSuppressed: true, isDropMode: false)
            if islandWindow.isVisible {
                islandWindow.orderOut(nil)
            }
            hoverTriggerWindow.updateTrigger(frame: layout.hoverTriggerFrame, active: false)

        case .compact, .peek:
            // Keep IslandWindow completely click-through while collapsed or peeking so every
            // menu bar item and app window outside the physical notch / pill stays clickable.
            islandWindow.setAllowedInFullScreen(defaultAllowInFullScreen)
            containerView.updateInteractiveArea(interactiveRect: .zero, trackingRect: .zero, isSuppressed: true, isDropMode: false)
            if !islandWindow.isVisible {
                islandWindow.orderFrontRegardless()
            }
            hoverTriggerWindow.updateTrigger(frame: layout.hoverTriggerFrame, active: true)

        case .expanded:
            islandWindow.setAllowedInFullScreen(defaultAllowInFullScreen)
            hoverTriggerWindow.updateTrigger(frame: layout.hoverTriggerFrame, active: false)
            if !islandWindow.isVisible {
                islandWindow.orderFrontRegardless()
            }
            let islandRect = layout.islandRectInWindow(
                for: .expanded,
                hasActiveEvent: snapshot.activeEvent != nil
            )
            let trackingRect = CGRect(
                x: islandRect.minX - 10,
                y: islandRect.minY - 10,
                width: islandRect.width + 20,
                height: islandRect.height + 10
            )
            containerView.updateInteractiveArea(
                interactiveRect: islandRect,
                trackingRect: trackingRect,
                isSuppressed: false,
                isDropMode: false
            )

        case .dropMode:
            // Strictly while drop mode is active: disable click-through over the drop island and
            // register NSDraggingDestination dragged types. Always restored on drop, exit, or cancel.
            hoverTriggerWindow.updateTrigger(frame: layout.hoverTriggerFrame, active: false)
            islandWindow.setAllowedInFullScreen(true)
            if !islandWindow.isVisible {
                islandWindow.orderFrontRegardless()
            }
            let dropRect = layout.islandRectInWindow(for: .dropMode)
            containerView.updateInteractiveArea(
                interactiveRect: dropRect,
                trackingRect: .zero,
                isSuppressed: false,
                isDropMode: true
            )
        }
    }

    func teardown() {
        hoverTriggerWindow?.orderOut(nil)
        hoverTriggerWindow = nil

        islandWindow?.orderOut(nil)
        islandWindow = nil
        containerView = nil
    }
}
