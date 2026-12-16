import AppKit
import SwiftUI

/// Minimal in-memory Shelf view shown inside the expanded island.
/// Displays up to 20 temporary items with lazy `<= 64 pt` Quick Look thumbnails,
/// native AppKit drag-out (real file URLs / promise copies / web URLs / text),
/// AirDrop Send, stale-file indicators, and Clear.
struct ShelfContentView: View {
    @Environment(\.displayScale) private var displayScale
    let items: [DropItem]
    let thumbnailRevision: Int
    let usesLiquidGlass: Bool
    var reduceMotion: Bool = false
    let thumbnailProvider: (@MainActor (DropItem, CGFloat) -> NSImage?)?
    let onSendAll: () -> Void
    let onSendItem: (UUID) -> Void
    let onRemoveItem: (UUID) -> Void
    let onClear: () -> Void
    let onOutgoingDragChanged: @MainActor (Bool) -> Void
    let onStaleDetected: @MainActor (UUID) -> Void

    private var hasAvailableItems: Bool {
        items.contains { !$0.isStale }
    }

    var body: some View {
        let _ = thumbnailRevision
        VStack(spacing: 6) {
            shelfHeaderRow

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 5) {
                    ForEach(items) { item in
                        shelfRow(item)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .perchGlassCard(usesLiquidGlass: usesLiquidGlass, accent: IslandTheme.accentCoral, cornerRadius: 14)
    }

    private var shelfHeaderRow: some View {
        HStack(spacing: 7) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(IslandTheme.accentCoral)

            Text(items.count == 1 ? "Shelf · 1 item" : "Shelf · \(items.count) items")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IslandTheme.primaryText)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button(action: onSendAll) {
                HStack(spacing: 4) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("Send")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(hasAvailableItems ? IslandTheme.primaryText : IslandTheme.tertiaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .perchGlassPill(
                    usesLiquidGlass: usesLiquidGlass,
                    tint: hasAvailableItems ? IslandTheme.accentCoral.opacity(0.32) : nil,
                    fallbackFill: hasAvailableItems ? IslandTheme.accentCoral.opacity(0.24) : Color.white.opacity(0.05),
                    interactive: hasAvailableItems
                )
            }
            .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion, hoverScale: 1.04, pressScale: 0.94))
            .disabled(!hasAvailableItems)
            .help("Send all shelf items via AirDrop")
            .accessibilityLabel("Send all shelf items via AirDrop")

            Button(action: onClear) {
                Text("Clear")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(IslandTheme.secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .perchGlassPill(
                        usesLiquidGlass: usesLiquidGlass,
                        fallbackFill: Color.white.opacity(0.07),
                        interactive: true
                    )
            }
            .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion, hoverScale: 1.04, pressScale: 0.94))
            .help("Clear all items from Shelf")
            .accessibilityLabel("Clear Shelf")
        }
    }

    private func shelfRow(_ item: DropItem) -> some View {
        let thumb = thumbnailProvider?(item, displayScale)

        return HStack(spacing: 8) {
            // Draggable leading region (thumbnail + name) powered by native AppKit NSDraggingSource
            // so Finder, Mail, and Slack receive real file URLs or promise copies directly.
            HStack(spacing: 8) {
                thumbnailView(for: item, image: thumb)

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.displayName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(item.isStale ? IslandTheme.tertiaryText : IslandTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if item.isStale {
                        Text("Original file missing")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(IslandTheme.accentCoral.opacity(0.85))
                            .lineLimit(1)
                    } else if item.kind == .folder {
                        Text("Folder")
                            .font(.system(size: 9.5, weight: .regular))
                            .foregroundStyle(IslandTheme.tertiaryText)
                    } else if item.kind == .webURL {
                        Text("Link")
                            .font(.system(size: 9.5, weight: .regular))
                            .foregroundStyle(IslandTheme.tertiaryText)
                    } else if item.kind == .text {
                        Text("Text")
                            .font(.system(size: 9.5, weight: .regular))
                            .foregroundStyle(IslandTheme.tertiaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay {
                if !item.isStale {
                    ShelfRowDragSourceRepresentable(
                        item: item,
                        previewImage: thumb,
                        onOutgoingDragChanged: onOutgoingDragChanged,
                        onStaleDetected: { onStaleDetected(item.id) }
                    )
                }
            }

            if !item.isStale {
                Button {
                    onSendItem(item.id)
                } label: {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(IslandTheme.accentCoral)
                        .frame(width: 20, height: 20)
                        .perchGlassCircleButton(
                            usesLiquidGlass: usesLiquidGlass,
                            tint: IslandTheme.accentCoral.opacity(0.20),
                            fallbackFill: IslandTheme.accentCoral.opacity(0.14)
                        )
                }
                .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
                .help("Send via AirDrop")
                .accessibilityLabel("Send \(item.displayName) via AirDrop")
            }

            Button {
                onRemoveItem(item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(IslandTheme.tertiaryText)
                    .frame(width: 18, height: 18)
                    .perchGlassCircleButton(usesLiquidGlass: usesLiquidGlass, fallbackFill: Color.white.opacity(0.06))
            }
            .buttonStyle(PerchInteractiveButtonStyle(reduceMotion: reduceMotion))
            .help("Remove from Shelf")
            .accessibilityLabel("Remove \(item.displayName) from Shelf")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Color.white.opacity(item.isStale ? 0.02 : (usesLiquidGlass ? 0.05 : 0.03)),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            if item.isStale {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(IslandTheme.accentCoral.opacity(0.28), lineWidth: 0.6)
            }
        }
        .opacity(item.isStale ? 0.72 : 1.0)
    }

    @ViewBuilder
    private func thumbnailView(for item: DropItem, image: NSImage?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        ZStack {
            shape.fill(Color.white.opacity(usesLiquidGlass ? 0.08 : 0.06))

            if item.isStale {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IslandTheme.accentCoral)
            } else if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: item.kind.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(item.kind == .folder ? IslandTheme.accentAmber : IslandTheme.secondaryText)
            }
        }
        .frame(width: 24, height: 24)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        }
    }
}

// MARK: - Native AppKit Drag-Out Source

/// Transparent AppKit `NSDraggingSource` overlay placed over each shelf row's title/thumbnail region.
/// Provides real file `NSURL`s (or promise/image temp copies, web URLs, or text) so Finder, Mail,
/// and Slack accept drag-out directly from Perch's non-activating panel on first mouse.
private struct ShelfRowDragSourceRepresentable: NSViewRepresentable {
    let item: DropItem
    let previewImage: NSImage?
    let onOutgoingDragChanged: @MainActor (Bool) -> Void
    let onStaleDetected: @MainActor () -> Void

    func makeNSView(context: Context) -> ShelfRowDragSourceView {
        let view = ShelfRowDragSourceView(frame: .zero)
        view.update(
            item: item,
            previewImage: previewImage,
            onOutgoingDragChanged: onOutgoingDragChanged,
            onStaleDetected: onStaleDetected
        )
        return view
    }

    func updateNSView(_ nsView: ShelfRowDragSourceView, context: Context) {
        nsView.update(
            item: item,
            previewImage: previewImage,
            onOutgoingDragChanged: onOutgoingDragChanged,
            onStaleDetected: onStaleDetected
        )
    }
}

@MainActor
private final class ShelfRowDragSourceView: NSView, NSDraggingSource {
    private var item: DropItem?
    private var previewImage: NSImage?
    private var onOutgoingDragChanged: (@MainActor (Bool) -> Void)?
    private var onStaleDetected: (@MainActor () -> Void)?

    private var mouseDownEvent: NSEvent?
    private var mouseDownPoint: NSPoint = .zero
    private var didStartDrag: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    func update(
        item: DropItem,
        previewImage: NSImage?,
        onOutgoingDragChanged: @escaping @MainActor (Bool) -> Void,
        onStaleDetected: @escaping @MainActor () -> Void
    ) {
        self.item = item
        self.previewImage = previewImage
        self.onOutgoingDragChanged = onOutgoingDragChanged
        self.onStaleDetected = onStaleDetected
        self.toolTip = "Drag out to Finder, Mail, or any app"
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let downEvent = mouseDownEvent, let item else { return }
        let current = convert(event.locationInWindow, from: nil)
        let dx = current.x - mouseDownPoint.x
        let dy = current.y - mouseDownPoint.y
        guard (dx * dx) + (dy * dy) >= 16.0 else { return }

        didStartDrag = true
        mouseDownEvent = nil

        guard let writer = pasteboardWriter(for: item) else {
            return
        }

        let draggingItem = NSDraggingItem(pasteboardWriter: writer)
        let image = dragPreviewImage(for: item)
        let previewFrame = NSRect(
            x: max(0, current.x - 16),
            y: max(0, current.y - 16),
            width: 32,
            height: 32
        )
        draggingItem.setDraggingFrame(previewFrame, contents: image)
        beginDraggingSession(with: [draggingItem], event: downEvent, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownEvent = nil
        didStartDrag = false
    }

    // MARK: - NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        onOutgoingDragChanged?(true)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onOutgoingDragChanged?(false)
    }

    // MARK: - Pasteboard Writer

    private func pasteboardWriter(for item: DropItem) -> (any NSPasteboardWriting)? {
        switch item.kind {
        case .file, .folder, .promise, .image:
            guard let url = item.fileURL else { return nil }
            guard FileManager.default.fileExists(atPath: url.path) else {
                onStaleDetected?()
                return nil
            }
            return url as NSURL

        case .webURL:
            guard let url = item.webURL else { return nil }
            let pbItem = NSPasteboardItem()
            pbItem.setString(url.absoluteString, forType: .URL)
            pbItem.setString(url.absoluteString, forType: .string)
            return pbItem

        case .text:
            guard let text = item.textContent, !text.isEmpty else { return nil }
            return text as NSString
        }
    }

    private func dragPreviewImage(for item: DropItem) -> NSImage {
        if let previewImage {
            return previewImage
        }
        if let url = item.fileURL {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            let copy = (icon.copy() as? NSImage) ?? icon
            copy.size = NSSize(width: 32, height: 32)
            return copy
        }
        return NSImage(systemSymbolName: item.kind.symbolName, accessibilityDescription: item.displayName)
            ?? NSImage(size: NSSize(width: 32, height: 32))
    }
}
