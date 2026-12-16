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

    var rgbTriple: AppIconColorExtractor.RGBTriple {
        AppIconColorExtractor.RGBTriple(red: red, green: green, blue: blue)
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

    // MARK: - Messaging, Mail & Productivity App Palettes

    static let messages = AppColorPalette(
        identifier: "messages",
        red: 0x34 / 255.0,
        green: 0xC7 / 255.0,
        blue: 0x59 / 255.0,
        usesDarkButtonForeground: true
    )

    static let mail = AppColorPalette(
        identifier: "mail",
        red: 0x1F / 255.0,
        green: 0x8B / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let calendar = AppColorPalette(
        identifier: "calendar",
        red: 0xFF / 255.0,
        green: 0x3B / 255.0,
        blue: 0x30 / 255.0,
        usesDarkButtonForeground: false
    )

    static let reminders = AppColorPalette(
        identifier: "reminders",
        red: 0x0A / 255.0,
        green: 0x84 / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let facetime = AppColorPalette(
        identifier: "facetime",
        red: 0x30 / 255.0,
        green: 0xD1 / 255.0,
        blue: 0x58 / 255.0,
        usesDarkButtonForeground: true
    )

    static let whatsapp = AppColorPalette(
        identifier: "whatsapp",
        red: 0x25 / 255.0,
        green: 0xD3 / 255.0,
        blue: 0x66 / 255.0,
        usesDarkButtonForeground: true
    )

    static let slack = AppColorPalette(
        identifier: "slack",
        red: 0xE0 / 255.0,
        green: 0x1E / 255.0,
        blue: 0x5A / 255.0,
        usesDarkButtonForeground: false
    )

    static let discord = AppColorPalette(
        identifier: "discord",
        red: 0x58 / 255.0,
        green: 0x65 / 255.0,
        blue: 0xF2 / 255.0,
        usesDarkButtonForeground: false
    )

    static let telegram = AppColorPalette(
        identifier: "telegram",
        red: 0x29 / 255.0,
        green: 0xA9 / 255.0,
        blue: 0xEB / 255.0,
        usesDarkButtonForeground: true
    )

    static let signal = AppColorPalette(
        identifier: "signal",
        red: 0x3A / 255.0,
        green: 0x76 / 255.0,
        blue: 0xF0 / 255.0,
        usesDarkButtonForeground: false
    )

    static let teams = AppColorPalette(
        identifier: "teams",
        red: 0x7B / 255.0,
        green: 0x83 / 255.0,
        blue: 0xEB / 255.0,
        usesDarkButtonForeground: false
    )

    static let zoom = AppColorPalette(
        identifier: "zoom",
        red: 0x2D / 255.0,
        green: 0x8C / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let outlook = AppColorPalette(
        identifier: "outlook",
        red: 0x18 / 255.0,
        green: 0x90 / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let spark = AppColorPalette(
        identifier: "spark",
        red: 0x38 / 255.0,
        green: 0x97 / 255.0,
        blue: 0xF0 / 255.0,
        usesDarkButtonForeground: false
    )

    static let linear = AppColorPalette(
        identifier: "linear",
        red: 0x6E / 255.0,
        green: 0x7A / 255.0,
        blue: 0xF5 / 255.0,
        usesDarkButtonForeground: false
    )

    static let notion = AppColorPalette(
        identifier: "notion",
        red: 0xEA / 255.0,
        green: 0xEC / 255.0,
        blue: 0xF2 / 255.0,
        usesDarkButtonForeground: true
    )

    static let messenger = AppColorPalette(
        identifier: "messenger",
        red: 0x00 / 255.0,
        green: 0x84 / 255.0,
        blue: 0xFF / 255.0,
        usesDarkButtonForeground: false
    )

    static let xTwitter = AppColorPalette(
        identifier: "xTwitter",
        red: 0x1D / 255.0,
        green: 0x9B / 255.0,
        blue: 0xF0 / 255.0,
        usesDarkButtonForeground: false
    )

    static let github = AppColorPalette(
        identifier: "github",
        red: 0xA3 / 255.0,
        green: 0x71 / 255.0,
        blue: 0xF7 / 255.0,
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
        if lower == "com.apple.mobilesms" {
            return .messages
        }
        if lower == "com.apple.mail" {
            return .mail
        }
        if lower == "com.apple.ical" {
            return .calendar
        }
        if lower == "com.apple.reminders" {
            return .reminders
        }
        if lower == "com.apple.facetime" {
            return .facetime
        }
        if lower == "net.whatsapp.whatsapp" || lower.contains("whatsapp") {
            return .whatsapp
        }
        if lower == "com.tinyspeck.slackmacgap" || lower.contains("slack") {
            return .slack
        }
        if lower == "com.hnc.discord" || lower.contains("discord") {
            return .discord
        }
        if lower == "ru.keepcoder.telegram" || lower == "org.telegram.desktop" || lower.contains("telegram") {
            return .telegram
        }
        if lower == "org.whispersystems.signal-desktop" || lower.contains("whispersystems.signal") {
            return .signal
        }
        if lower.contains("microsoft.teams") {
            return .teams
        }
        if lower == "us.zoom.xos" || lower.contains("zoom.xos") {
            return .zoom
        }
        if lower == "com.microsoft.outlook" || lower.contains("microsoft.outlook") {
            return .outlook
        }
        if lower.contains("readdle.smartemail") || lower.contains("readdle.spark") {
            return .spark
        }
        if lower == "com.linear" || lower.hasPrefix("com.linear.") {
            return .linear
        }
        if lower == "notion.id" || lower.contains("notion") {
            return .notion
        }
        if lower == "com.facebook.archon" || lower.contains("messenger") {
            return .messenger
        }
        if lower.contains("tweetie") || lower == "com.twitter.twitter-mac" {
            return .xTwitter
        }
        if lower.contains("github") {
            return .github
        }

        return .perchDefault
    }

    /// Returns a curated app palette only when the bundle identifier matches a known brand.
    /// Returns `nil` for unknown apps so callers can fall back to dominant icon color extraction.
    static func knownPalette(forBundleIdentifier bundleID: String) -> AppColorPalette? {
        let resolved = palette(forBundleIdentifier: bundleID)
        return resolved == .perchDefault ? nil : resolved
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

/// Pure, unit-testable dominant accent extractor for app icons (`CGImage`).
/// Samples a tiny `18 × 18` rasterization off-main-thread and returns a vibrant,
/// dark-bezel-friendly RGB triple suitable for subtle notch edge-glowing.
enum AppIconColorExtractor {
    struct RGBTriple: Equatable, Sendable {
        let red: Double
        let green: Double
        let blue: Double
    }

    static func extractDominantColor(from cgImage: CGImage) -> RGBTriple? {
        let sampleSize = 18
        let bytesPerPixel = 4
        let bytesPerRow = sampleSize * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: sampleSize * bytesPerRow)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        let bucketCount = 18
        var bucketWeight = [Double](repeating: 0, count: bucketCount)
        var bucketR = [Double](repeating: 0, count: bucketCount)
        var bucketG = [Double](repeating: 0, count: bucketCount)
        var bucketB = [Double](repeating: 0, count: bucketCount)

        for index in stride(from: 0, to: pixels.count, by: bytesPerPixel) {
            let a = Double(pixels[index + 3]) / 255.0
            guard a > 0.5 else { continue }

            // Un-premultiply RGBA channels
            let r = min(1.0, (Double(pixels[index]) / 255.0) / a)
            let g = min(1.0, (Double(pixels[index + 1]) / 255.0) / a)
            let b = min(1.0, (Double(pixels[index + 2]) / 255.0) / a)

            let (h, s, v) = rgbToHSB(r: r, g: g, b: b)
            // Skip near-black bezel tones, muddy grays, and washed-out whites
            guard v >= 0.20, s >= 0.18 else { continue }
            if v > 0.94 && s < 0.20 { continue }

            let bucket = min(bucketCount - 1, max(0, Int(h * Double(bucketCount))))
            let weight = s * s * v
            bucketWeight[bucket] += weight
            bucketR[bucket] += r * weight
            bucketG[bucket] += g * weight
            bucketB[bucket] += b * weight
        }

        guard let bestIndex = bucketWeight.indices.max(by: { bucketWeight[$0] < bucketWeight[$1] }),
              bucketWeight[bestIndex] > 0.01 else {
            return nil
        }

        let total = bucketWeight[bestIndex]
        let avgR = bucketR[bestIndex] / total
        let avgG = bucketG[bestIndex] / total
        let avgB = bucketB[bestIndex] / total

        // Normalize into a crisp, luminous range so dark-bezel edge glows read cleanly.
        let (h, s, v) = rgbToHSB(r: avgR, g: avgG, b: avgB)
        let boostedS = min(0.95, max(0.58, s))
        let boostedV = min(1.0, max(0.76, v))
        let (outR, outG, outB) = hsbToRGB(h: h, s: boostedS, v: boostedV)
        return RGBTriple(red: outR, green: outG, blue: outB)
    }

    private static func rgbToHSB(r: Double, g: Double, b: Double) -> (h: Double, s: Double, v: Double) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC

        let v = maxC
        let s = maxC > 0 ? (delta / maxC) : 0

        var h = 0.0
        if delta > 0.0001 {
            if maxC == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == g {
                h = ((b - r) / delta) + 2.0
            } else {
                h = ((r - g) / delta) + 4.0
            }
            h /= 6.0
            if h < 0 { h += 1.0 }
        }
        return (h, s, v)
    }

    private static func hsbToRGB(h: Double, s: Double, v: Double) -> (r: Double, g: Double, b: Double) {
        let sector = h * 6.0
        let i = Int(floor(sector)) % 6
        let f = sector - floor(sector)
        let p = v * (1.0 - s)
        let q = v * (1.0 - f * s)
        let t = v * (1.0 - (1.0 - f) * s)

        switch i {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}

/// Off-main-thread resolver that fetches native macOS icons for installed apps via `NSWorkspace`
/// and downscales them to `36 × 36 px`, keeping a tiny bounded cache (max 16 entries).
/// Never bundles third-party assets and never touches disk on the main thread.
actor AppIconResolver {
    static let shared = AppIconResolver()

    private struct Entry {
        let bundleID: String
        let image: CGImage?
    }

    private struct ColorEntry {
        let bundleID: String
        let rgb: AppIconColorExtractor.RGBTriple?
    }

    private let maxEntries = 16
    private let maxColorEntries = 24
    private let targetPixels = 36
    private var entries: [Entry] = []
    private var colorEntries: [ColorEntry] = []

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

    /// Resolves a glow-ready RGB accent for `bundleID`: curated brand palette first,
    /// falling back to cached dominant color extracted from the app's native macOS icon,
    /// and finally Perch's default coral.
    func glowColor(forBundleIdentifier bundleID: String) -> AppIconColorExtractor.RGBTriple {
        let normalized = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let curated = AppAppearanceResolver.knownPalette(forBundleIdentifier: normalized) {
            return AppIconColorExtractor.RGBTriple(red: curated.red, green: curated.green, blue: curated.blue)
        }

        if let index = colorEntries.firstIndex(where: { $0.bundleID == normalized }) {
            let hit = colorEntries.remove(at: index)
            colorEntries.insert(hit, at: 0)
            if let rgb = hit.rgb {
                return rgb
            }
            return AppIconColorExtractor.RGBTriple(
                red: AppColorPalette.perchDefault.red,
                green: AppColorPalette.perchDefault.green,
                blue: AppColorPalette.perchDefault.blue
            )
        }

        let extracted: AppIconColorExtractor.RGBTriple?
        if let cgIcon = icon(forBundleIdentifier: normalized) {
            extracted = AppIconColorExtractor.extractDominantColor(from: cgIcon)
        } else {
            extracted = nil
        }

        colorEntries.insert(ColorEntry(bundleID: normalized, rgb: extracted), at: 0)
        if colorEntries.count > maxColorEntries {
            colorEntries.removeLast(colorEntries.count - maxColorEntries)
        }

        return extracted ?? AppIconColorExtractor.RGBTriple(
            red: AppColorPalette.perchDefault.red,
            green: AppColorPalette.perchDefault.green,
            blue: AppColorPalette.perchDefault.blue
        )
    }

    func clear() {
        entries.removeAll()
        colorEntries.removeAll()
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
