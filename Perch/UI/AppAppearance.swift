import AppKit
import CoreGraphics
import SwiftUI

/// Color palette adapted to the currently active media or coding agent application.
struct AppColorPalette: Equatable, Sendable {
    let identifier: String
    let red: Double
    let green: Double
    let blue: Double
    let usesDarkButtonForeground: Bool

    var accent: Color {
        Color(red: red, green: green, blue: blue)
    }

    var buttonForeground: Color {
        usesDarkButtonForeground ? Color.black : Color.white
    }

    var subtleCardTint: Color {
        accent.opacity(0.09)
    }

    var subtleCardStroke: Color {
        accent.opacity(0.24)
    }

    var subtleIslandRim: Color {
        accent.opacity(0.22)
    }

    static let perchDefault = AppColorPalette(
        identifier: "perch",
        red: 1.0,
        green: 0x7A / 255.0,
        blue: 0x45 / 255.0,
        usesDarkButtonForeground: true
    )

    static let spotify = AppColorPalette(
        identifier: "spotify",
        red: 0x1D / 255.0,
        green: 0xB9 / 255.0,
        blue: 0x54 / 255.0,
        usesDarkButtonForeground: true
    )

    static let appleMusic = AppColorPalette(
        identifier: "appleMusic",
        red: 0xFA / 255.0,
        green: 0x24 / 255.0,
        blue: 0x3C / 255.0,
        usesDarkButtonForeground: false
    )

