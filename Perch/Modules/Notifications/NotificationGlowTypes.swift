import AppKit
import Foundation
import SwiftUI

/// Controls which applications trigger the ambient notch glow.
enum NotificationGlowScope: String, CaseIterable, Identifiable, Codable, Sendable {
    case selectedApps
    case allApps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .selectedApps:
            return "Selected apps only"
        case .allApps:
            return "All apps (use list for custom colors or muting)"
        }
    }
}

/// Visual animation choreography for the ambient notch glow.
enum NotificationGlowStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case pulse
    case halo
    case minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pulse:
            return "Pulse"
        case .halo:
            return "Halo"
        case .minimal:
            return "Minimal"
        }
    }

    var subtitle: String {
        switch self {
        case .pulse:
            return "Gentle breathing aura along the notch contour"
        case .halo:
            return "Soft ambient glow with a sweeping rim shimmer"
        case .minimal:
            return "Calm, motionless rim light with smooth fade"
        }
    }
}

/// Optical brightness & bloom radius preset for the notch glow.
enum NotificationGlowIntensity: String, CaseIterable, Identifiable, Codable, Sendable {
    case subtle
    case balanced
    case vivid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .subtle:
            return "Subtle"
        case .balanced:
            return "Balanced"
        case .vivid:
            return "Vivid"
        }
    }

    var rimOpacity: Double {
        switch self {
        case .subtle: return 0.78
        case .balanced: return 0.94
        case .vivid: return 1.00
        }
    }

    var bloomOpacity: Double {
        switch self {
        case .subtle: return 0.48
        case .balanced: return 0.72
        case .vivid: return 0.92
        }
    }

    var bloomRadius: CGFloat {
        switch self {
        case .subtle: return 8
        case .balanced: return 11
        case .vivid: return 14
        }
    }

    var lingerRimOpacity: Double {
        switch self {
        case .subtle: return 0.48
        case .balanced: return 0.66
        case .vivid: return 0.84
        }
    }

    var lingerBloomOpacity: Double {
        switch self {
        case .subtle: return 0.26
        case .balanced: return 0.40
        case .vivid: return 0.56
        }
    }
}

/// Codable, `Sendable` sRGB color triplet persisted in `UserDefaults` for per-app glow colors.
struct GlowRGBColor: Codable, Equatable, Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    init(rgb: AppIconColorExtractor.RGBTriple) {
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    init(palette: AppColorPalette) {
        self.init(red: palette.red, green: palette.green, blue: palette.blue)
    }

    init(nsColor: NSColor) {
        if let srgb = nsColor.usingColorSpace(.sRGB) {
            self.init(
                red: Double(srgb.redComponent),
                green: Double(srgb.greenComponent),
                blue: Double(srgb.blueComponent)
            )
        } else {
            self = .perchDefault
        }
    }

    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1.0)
    }

    static let perchDefault = GlowRGBColor(palette: .perchDefault)
}

/// A user-configured application rule for Notification Glow.
struct WatchedNotificationApp: Identifiable, Codable, Equatable, Hashable, Sendable {
    let bundleIdentifier: String
    var displayName: String
    var isEnabled: Bool
    /// When `nil`, Perch automatically matches the app's curated brand palette or dominant icon color.
    var customColor: GlowRGBColor?

    var id: String { bundleIdentifier }

    init(
        bundleIdentifier: String,
        displayName: String,
        isEnabled: Bool = true,
        customColor: GlowRGBColor? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isEnabled = isEnabled
        self.customColor = customColor
    }
}

/// Active visual phase of the notch glow.
/// `.pulsing` runs a bounded animation; `.lingering` is a completely static, zero-CPU rim ember.
enum NotificationGlowPhase: Equatable, Sendable {
    case pulsing
    case lingering
}

/// A single app currently lighting up the notch due to one or more recent notifications.
struct ActiveNotificationGlow: Identifiable, Equatable, Sendable {
    let bundleIdentifier: String
    let appName: String
    let color: GlowRGBColor
    let count: Int
    let receivedAt: Date
    let pulseEndsAt: Date
    let expiresAt: Date
    let isPreview: Bool

