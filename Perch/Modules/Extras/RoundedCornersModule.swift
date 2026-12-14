import AppKit
import OSLog

/// Renders static, 100% click-through rounded bottom screen corners on every connected display.
/// Off by default — allocates zero windows and zero observers when disabled.
@MainActor
final class RoundedCornersModule: IslandModule {
    nonisolated static let moduleID = "module.extras.roundedCorners"

    let id: String = RoundedCornersModule.moduleID
    let displayName: String = "Rounded Bottom Corners"

    private let radiusProvider: () -> CGFloat
    private var cornerWindows: [NSWindow] = []
    private var screenObserver: NSObjectProtocol?
    private var isStarted: Bool = false
    private var isSuppressed: Bool = false

    init(radiusProvider: @escaping () -> CGFloat) {
        self.radiusProvider = radiusProvider
    }

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
        guard !isStarted else { return }
        isStarted = true

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.rebuildCorners()
            }
        }

        rebuildCorners()
        PerchLog.modules.info("Started static rounded bottom corners")
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }

        teardownWindows()
    }

    func setSuppressed(_ suppressed: Bool) {
        guard isSuppressed != suppressed else { return }
        isSuppressed = suppressed
        guard isStarted else { return }
        for window in cornerWindows {
            if suppressed {
                window.orderOut(nil)
            } else {
                window.orderFrontRegardless()
            }
        }
    }

    func rebuildCorners() {
        guard isStarted else { return }
        teardownWindows()

        let radius = max(6, min(radiusProvider(), 28))
        for screen in NSScreen.screens {
            let bottomLeftFrame = CGRect(
                x: screen.frame.minX,
                y: screen.frame.minY,
                width: radius,
                height: radius
            )
            let bottomRightFrame = CGRect(
                x: screen.frame.maxX - radius,
                y: screen.frame.minY,
                width: radius,
                height: radius
            )

            let leftWindow = makeCornerWindow(frame: bottomLeftFrame, corner: .bottomLeft)
            let rightWindow = makeCornerWindow(frame: bottomRightFrame, corner: .bottomRight)
            cornerWindows.append(leftWindow)
            cornerWindows.append(rightWindow)

            if !isSuppressed {
                leftWindow.orderFrontRegardless()
                rightWindow.orderFrontRegardless()
            }
        }
    }

    private func teardownWindows() {
        for window in cornerWindows {
            window.orderOut(nil)
            window.close()
        }
        cornerWindows.removeAll()
    }

    private func makeCornerWindow(frame: CGRect, corner: CornerSide) -> NSPanel {
        let panel = CornerMaskPanel(contentRect: frame)
        let view = StaticCornerMaskView(frame: CGRect(origin: .zero, size: frame.size), corner: corner)
        panel.contentView = view
        return panel
    }
}

private enum CornerSide {
    case bottomLeft
    case bottomRight
}

@MainActor
private final class CornerMaskPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        hidesOnDeactivate = false
        canHide = false
        becomesKeyOnlyIfNeeded = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isMovable = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .fullScreenAuxiliary,
        ]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Pure static `CAShapeLayer` concave corner cutout — zero SwiftUI, zero continuous draws.
@MainActor
private final class StaticCornerMaskView: NSView {
    private let corner: CornerSide

    init(frame frameRect: NSRect, corner: CornerSide) {
        self.corner = corner
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        installMaskShape()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not implemented")
    }

    private func installMaskShape() {
        let r = min(bounds.width, bounds.height)
        guard r > 0 else { return }

        // AppKit layer coordinates: origin (0, 0) is bottom-left.
        let path = CGMutablePath()
        switch corner {
        case .bottomLeft:
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: r, y: 0))
            path.addArc(center: CGPoint(x: r, y: r), radius: r, startAngle: -.pi / 2, endAngle: .pi, clockwise: true)
            path.closeSubpath()

        case .bottomRight:
            path.move(to: CGPoint(x: r, y: 0))
            path.addLine(to: CGPoint(x: r, y: r))
            path.addArc(center: CGPoint(x: 0, y: r), radius: r, startAngle: 0, endAngle: -.pi / 2, clockwise: true)
            path.closeSubpath()
        }

        let shape = CAShapeLayer()
        shape.frame = bounds
        shape.path = path
        shape.fillColor = NSColor.black.cgColor
        layer?.addSublayer(shape)
    }
}
