# Perch

Lightweight native macOS notch utility built with Swift, SwiftUI, and AppKit.

**Priorities:** stability → near-zero idle resource use → smooth frame-rate-matched animations → features.

## Requirements

- macOS 27.2+ (`arm64`)
- Xcode 27.2+

## Persistent Local Signing Identity (Recommended)

To ensure macOS permissions and login-item state survive rebuilds without `sudo` or an Apple Developer account, create one self-signed Code Signing certificate in your login keychain:

1. Open **Keychain Access** (`/System/Applications/Utilities/Keychain Access.app`).
2. Choose **Keychain Access → Certificate Assistant → Create a Certificate…**
3. Set:
   - **Name:** `Perch Local Dev`
   - **Identity Type:** `Self-Signed Root`
   - **Certificate Type:** `Code Signing`
   - **Keychain:** `login`
4. Click **Create**.
5. Trust the certificate for code signing:
   - In **Keychain Access → login → My Certificates**, ensure only **one** `Perch Local Dev` certificate exists (delete any duplicates).
   - Double-click **Perch Local Dev**, expand **▸ Trust**, and set **Code Signing** to **Always Trust**.
   - Close the window and confirm with Touch ID or your password.
6. Verify with:
   ```bash
   security find-identity -v -p codesigning
   ```
   You should see `1 valid identities found` listing `"Perch Local Dev"`.
7. Optionally save `PERCH_CODE_SIGN_IDENTITY = Perch Local Dev` in `Config/LocalSigning.xcconfig` (gitignored) so direct Xcode builds also use it automatically.

## Build & Run

```bash
# Release build (auto-uses "Perch Local Dev" if present, else ad-hoc "-")
./Scripts/build.sh Release

# Launch
open build/DerivedData/Build/Products/Release/Perch.app
```

To run unit tests:

```bash
xcodebuild -project Perch.xcodeproj -scheme Perch -derivedDataPath build/DerivedData test
```

## Packaging a DMG for Distribution

Build a compressed drag-to-Applications disk image (`dist/Perch-<version>-arm64.dmg` + `.sha256`):

```bash
./Scripts/create-dmg.sh
```