    var id: String { bundleIdentifier }
}

/// Immutable snapshot consumed by `IslandRootView` and `ExpandedContentView`.
struct NotificationGlowViewState: Equatable, Sendable {
    let activeItems: [ActiveNotificationGlow]
    let phase: NotificationGlowPhase
    let style: NotificationGlowStyle
    let intensity: NotificationGlowIntensity
    let pulseToken: UUID

    var primary: ActiveNotificationGlow? {
        activeItems.first
    }

    var isEmpty: Bool {
        activeItems.isEmpty
    }
}

/// Operational health surfaced in Settings.
enum NotificationGlowHealth: Equatable, Sendable {
    case stopped
    case waitingForPermission
    case watching
    case notificationCenterUnavailable
    case failed(String)

    var label: String {
        switch self {
        case .stopped:
            return "Off (not allocated)"
        case .waitingForPermission:
            return "Accessibility permission required"
        case .watching:
            return "Watching macOS notifications"
        case .notificationCenterUnavailable:
            return "Waiting for Notification Center"
        case let .failed(reason):
            return "Error (\(reason))"
        }
    }

    var needsPermission: Bool {
        self == .waitingForPermission
    }
}

/// Lightweight installed-app metadata used for matching notification banners and Settings pickers.
struct InstalledAppDescriptor: Identifiable, Equatable, Hashable, Sendable {
    let bundleIdentifier: String
    let displayName: String
    let aliases: [String]
    let appURL: URL?

    var id: String { bundleIdentifier }
}

/// Popular messaging, mail, and work apps surfaced as one-click quick-add chips when installed.
struct SuggestedNotificationApp: Identifiable, Equatable, Sendable {
    let bundleIdentifiers: [String]
    let fallbackName: String

    var id: String { bundleIdentifiers.first ?? fallbackName }

    static let curated: [SuggestedNotificationApp] = [
        SuggestedNotificationApp(bundleIdentifiers: ["com.apple.MobileSMS"], fallbackName: "Messages"),
        SuggestedNotificationApp(bundleIdentifiers: ["com.apple.mail"], fallbackName: "Mail"),
        SuggestedNotificationApp(bundleIdentifiers: ["com.apple.iCal"], fallbackName: "Calendar"),
        SuggestedNotificationApp(bundleIdentifiers: ["net.whatsapp.WhatsApp", "desktop.WhatsApp"], fallbackName: "WhatsApp"),
        SuggestedNotificationApp(bundleIdentifiers: ["com.tinyspeck.slackmacgap"], fallbackName: "Slack"),
        SuggestedNotificationApp(bundleIdentifiers: ["com.hnc.Discord"], fallbackName: "Discord"),
        SuggestedNotificationApp(bundleIdentifiers: ["ru.keepcoder.Telegram", "org.telegram.desktop"], fallbackName: "Telegram"),
        SuggestedNotificationApp(bundleIdentifiers: ["org.whispersystems.signal-desktop"], fallbackName: "Signal"),
        SuggestedNotificationApp(bundleIdentifiers: ["com.microsoft.teams2", "com.microsoft.teams"], fallbackName: "Microsoft Teams"),
        SuggestedNotificationApp(bundleIdentifiers: ["com.microsoft.Outlook"], fallbackName: "Outlook"),
        SuggestedNotificationApp(bundleIdentifiers: ["us.zoom.xos"], fallbackName: "Zoom"),
        SuggestedNotificationApp(bundleIdentifiers: ["com.linear"], fallbackName: "Linear"),
        SuggestedNotificationApp(bundleIdentifiers: ["notion.id"], fallbackName: "Notion"),
        SuggestedNotificationApp(bundleIdentifiers: ["com.readdle.SparkDesktop", "com.readdle.smartemail-Mac"], fallbackName: "Spark"),
    ]
}
