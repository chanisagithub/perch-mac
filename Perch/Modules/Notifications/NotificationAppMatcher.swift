import AppKit
import Foundation

/// Immutable, `Sendable` snapshot of a single visible notification banner or alert extracted
/// from `com.apple.notificationcenterui`'s Accessibility tree.
/// Never persisted or logged — used solely in-memory to resolve the notifying application.
struct ExtractedNotificationBanner: Equatable, Sendable {
    let subrole: String
    let description: String?
    let title: String?
    let staticTexts: [String]
    let imageDescriptions: [String]
    let fingerprint: String
}

/// Resolution result after matching an incoming banner against user rules and installed apps.
struct MatchedNotificationApp: Equatable, Sendable {
    let bundleIdentifier: String
    let displayName: String
    let customColor: GlowRGBColor?
}

/// Pure, unit-testable parser and matcher that identifies which macOS app posted a notification
/// banner/alert without relying on brittle, version-specific Accessibility index paths.
enum NotificationBannerParser {
    static let defaultSelfBundleID = "com.perch.mac"

    private static let genericImageLabels: Set<String> = [
        "icon",
        "app icon",
        "application icon",
        "image",
        "avatar",
        "photo",
        "close",
        "clear",
        "options",
        "more",
        "actions",
        "notification",
    ]