For public distribution without macOS Gatekeeper warnings, sign with a **Developer ID Application** certificate (Apple Developer Program) and notarize via `notarytool`:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="perch-notary" \
./Scripts/create-dmg.sh
```

> **Note:** Builds created without a `Developer ID Application` certificate are ad-hoc signed. They run immediately on the build machine; on another Mac after downloading from the web, macOS Gatekeeper requires approving the app in **System Settings → Privacy & Security → Open Anyway**.

## Architecture

- **IslandWindow** (`Perch/Window/IslandWindow.swift`): Non-activating borderless `NSPanel` above the menu bar, on all Spaces and beside full-screen apps. Keeps one fixed-size transparent canvas per display; clicks outside the active island shape pass through.
- **ScreenGeometry** (`Perch/Window/ScreenGeometry.swift`): Detects the hardware notch via `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`, provides a fallback floating pill on notchless displays, and responds strictly to system notifications (display plug/unplug, resolution changes, clamshell, sleep/wake, Space switches, Reduce Motion).
- **IslandState** (`Perch/Core/IslandState.swift`): Pure deterministic state machine (`hidden`, `compact`, `peek`, `expanded`) with a priority queue (`agentNeedsInput > deviceOrPower > nowPlaying > idle`) and one-shot expiry scheduling (zero timers at steady state).
- **Modules** (`Perch/Core/IslandModule.swift`): Unified `IslandModule` protocol with lazy instantiation—disabled modules allocate nothing and run nothing.
- **Now Playing (M2)** (`Perch/Modules/Media/`): Replaceable `MediaProvider` protocol backed by vendored [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause, compiled into the app bundle by `Scripts/build-mediaremote-adapter.sh`). Runs in event-driven `stream` mode with exponential backoff reconnect (`1s → 30s`), guaranteed child cleanup on quit, off-main-thread ImageIO artwork downscaling (`128 px`, 2-image current/previous cache), and a progress bar timer active strictly while expanded and visibly playing.
- **Coding Agents (M3)** (`Perch/Modules/Agents/`): Event-driven `Network.framework` (`NWListener`) HTTP server bound strictly to `127.0.0.1` on an ephemeral port, protected by a 256-bit random bearer token stored in `~/Library/Application Support/Perch/agent-listener.json` (`0600`, deleted on quit/stop). Tracks multiple concurrent Claude Code and Codex sessions (`working` / `needs input` / `done` with project folder name only; never forwards, stores, or logs prompts or code).
- **Power & Devices (M4)** (`Perch/Modules/PowerDevices/`): Event-driven battery and charging notifications via public IOKit (`IOPSNotificationCreateRunLoopSource`), plus Bluetooth/AirPods output connection notices and live volume/mute peeks via public CoreAudio (`AudioObjectAddPropertyListenerBlock`)—zero polling and zero Bluetooth permission prompts. AirPods battery was evaluated on macOS 27.2 and intentionally omitted (no battery keys in `Bluetooth.plist`/`ioreg`/`IOPSCopyPowerSourcesInfo`, and private `IOBluetoothDevice` selectors require a Bluetooth prompt and could not be verified reliably).
- **Notification Glow (opt-in, off by default)** (`Perch/Modules/Notifications/`, `Perch/UI/NotchGlowOverlay.swift`): Event-driven macOS Notification Center watcher (`AXObserver` on `com.apple.notificationcenterui`) that softly illuminates the physical notch contour (or floating pill) in the notifying app's brand or dominant icon color (or a per-app custom color). Supports **Selected apps** or **All apps** scope, 3 styles (**Pulse**, **Halo**, **Minimal**), customizable intensity/duration, and an optional zero-CPU static unread rim that auto-clears the moment you switch to that app (`NSWorkspace.didActivateApplicationNotification`). Reads only app names in-memory—never stores or logs message contents.
- **Extras (M5, all off by default)** (`Perch/Modules/Extras/`):
  - **Line-synced lyrics (LRCLIB):** Fetches once per track off the main thread from `https://lrclib.net/api/get` sending track metadata only (`track_name`, `artist_name`, optional `album_name`/`duration`), cached on disk in `~/Library/Caches/com.perch.mac/lyrics/`. Reuses Now Playing's visibility-gated expanded progress tick (zero extra timers).
  - **Weather (Open-Meteo):** Fetches off the main thread from `https://api.open-meteo.com`, cached in `~/Library/Caches/com.perch.mac/weather.json`, refreshed at most once every 30 minutes and **only when viewed**. Supports manual city name (zero permissions) or opt-in Current Location via CoreLocation.
  - **Rounded bottom screen corners:** Static click-through `CAShapeLayer` corner masks on connected displays; zero windows allocated when off.
  - **Focus status (omitted):** Checked on macOS 27.2.1 under local self-signed builds — `INFocusStatusCenter` requires restricted Apple capabilities/entitlements backed by an Apple Developer provisioning profile, and `~/Library/DoNotDisturb/DB/` requires Full Disk Access (`Operation not permitted`). Omitted to keep local signing clean and least-privilege.
- **Settings** (`Perch/UI/SettingsView.swift`, `Perch/Core/SettingsStore.swift`): Lazily allocated `NSWindow` backed by `UserDefaults`, released on close.
- **Appearance (`Perch/UI/IslandTheme.swift`, `Perch/UI/AppAppearance.swift`)**: Native macOS Liquid Glass (`.glassEffect`, `GlassEffectContainer`, `.buttonStyle(.glass)`) and frosted glassmorphism across expanded/peek shells, floating pills, interactive controls, and Settings — keeping collapsed notched idle pitch-black for seamless hardware-bezel blending and zero idle compositing cost, and automatically respecting macOS **Reduce transparency** and **Reduce motion**. Adapts accent colors and replaces the header emblem with the active app's native macOS icon (`NSWorkspace`, downscaled off-main to `36×36 px`, capped 8-entry cache, zero bundled third-party brand assets). Both can be toggled in **Settings → Appearance**.

