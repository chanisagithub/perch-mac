import AppKit
import ApplicationServices
import CoreAudio
import Foundation

/// Pure, unit-testable heuristics that distinguish real clicked browser media playback
/// (e.g. YouTube watch pages, YouTube Music, Spotify Web) from inline thumbnail hover previews
/// and Shorts/Reels feed snippets.
enum BrowserMediaPreviewFilter {
    private static let browserBundlePrefixes: [String] = [
        "com.apple.safari",
        "com.apple.webkit",
        "com.google.chrome",
        "company.thebrowser.browser",
        "company.thebrowser.dia",
        "com.brave.browser",
        "org.mozilla.firefox",
        "app.zen-browser",
        "com.microsoft.edgemac",
        "com.operasoftware.opera",
        "com.vivaldi.vivaldi",
        "com.kagi.kagimacos",
        "org.chromium.chromium",
    ]

    private static let genericFeedTitles: Set<String> = [
        "youtube",
        "home - youtube",
        "subscriptions - youtube",
        "explore - youtube",
        "history - youtube",
        "watch later - youtube",
        "liked videos - youtube",
        "library - youtube",
        "you - youtube",
        "feed - youtube",
        "trending - youtube",
        "shorts",
        "shorts - youtube",
        "youtube shorts",
        "instagram",
        "reels",
        "reels · instagram",
        "reels • instagram",
        "instagram reels",
        "explore · instagram",
        "explore • instagram",
        "tiktok",
        "tiktok - make your day",
        "for you - tiktok",
        "following - tiktok",
        "facebook",
        "watch - facebook",
        "reels - facebook",
        "video - facebook",
        "x",
        "home / x",
        "explore / x",
        "twitter",
        "home / twitter",
        "reddit",
        "reddit - dive into anything",
        "reddit - the heart of the internet",
        "linkedin",
        "feed | linkedin",
        "twitch",
        "browse - twitch",
    ]

    private static let domainOnlyArtists: Set<String> = [
        "youtube.com",
        "www.youtube.com",
        "m.youtube.com",
        "youtu.be",
        "instagram.com",
        "www.instagram.com",
        "tiktok.com",
        "www.tiktok.com",
        "facebook.com",
        "www.facebook.com",
        "x.com",
        "twitter.com",
        "reddit.com",
        "www.reddit.com",
    ]

    private static let browserWindowSuffixes: [String] = [
        " - google chrome",
        " — mozilla firefox",
        " - mozilla firefox",
        " - brave",
        " - microsoft edge",
        " - arc",
        " - opera",
        " - vivaldi",
        " - safari",
        " - orion",
        " - zen browser",
    ]

    static func isWebBrowser(bundleIdentifier: String) -> Bool {
        let lower = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return browserBundlePrefixes.contains { prefix in
            lower == prefix || lower.hasPrefix(prefix + ".")
        }
    }

    /// Maps a user-facing browser bundle ID to the CoreAudio process bundle ID prefixes
    /// that output audio for that browser (e.g. `com.apple.Safari` → `com.apple.webkit`).
    static func audioProcessBundlePrefixes(forBrowserBundleID bundleID: String) -> [String] {
        let lower = bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "com.apple.safari" || lower.hasPrefix("com.apple.webkit") {
            return ["com.apple.webkit", "com.apple.safari"]
        }
        if lower == "com.google.chrome" || lower.hasPrefix("com.google.chrome.") {
            return ["com.google.chrome"]
        }
        if lower.hasPrefix("company.thebrowser.browser") {
            return ["company.thebrowser.browser"]
        }
        if lower.hasPrefix("company.thebrowser.dia") {
            return ["company.thebrowser.dia"]
        }
        if lower.hasPrefix("com.brave.browser") {
            return ["com.brave.browser"]
        }
        if lower.hasPrefix("org.mozilla.firefox") {
            return ["org.mozilla.firefox"]
        }
        if lower.hasPrefix("com.microsoft.edgemac") {
            return ["com.microsoft.edgemac"]
        }
        if lower.hasPrefix("com.operasoftware.opera") {
            return ["com.operasoftware.opera"]
        }
        if lower.hasPrefix("com.vivaldi.vivaldi") {
            return ["com.vivaldi.vivaldi"]
        }
        if lower.hasPrefix("com.kagi.kagimacos") {
            return ["com.kagi.kagimacos", "com.apple.webkit"]
        }
        if lower.hasPrefix("org.chromium.chromium") {
            return ["org.chromium.chromium"]
        }
        return lower.isEmpty ? [] : [lower]
    }