    static let applePodcasts = AppColorPalette(
        identifier: "applePodcasts",
        red: 0x99 / 255.0,
        green: 0x33 / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let appleTV = AppColorPalette(
        identifier: "appleTV",
        red: 0xEC / 255.0,
        green: 0xEE / 255.0,
        blue: 0xF4 / 255.0,
        usesDarkButtonForeground: true
    )

    static let youtube = AppColorPalette(
        identifier: "youtube",
        red: 0xFF / 255.0,
        green: 0x1E / 255.0,
        blue: 0x38 / 255.0,
        usesDarkButtonForeground: false
    )

    static let safari = AppColorPalette(
        identifier: "safari",
        red: 0x1B / 255.0,
        green: 0x8D / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let chrome = AppColorPalette(
        identifier: "chrome",
        red: 0x42 / 255.0,
        green: 0x85 / 255.0,
        blue: 0xF4 / 255.0,
        usesDarkButtonForeground: false
    )

    static let arc = AppColorPalette(
        identifier: "arc",
        red: 0x6E / 255.0,
        green: 0x8B / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let brave = AppColorPalette(
        identifier: "brave",
        red: 0xFB / 255.0,
        green: 0x54 / 255.0,
        blue: 0x2B / 255.0,
        usesDarkButtonForeground: false
    )

    static let firefox = AppColorPalette(
        identifier: "firefox",
        red: 0xFF / 255.0,
        green: 0x71 / 255.0,
        blue: 0x39 / 255.0,
        usesDarkButtonForeground: true
    )

    static let vlc = AppColorPalette(
        identifier: "vlc",
        red: 0xFF / 255.0,
        green: 0x88 / 255.0,
        blue: 0x00 / 255.0,
        usesDarkButtonForeground: true
    )

    static let iina = AppColorPalette(
        identifier: "iina",
        red: 0x4D / 255.0,
        green: 0xA3 / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: true
    )

    static let tidal = AppColorPalette(
        identifier: "tidal",
        red: 0x00 / 255.0,
        green: 0xFF / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: true
    )

    static let soundcloud = AppColorPalette(
        identifier: "soundcloud",
        red: 0xFF / 255.0,
        green: 0x55 / 255.0,
        blue: 0x00 / 255.0,
        usesDarkButtonForeground: false
    )

    static let deezer = AppColorPalette(
        identifier: "deezer",
        red: 0xA2 / 255.0,
        green: 0x38 / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let plexamp = AppColorPalette(
        identifier: "plexamp",
        red: 0xE5 / 255.0,
        green: 0xA0 / 255.0,
        blue: 0x0D / 255.0,
        usesDarkButtonForeground: true
    )

    static let claude = AppColorPalette(
        identifier: "claude",
        red: 0xD9 / 255.0,
        green: 0x77 / 255.0,
        blue: 0x57 / 255.0,
        usesDarkButtonForeground: false
    )

    static let codex = AppColorPalette(
        identifier: "codex",
        red: 0x10 / 255.0,
        green: 0xA3 / 255.0,
        blue: 0x7F / 255.0,
        usesDarkButtonForeground: false
    )
}

/// Pure, unit-testable mapping from macOS bundle identifiers and agent kinds to app color palettes.
enum AppAppearanceResolver {
    static func palette(forBundleIdentifier bundleID: String) -> AppColorPalette {
        let lower = bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return .perchDefault }

        if lower == "com.spotify.client" || lower.contains("spotify") {
            return .spotify
        }
        if lower == "com.apple.music" {
            return .appleMusic
        }
        if lower == "com.apple.podcasts" {
            return .applePodcasts
        }
        if lower == "com.apple.tv" {
            return .appleTV
        }
        if lower.contains("youtube") || lower.contains("ytmdesktop") {
            return .youtube
        }
        if lower == "com.apple.safari" || lower.hasPrefix("com.apple.webkit") {
            return .safari
        }
        if lower == "com.google.chrome" || lower.hasPrefix("com.google.chrome.") {
            return .chrome
        }
        if lower == "company.thebrowser.browser" {
            return .arc
        }
        if lower.hasPrefix("com.brave.browser") {
            return .brave
        }
        if lower.hasPrefix("org.mozilla.firefox") {
            return .firefox
        }
        if lower == "org.videolan.vlc" {
            return .vlc
        }
        if lower == "com.colliderli.iina" {
            return .iina
        }
        if lower.contains("tidal") {
            return .tidal
        }
        if lower.contains("soundcloud") {
            return .soundcloud
        }
        if lower.contains("deezer") {
            return .deezer
        }
        if lower.contains("plexamp") || lower.contains("plex") {
            return .plexamp
        }
        if lower.contains("anthropic") || lower.contains("claude") {
            return .claude
        }
        if lower.contains("openai") || lower.contains("chatgpt") {
            return .codex
        }

        return .perchDefault
    }

    static func palette(for agent: CodingAgentKind) -> AppColorPalette {
        switch agent {
        case .claudeCode:
            return .claude
        case .codex:
            return .codex
        }
    }

    static func preferredBundleIdentifier(for agent: CodingAgentKind) -> String {
        switch agent {
        case .claudeCode:
            return "com.anthropic.claudefordesktop"
        case .codex:
            return "com.openai.chat"
        }
    }

    /// Resolves the user-facing host app bundle ID when MediaRemote reports a helper process
    /// (for example `com.apple.WebKit.GPU` playing audio for `com.apple.Safari`).
    static func effectiveBundleIdentifier(bundleID: String?, parentBundleID: String?) -> String {
        let primary = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parent = parentBundleID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if !parent.isEmpty {
            let lowerPrimary = primary.lowercased()
            if lowerPrimary.isEmpty
                || lowerPrimary.hasPrefix("com.apple.webkit")
                || lowerPrimary.contains(".helper") {
                return parent
            }
        }
        return !primary.isEmpty ? primary : parent
    }
}

/// Off-main-thread resolver that fetches native macOS icons for installed apps via `NSWorkspace`
/// and downscales them to `36 × 36 px`, keeping a tiny bounded cache (max 8 entries).
/// Never bundles third-party assets and never touches disk on the main thread.
actor AppIconResolver {
    static let shared = AppIconResolver()

    private struct Entry {
        let bundleID: String
        let image: CGImage?
    }

    private let maxEntries = 8
    private let targetPixels = 36
    private var entries: [Entry] = []

    func icon(forBundleIdentifier bundleID: String) -> CGImage? {
        let normalized = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }

        if let index = entries.firstIndex(where: { $0.bundleID == normalized }) {
            let hit = entries.remove(at: index)
            entries.insert(hit, at: 0)
            return hit.image
        }

        let resolved = loadDownscaledIcon(forBundleIdentifier: normalized)
        entries.insert(Entry(bundleID: normalized, image: resolved), at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
        return resolved
    }

    func clear() {
        entries.removeAll()
    }

    private func loadDownscaledIcon(forBundleIdentifier bundleID: String) -> CGImage? {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }

        let nsIcon = NSWorkspace.shared.icon(forFile: appURL.path)
        var rect = NSRect(x: 0, y: 0, width: targetPixels, height: targetPixels)
        guard let cg = nsIcon.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }

        // Rasterize cleanly into exact 36x36 sRGB pixels so memory usage stays negligible.
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetPixels,
            height: targetPixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return cg
        }

        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: targetPixels, height: targetPixels))
        return ctx.makeImage() ?? cg
    }
}