## Coding Agent Hooks

- **Claude Code:** Uses async (`"async": true`), non-blocking command hooks in `~/.claude/settings.json` (`UserPromptSubmit`, `PostToolUse`, `PostToolUseFailure`, `PermissionRequest`, `Notification`, `Stop`, `StopFailure`, `SessionEnd`) pointing to `~/Library/Application Support/Perch/perch-agent-hook.sh`. When Perch is not running, the script exits `0` immediately (`~6 ms`).
- **Codex (optional):** Supports Codex's `~/.codex/hooks.json` lifecycle hooks (`UserPromptSubmit`, `PostToolUse`, `PermissionRequest`, `Stop`, `Interrupt`, `SessionEnd`). Note: Codex requires reviewing and trusting user hooks once via `/hooks` inside Codex, and does not emit a dedicated hook event for non-tool interactive prompts outside `PermissionRequest`.
- Manage via **Perch → Settings → Coding Agents** or CLI:
  ```bash
  ./Scripts/manage-claude-hooks.sh preview   claude   # Show diff without modifying
  ./Scripts/manage-claude-hooks.sh install   claude   # Backup + merge into ~/.claude/settings.json
  ./Scripts/manage-claude-hooks.sh uninstall claude   # Cleanly remove only Perch entries
  ```

## Permissions

- **Core features (M1–M4):** None required. Launch at login uses `SMAppService.mainApp` and may show a standard macOS Login Items approval prompt in **System Settings → General → Login Items**.
- **Notification Glow (optional & off by default):** Requests `Accessibility` access (**System Settings → Privacy & Security → Accessibility**) only if you enable **Notification Glow** so Perch can observe incoming macOS Notification Center banners via `AXObserver`. Notification message text is never stored or logged.
- **Weather with Current Location (M5, optional & off by default):** Requests `Location Services` (`When In Use`) only if you turn on **Weather** and enable **Use current location**. If refused, Perch continues working cleanly using manual city names.

## Outbound Network Requests

Perch makes **zero** outbound requests unless you explicitly enable M5 extras:
- **Synced Lyrics (off by default):** `https://lrclib.net/api/get` (track metadata only).
- **Weather (off by default):** `https://api.open-meteo.com/v1/forecast` (and `https://geocoding-api.open-meteo.com/v1/search` when resolving a manual city name).

## Private or Undocumented APIs

- **Screen lock notifications:** `DistributedNotificationCenter` observers for `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked` in [ScreenGeometry.swift](Perch/Window/ScreenGeometry.swift): undocumented macOS lock/unlock notifications used strictly to hide the island and halt work while the screen is locked. Supplemented by public `NSWorkspace.sessionDidResignActiveNotification` / `sessionDidBecomeActiveNotification`.
- **MediaRemote via `mediaremote-adapter`:** [MediaRemoteAdapterProvider.swift](Perch/Modules/Media/MediaRemoteAdapterProvider.swift) invokes Apple's platform binary `/usr/bin/perl` with vendored `ThirdParty/mediaremote-adapter` (`MediaRemoteAdapter.framework`), which accesses Apple's private `MediaRemote.framework` (required since macOS 15.4 restricted direct third-party MediaRemote access). Isolated behind `MediaProvider` so it can be replaced cleanly if Apple restricts it.

## Uninstall

1. Remove coding agent hooks via **Perch → Settings → Coding Agents → Uninstall** (or `./Scripts/manage-claude-hooks.sh uninstall claude`).
2. Disable **Launch at Login** in the Perch menu bar item (or **Settings**), then quit Perch.
3. Delete the app bundle (`build/` or `/Applications/Perch.app` if copied there), `~/Library/Application Support/Perch`, and `~/Library/Caches/com.perch.mac`.
4. Remove stored preferences:
   ```bash
   defaults delete com.perch.mac
   ```
5. *(Optional)* Remove the `Perch Local Dev` certificate from **Keychain Access → login**.