    /// Normalizes a tab or track title by stripping leading notification badge counts (e.g. `(3) YouTube`),
    /// trimming whitespace, and lowercasing.
    static func normalizeTitle(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Strip leading browser unread badge prefix like "(3) " or "(99+) "
        if value.hasPrefix("("), let closeIdx = value.firstIndex(of: ")") {
            let inside = value[value.index(after: value.startIndex)..<closeIdx]
            let isNumericBadge = !inside.isEmpty && inside.allSatisfy { $0.isNumber || $0 == "+" }
            if isNumericBadge {
                let after = value.index(after: closeIdx)
                value = String(value[after...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Collapse whitespace
        return value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func stripBrowserWindowSuffix(_ rawWindowTitle: String) -> String {
        var cleaned = normalizeTitle(rawWindowTitle)

        // Chrome/Edge with profiles can append " - google chrome - personal"
        for suffix in browserWindowSuffixes {
            if let range = cleaned.range(of: suffix, options: .backwards) {
                let tail = cleaned[range.upperBound...]
                if tail.isEmpty || tail.hasPrefix(" - ") || tail.hasPrefix(" (") {
                    cleaned = String(cleaned[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    break
                }
            }
        }
        return cleaned
    }

    static func isGenericFeedOrPreviewTitle(_ rawTitle: String) -> Bool {
        let normalized = normalizeTitle(rawTitle)
        guard !normalized.isEmpty else { return true }
        return genericFeedTitles.contains(normalized)
    }

    static func isDomainOnlyArtist(_ rawArtist: String) -> Bool {
        let normalized = rawArtist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty || domainOnlyArtists.contains(normalized)
    }

    /// Layer 2: Immediate metadata filter for unmistakable browser hover/feed/short preview stubs.
    static func shouldImmediatelyRejectBrowserPreview(track: NowPlayingTrack) -> Bool {
        guard isWebBrowser(bundleIdentifier: track.bundleIdentifier) else { return false }

        // 1. Generic site/feed/shorts/reels tab title fallback (e.g. "YouTube", "(2) YouTube", "Shorts - YouTube").
        if isGenericFeedOrPreviewTitle(track.title) {
            return true
        }

        let normalizedTitle = normalizeTitle(track.title)
        let hasNoAttribution = isDomainOnlyArtist(track.artist) && track.album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        // 2. Unattributed stub preview snippet (no artist/channel, no album, no artwork, and missing/very short duration).
        if hasNoAttribution && track.artworkKey == nil && (track.duration == 0 || track.duration <= 20) {
            return true
        }

        // 3. Explicit YouTube Shorts / Reels tags on short clips without album metadata.
        if (normalizedTitle.contains("#shorts") || normalizedTitle.contains("#reels")),
           track.duration > 0, track.duration <= 65 {
            return true
        }

        return false
    }

    /// Layer 4 (opportunistic when Accessibility is already trusted):
    /// Detects when the frontmost browser tab is still a YouTube/social feed, search, or channel page
    /// rather than the clicked video's watch page (catching even unmuted, long-hovered inline previews).
    static func isFrontmostBrowserOnFeedPage(
        frontmostWindowTitle: String?,
        track: NowPlayingTrack
    ) -> Bool {
        guard let rawWindowTitle = frontmostWindowTitle,
              !rawWindowTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }

        let pageTitle = stripBrowserWindowSuffix(rawWindowTitle)
        guard !pageTitle.isEmpty else { return false }

        // 1. Frontmost browser tab is explicitly a home/feed/subscriptions/shorts/reels page.
        if isGenericFeedOrPreviewTitle(pageTitle) {
            return true
        }

        // 2. Frontmost browser tab is a YouTube browse/search/channel page (`"<Query> - YouTube"`)
        //    whose title does not match the hovered video's title (a clicked video navigates to `"<Video Title> - YouTube"`).
        if pageTitle.hasSuffix(" - youtube") && !pageTitle.hasSuffix(" - youtube music") {
            let youtubeTabSubject = String(pageTitle.dropLast(" - youtube".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedTrackTitle = normalizeTitle(track.title)

            if !youtubeTabSubject.isEmpty && !normalizedTrackTitle.isEmpty {
                let titlesMatch = youtubeTabSubject.contains(normalizedTrackTitle)
                    || normalizedTrackTitle.contains(youtubeTabSubject)
                    || sharesSignificantWords(youtubeTabSubject, normalizedTrackTitle)
                if !titlesMatch {
                    return true
                }
            }
        }

        return false
    }

    private static func sharesSignificantWords(_ lhs: String, _ rhs: String) -> Bool {
        let lhsWords = significantWords(lhs)
        let rhsWords = significantWords(rhs)
        guard !lhsWords.isEmpty, !rhsWords.isEmpty else { return false }
        let overlap = lhsWords.intersection(rhsWords).count
        let smaller = min(lhsWords.count, rhsWords.count)
        return overlap >= max(1, (smaller + 1) / 2)
    }

    private static func significantWords(_ text: String) -> Set<String> {
        let tokens = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
        return Set(tokens.filter { $0.count >= 3 })
    }
}

/// Zero-permission public CoreAudio query checking whether a browser's audio helper process
/// is actively outputting audio (`kAudioProcessPropertyIsRunningOutput != 0`).
/// Muted YouTube hover previews report `false`; real clicked unmuted playback reports `true`.
enum CoreAudioProcessActivityChecker {
    static func isBrowserProducingAudio(bundleIdentifier: String) -> Bool? {
        let prefixes = BrowserMediaPreviewFilter.audioProcessBundlePrefixes(forBrowserBundleID: bundleIdentifier)
        guard !prefixes.isEmpty else { return nil }

        var listAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        let sizeStatus = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &listAddress,
            0,
            nil,
            &dataSize
        )
        guard sizeStatus == noErr else { return nil }
        guard dataSize > 0 else { return false }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var processIDs = [AudioObjectID](repeating: 0, count: count)
        let readStatus = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &listAddress,
            0,
            nil,
            &dataSize,
            &processIDs
        )
        guard readStatus == noErr else { return nil }

        var bundleAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        for objectID in processIDs {
            var cfBundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let bStatus = AudioObjectGetPropertyData(objectID, &bundleAddress, 0, nil, &bundleSize, &cfBundle)
            guard bStatus == noErr, let processBundleID = cfBundle?.takeRetainedValue() as String? else {
                continue
            }

            let lower = processBundleID.lowercased()
            let matchesBrowser = prefixes.contains { prefix in
                lower == prefix || lower.hasPrefix(prefix + ".")
            }
            guard matchesBrowser else { continue }

            var isRunning: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            let rStatus = AudioObjectGetPropertyData(objectID, &runningAddress, 0, nil, &runningSize, &isRunning)
            if rStatus == noErr && isRunning != 0 {
                return true
            }
        }

        return false
    }
}

/// Opportunistic zero-prompt Accessibility reader that checks the frontmost browser window's title
/// strictly when Accessibility access is already trusted (never triggers a permission prompt).
enum FrontmostBrowserWindowTitleReader {
    @MainActor
    static func focusedWindowTitle(forBundleIdentifier bundleIdentifier: String) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let frontBundleID = frontApp.bundleIdentifier,
              frontBundleID.caseInsensitiveCompare(bundleIdentifier) == .orderedSame else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.10)

        let windowElement: AXUIElement? = copyAXElement(appElement, attribute: kAXFocusedWindowAttribute)
            ?? copyAXElement(appElement, attribute: kAXMainWindowAttribute)
        guard let windowElement else { return nil }

        var titleRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(windowElement, kAXTitleAttribute as CFString, &titleRef)
        guard err == .success, let title = titleRef as? String else {
            return nil
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func copyAXElement(_ parent: AXUIElement, attribute: String) -> AXUIElement? {
        var ref: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(parent, attribute as CFString, &ref)
        guard err == .success, let value = ref, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }
}