    /// Extracts ordered candidate application names from a Notification Center AX banner snapshot.
    static func extractCandidateAppNames(from banner: ExtractedNotificationBanner) -> [String] {
        var candidates: [String] = []
        var seenNormalized: Set<String> = []

        func appendCandidate(_ raw: String?) {
            guard let raw else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 80 else { return }
            let normalized = normalizeAppName(trimmed)
            guard !normalized.isEmpty, !seenNormalized.contains(normalized) else { return }
            seenNormalized.insert(normalized)
            candidates.append(trimmed)
        }

        // 1. Primary signal on macOS Sonoma/Sequoia/Tahoe: VoiceOver AXDescription
        //    e.g. "Messages, John Doe, Hey!" or "3 notifications from Slack, #general..."
        if let description = banner.description, !description.isEmpty {
            let segments = description
                .components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            if let first = segments.first {
                if let extractedFromStack = extractAppNameFromStackPhrase(first) {
                    appendCandidate(extractedFromStack)
                } else {
                    appendCandidate(first)
                }
            }

            // Secondary segment fallback when macOS prefixes a stack count like "Notification stack, Slack, ..."
            if segments.count >= 2 {
                if let extractedFromSecond = extractAppNameFromStackPhrase(segments[1]) {
                    appendCandidate(extractedFromSecond)
                } else if segments[0].lowercased().contains("notification") {
                    appendCandidate(segments[1])
                }
            }
        }

        // 2. Child AXImage descriptions often hold the localized app icon label (e.g., "Slack").
        for label in banner.imageDescriptions {
            let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            guard !trimmed.isEmpty, !genericImageLabels.contains(lower) else { continue }
            if lower.hasSuffix(" icon") {
                let stripped = String(trimmed.dropLast(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                appendCandidate(stripped)
            } else {
                appendCandidate(trimmed)
            }
        }

        // 3. Banner AXTitle (common on legacy/alert banners and some stacks).
        if let title = banner.title {
            if let extracted = extractAppNameFromStackPhrase(title) {
                appendCandidate(extracted)
            } else {
                appendCandidate(title)
            }
        }

        // 4. First static text element as a final fallback.
        if let firstStatic = banner.staticTexts.first {
            appendCandidate(firstStatic)
        }

        return candidates
    }

    /// Resolves an extracted notification banner against the user's watched apps and scope.
    static func resolveMatch(
        banner: ExtractedNotificationBanner,
        watchedApps: [WatchedNotificationApp],
        scope: NotificationGlowScope,
        installedApps: [InstalledAppDescriptor],
        selfBundleID: String = defaultSelfBundleID
    ) -> MatchedNotificationApp? {
        let candidates = extractCandidateAppNames(from: banner)
        guard !candidates.isEmpty else { return nil }

        let normalizedSelf = selfBundleID.lowercased()
        let installedByBundleID: [String: InstalledAppDescriptor] = Dictionary(
            uniqueKeysWithValues: installedApps.map { ($0.bundleIdentifier.lowercased(), $0) }
        )

        // First: match against user-configured watched apps (exact aliases + bundle descriptors).
        if let watchedMatch = matchWatchedApp(
            candidates: candidates,
            watchedApps: watchedApps,
            installedByBundleID: installedByBundleID
        ) {
            if watchedMatch.bundleIdentifier.lowercased() == normalizedSelf {
                return nil
            }
            guard watchedMatch.isEnabled else {
                // Disabled rules explicitly mute that app in both `.selectedApps` and `.allApps` modes.
                return nil
            }
            return MatchedNotificationApp(
                bundleIdentifier: watchedMatch.bundleIdentifier,
                displayName: watchedMatch.displayName,
                customColor: watchedMatch.customColor
            )
        }

        // Not in watched list: stop here if user wants selected apps only.
        guard scope == .allApps else { return nil }

        // Second: match against installed/running apps catalog for accurate bundle ID & icon lookup.
        if let installedMatch = matchInstalledApp(candidates: candidates, installedApps: installedApps) {
            if installedMatch.bundleIdentifier.lowercased() == normalizedSelf {
                return nil
            }
            return MatchedNotificationApp(
                bundleIdentifier: installedMatch.bundleIdentifier,
                displayName: installedMatch.displayName,
                customColor: nil
            )
        }

        // Third (allApps fallback): use primary extracted name if it isn't Perch itself.
        guard let fallbackName = candidates.first else { return nil }
        let normalizedFallback = normalizeAppName(fallbackName)
        guard !normalizedFallback.isEmpty, normalizedFallback != "perch" else { return nil }

        return MatchedNotificationApp(
            bundleIdentifier: "notification.app.\(normalizedFallback)",
            displayName: fallbackName,
            customColor: nil
        )
    }

    static func normalizeAppName(_ raw: String) -> String {
        var value = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        if value.hasSuffix(".app") {
            value = String(value.dropLast(4))
        }

        // Strip common macOS app edition suffixes like "(work or school)" or "Desktop"
        if let parenStart = value.firstIndex(of: "("), value.hasSuffix(")") {
            let base = value[..<parenStart].trimmingCharacters(in: .whitespacesAndNewlines)
            if !base.isEmpty {
                value = base
            }
        }

        // Collapse repeated whitespace
        let components = value.split(whereSeparator: { $0.isWhitespace })
        return components.joined(separator: " ")
    }

    // MARK: - Private Matching Helpers

    private static func extractAppNameFromStackPhrase(_ phrase: String) -> String? {
        let lower = phrase.lowercased()
        guard lower.contains("notification"), let range = lower.range(of: " from ") else {
            return nil
        }
        let suffix = String(phrase[range.upperBound...])
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        return suffix.isEmpty ? nil : suffix
    }

    private static func matchWatchedApp(
        candidates: [String],
        watchedApps: [WatchedNotificationApp],
        installedByBundleID: [String: InstalledAppDescriptor]
    ) -> WatchedNotificationApp? {
        guard !watchedApps.isEmpty else { return nil }

        // Precompute normalized alias sets for each watched app.
        let aliasEntries: [(app: WatchedNotificationApp, aliases: Set<String>)] = watchedApps.map { app in
            var aliases: Set<String> = [normalizeAppName(app.displayName)]
            aliases.insert(app.bundleIdentifier.lowercased())
            if let lastSegment = app.bundleIdentifier.split(separator: ".").last {
                let norm = normalizeAppName(String(lastSegment))
                if norm.count >= 3 { aliases.insert(norm) }
            }
            if let installed = installedByBundleID[app.bundleIdentifier.lowercased()] {
                aliases.insert(normalizeAppName(installed.displayName))
                for alias in installed.aliases {
                    let norm = normalizeAppName(alias)
                    if !norm.isEmpty { aliases.insert(norm) }
                }
            }
            for extra in knownDisplayAliases(forBundleIdentifier: app.bundleIdentifier) {
                aliases.insert(normalizeAppName(extra))
            }
            aliases.remove("")
            return (app, aliases)
        }

        for candidate in candidates {
            let norm = normalizeAppName(candidate)
            guard !norm.isEmpty else { continue }
            if let hit = aliasEntries.first(where: { $0.aliases.contains(norm) }) {
                return hit.app
            }
        }

        return nil
    }

    private static func matchInstalledApp(
        candidates: [String],
        installedApps: [InstalledAppDescriptor]
    ) -> InstalledAppDescriptor? {
        guard !installedApps.isEmpty else { return nil }

        var byAlias: [String: InstalledAppDescriptor] = [:]
        byAlias.reserveCapacity(installedApps.count * 2)

        for app in installedApps {
            let primary = normalizeAppName(app.displayName)
            if !primary.isEmpty, byAlias[primary] == nil {
                byAlias[primary] = app
            }
            for alias in app.aliases {
                let norm = normalizeAppName(alias)
                if !norm.isEmpty, byAlias[norm] == nil {
                    byAlias[norm] = app
                }
            }
            for extra in knownDisplayAliases(forBundleIdentifier: app.bundleIdentifier) {
                let norm = normalizeAppName(extra)
                if !norm.isEmpty, byAlias[norm] == nil {
                    byAlias[norm] = app
                }
            }
        }

        for candidate in candidates {
            let norm = normalizeAppName(candidate)
            if let hit = byAlias[norm] {
                return hit
            }
        }
        return nil
    }

    /// Well-known localized/short names macOS Notification Center uses that may differ from `.app` stem.
    private static func knownDisplayAliases(forBundleIdentifier bundleID: String) -> [String] {
        switch bundleID.lowercased() {
        case "com.apple.mobilesms":
            return ["Messages", "iMessage"]
        case "com.apple.ical":
            return ["Calendar"]
        case "com.apple.mail":
            return ["Mail"]
        case "com.apple.reminders":
            return ["Reminders"]
        case "com.apple.facetime":
            return ["FaceTime"]
        case "com.google.chrome":
            return ["Google Chrome", "Chrome"]
        case "net.whatsapp.whatsapp", "desktop.whatsapp":
            return ["WhatsApp", "WhatsApp Messenger"]
        case "com.tinyspeck.slackmacgap":
            return ["Slack"]
        case "com.hnc.discord":
            return ["Discord"]
        case "ru.keepcoder.telegram", "org.telegram.desktop":
            return ["Telegram", "Telegram Desktop"]
        case "org.whispersystems.signal-desktop":
            return ["Signal"]
        case "com.microsoft.teams", "com.microsoft.teams2":
            return ["Microsoft Teams", "Teams"]
        case "com.microsoft.outlook":
            return ["Microsoft Outlook", "Outlook"]
        case "us.zoom.xos":
            return ["Zoom", "zoom.us", "Zoom Workplace"]
        case "com.readdle.sparkdesktop", "com.readdle.smartemail-mac":
            return ["Spark", "Spark Desktop", "Spark Mail"]
        case "com.anthropic.claudefordesktop":
            return ["Claude"]
        case "com.openai.chat":
            return ["ChatGPT"]
        default:
            return []
        }
    }
}

/// Deduplicates repeated AX layout events for the same on-screen notification banner
/// while cleanly allowing future notifications from the same app once prior banners clear.
struct NotificationBannerDeduplicator: Sendable {
    private var visibleFingerprints: Set<String> = []
    private var lastEmissionByBundleID: [String: Date] = [:]
    private let perAppCooldown: TimeInterval

    init(perAppCooldown: TimeInterval = 0.8) {
        self.perAppCooldown = max(0, perAppCooldown)
    }

    mutating func reset() {
        visibleFingerprints.removeAll()
        lastEmissionByBundleID.removeAll()
    }

    /// Records already-visible banners at startup so Perch never glows for pre-existing banners.
    mutating func seedInitialVisible(_ banners: [ExtractedNotificationBanner]) {
        visibleFingerprints = Set(banners.map(\.fingerprint))
    }

    /// Compares the latest visible banner set against previously seen banners and returns
    /// strictly the newly appeared ones.
    mutating func ingestVisible(_ banners: [ExtractedNotificationBanner]) -> [ExtractedNotificationBanner] {
        let currentSet = Set(banners.map(\.fingerprint))
        var newlyAppeared: [ExtractedNotificationBanner] = []
        var emittedInBatch: Set<String> = []

        for banner in banners {
            guard !visibleFingerprints.contains(banner.fingerprint),
                  !emittedInBatch.contains(banner.fingerprint) else {
                continue
            }
            emittedInBatch.insert(banner.fingerprint)
            newlyAppeared.append(banner)
        }

        visibleFingerprints = currentSet
        return newlyAppeared
    }

    /// Enforces a short per-app cooldown so mid-animation banner/stack transitions don't double-fire.
    mutating func recordAndCheckCooldown(forBundleIdentifier bundleID: String, now: Date) -> Bool {
        let key = bundleID.lowercased()
        if let previous = lastEmissionByBundleID[key],
           now.timeIntervalSince(previous) < perAppCooldown {
            return false
        }
        lastEmissionByBundleID[key] = now

        // Keep dictionary tiny by pruning stale entries opportunistically.
        if lastEmissionByBundleID.count > 32 {
            let cutoff = now.addingTimeInterval(-max(perAppCooldown * 4, 10))
            lastEmissionByBundleID = lastEmissionByBundleID.filter { $0.value >= cutoff }
        }
        return true
    }
}

/// Discovers installed and running macOS applications for matching and Settings quick-add UI.
enum InstalledAppsCatalog {
    /// Scans standard macOS application directories off the main thread.
    static func discoverInstalledApps() -> [InstalledAppDescriptor] {
        var byBundleID: [String: InstalledAppDescriptor] = [:]

        let fm = FileManager.default
        let searchRoots: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        ]

        for root in searchRoots {
            guard let items = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for url in items where url.pathExtension.lowercased() == "app" {
                if let descriptor = descriptor(forAppURL: url) {
                    byBundleID[descriptor.bundleIdentifier.lowercased()] = descriptor
                }
            }
        }

        // Also include currently running GUI apps (e.g., apps launched from custom folders or ~/Downloads).
        for running in NSWorkspace.shared.runningApplications {
            guard let bundleID = running.bundleIdentifier, !bundleID.isEmpty else { continue }
            let key = bundleID.lowercased()
            if byBundleID[key] != nil { continue }
            if let bundleURL = running.bundleURL, let descriptor = descriptor(forAppURL: bundleURL) {
                byBundleID[key] = descriptor
            } else if let name = running.localizedName, !name.isEmpty {
                byBundleID[key] = InstalledAppDescriptor(
                    bundleIdentifier: bundleID,
                    displayName: name,
                    aliases: [name],
                    appURL: running.bundleURL
                )
            }
        }

        return byBundleID.values.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    static func descriptor(forAppURL url: URL) -> InstalledAppDescriptor? {
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier,
              !bundleID.isEmpty else {
            return nil
        }

        let fileStem = url.deletingPathExtension().lastPathComponent
        let localizedDisplayName = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
        let infoDisplayName = bundle.infoDictionary?["CFBundleDisplayName"] as? String
        let localizedName = bundle.localizedInfoDictionary?["CFBundleName"] as? String
        let infoName = bundle.infoDictionary?["CFBundleName"] as? String

        let primaryName = [localizedDisplayName, infoDisplayName, fileStem, localizedName, infoName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? bundleID

        var aliases: [String] = []
        for candidate in [primaryName, fileStem, localizedDisplayName, infoDisplayName, localizedName, infoName] {
            if let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
               !trimmed.isEmpty,
               !aliases.contains(trimmed) {
                aliases.append(trimmed)
            }
        }

        return InstalledAppDescriptor(
            bundleIdentifier: bundleID,
            displayName: primaryName,
            aliases: aliases,
            appURL: url
        )
    }

    /// Resolves which curated suggested apps are installed on this Mac right now.
    static func installedSuggestedApps() -> [InstalledAppDescriptor] {
        var results: [InstalledAppDescriptor] = []
        var seen: Set<String> = []

        for suggestion in SuggestedNotificationApp.curated {
            for bundleID in suggestion.bundleIdentifiers {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                    continue
                }
                let descriptor = self.descriptor(forAppURL: url) ?? InstalledAppDescriptor(
                    bundleIdentifier: bundleID,
                    displayName: suggestion.fallbackName,
                    aliases: [suggestion.fallbackName],
                    appURL: url
                )
                let key = descriptor.bundleIdentifier.lowercased()
                if !seen.contains(key) {
                    seen.insert(key)
                    results.append(descriptor)
                }
                break
            }
        }
        return results
    }
}
