import Foundation

/// Controls when the AirDrop / Shelf drop targets expand during a drag gesture.
enum DropZoneTriggerMode: String, CaseIterable, Identifiable, Sendable {
    case nearNotch
    case onDragStart

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nearNotch:
            return "Near the notch"
        case .onDragStart:
            return "As soon as a file drag starts"
        }
    }

    var subtitle: String {
        switch self {
        case .nearNotch:
            return "Expands when you drag toward the top center of the display."
        case .onDragStart:
            return "Expands immediately on supported drags so you do not have to hover near the top screen edge."
        }
    }
}

/// Interactive drop targets presented while the island is in `.dropMode`.
enum DropTarget: String, Equatable, Hashable, Sendable, CaseIterable {
    case airDrop
    case shelf

    var title: String {
        switch self {
        case .airDrop:
            return "AirDrop"
        case .shelf:
            return "Shelf"
        }
    }

    var symbolName: String {
        switch self {
        case .airDrop:
            return "dot.radiowaves.left.and.right"
        case .shelf:
            return "tray.and.arrow.down.fill"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .airDrop:
            return "AirDrop drop target"
        case .shelf:
            return "Shelf drop target"
        }
    }
}

/// Normalized categories accepted by the drop zone and shelf.
enum DropItemKind: String, Equatable, Hashable, Sendable {
    case file
    case folder
    case promise
    case webURL
    case text
    case image

    var symbolName: String {
        switch self {
        case .file, .promise:
            return "doc.fill"
        case .folder:
            return "folder.fill"
        case .webURL:
            return "globe"
        case .text:
            return "doc.text"
        case .image:
            return "photo"
        }
    }
}

/// A single normalized item ready for AirDrop or temporary shelf storage.
/// Original file/folder URLs are held by reference (`isTemporaryCopy == false`) and never copied or deleted.
struct DropItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let kind: DropItemKind
    let displayName: String
    let fileURL: URL?
    let webURL: URL?
    let textContent: String?
    let isTemporaryCopy: Bool
    let tempBatchDirectory: URL?
    let addedAt: Date
    let expiresAt: Date
    var isStale: Bool

    init(
        id: UUID = UUID(),
        kind: DropItemKind,
        displayName: String,
        fileURL: URL? = nil,
        webURL: URL? = nil,
        textContent: String? = nil,
        isTemporaryCopy: Bool = false,
        tempBatchDirectory: URL? = nil,
        addedAt: Date = Date(),
        expiresAt: Date = Date().addingTimeInterval(24 * 3600),
        isStale: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.fileURL = fileURL
        self.webURL = webURL
        self.textContent = textContent
        self.isTemporaryCopy = isTemporaryCopy
        self.tempBatchDirectory = tempBatchDirectory
        self.addedAt = addedAt
        self.expiresAt = expiresAt
        self.isStale = isStale
    }

    var isFileBacked: Bool {
        fileURL != nil
    }

    func isExpired(at now: Date) -> Bool {
        expiresAt <= now
    }
}

/// Asynchronous progress reported while receiving `NSFilePromiseReceiver` items.
struct DropPreparationProgress: Equatable, Sendable {
    let target: DropTarget
    let totalCount: Int
    let completedCount: Int

    var fractionCompleted: Double {
        guard totalCount > 0 else { return 0 }
        return min(max(Double(completedCount) / Double(totalCount), 0), 1)
    }
}

/// Observable drop-zone presentation state consumed by SwiftUI island views.
struct DropZoneViewState: Equatable, Sendable {
    var hoveredTarget: DropTarget? = nil
    var preparation: DropPreparationProgress? = nil
}

/// Runtime diagnostic state for the drop-zone module.
enum DropZoneHealth: Equatable, Sendable {
    case stopped
    case ready(accessibilityTrusted: Bool)
    case monitorUnavailable

    var label: String {
        switch self {
        case .stopped:
            return "Off (not allocated)"
        case let .ready(accessibilityTrusted):
            return accessibilityTrusted
                ? "Active (mouse monitor)"
                : "Active (no Accessibility needed)"
        case .monitorUnavailable:
            return "Drag monitor unavailable (menu bar still works)"
        }
    }
}

/// Pure representation of `NSSharingServiceDelegate` lifecycle callbacks for deterministic testing.
enum AirDropCallbackEvent: Equatable, Sendable {
    case willShare
    case didShare(itemCount: Int)
    case didFail(isCancelled: Bool, errorDescription: String?)
    case unavailable
}

/// Truthful UI state derived from `AirDropCallbackEvent`.
/// Never claims "delivered" or "accepted", and shows nothing on user cancellation.
enum AirDropUIOutcome: Equatable, Sendable {
    case none
    case sent(itemCount: Int)
    case unavailable(message: String)
    case error(title: String, detail: String)

    static let unavailableMessage = "AirDrop unavailable (check Wi-Fi, Bluetooth and AirDrop settings)"
}

/// Maps `NSSharingServiceDelegate` callbacks to truthful UI outcomes.
enum AirDropResultMapper {
    static func map(_ event: AirDropCallbackEvent) -> AirDropUIOutcome {
        switch event {
        case .willShare:
            // Picker opened; do not claim "Sent" until `didShareItems` fires.
            return .none
        case let .didShare(itemCount):
            return .sent(itemCount: max(1, itemCount))
        case let .didFail(isCancelled, errorDescription):
            if isCancelled {
                // Closing the panel without choosing anyone shows nothing, not an error.
                return .none
            }
            let detail = (errorDescription?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
                $0.isEmpty ? nil : $0
            } ?? "Could not start AirDrop"
            return .error(title: "AirDrop failed", detail: detail)
        case .unavailable:
            return .unavailable(message: AirDropUIOutcome.unavailableMessage)
        }
    }

    /// Detects user-initiated dismissal of Apple's AirDrop panel across Cocoa, Carbon/OSStatus,
    /// Swift `CancellationError`, and Sharing framework error domains.
    static func isUserCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        return isUserCancellation(nsError: error as NSError)
    }

    static func isUserCancellation(nsError error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError {
            return true
        }
        if error.domain == NSOSStatusErrorDomain && error.code == -128 {
            return true
        }
        // Sharing / AirDrop service cancellation codes observed when closing the system sheet.
        if (error.domain == "com.apple.Sharing.SharingService"
            || error.domain == "SFShareSheetErrorDomain"
            || error.domain == "com.apple.sharingd")
            && (error.code == NSUserCancelledError || error.code == -128 || error.code == 1) {
            let desc = error.localizedDescription.lowercased()
            if desc.contains("cancel") || error.code == NSUserCancelledError || error.code == -128 {
                return true
            }
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
           isUserCancellation(nsError: underlying) {
            return true
        }
        return false
    }
}
