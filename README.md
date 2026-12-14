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

## Architecture

- **IslandWindow** (`Perch/Window/IslandWindow.swift`): Non-activating borderless `NSPanel` above the menu bar, on all Spaces and beside full-screen apps. Keeps one fixed-size transparent canvas per display; clicks outside the active island shape pass through.
- **ScreenGeometry** (`Perch/Window/ScreenGeometry.swift`): Detects the hardware notch via `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`, provides a fallback floating pill on notchless displays, and responds strictly to system notifications (display plug/unplug, resolution changes, clamshell, sleep/wake, Space switches, Reduce Motion).
- **IslandState** (`Perch/Core/IslandState.swift`): Pure deterministic state machine (`hidden`, `compact`, `peek`, `expanded`) with a priority queue (`agentNeedsInput > deviceOrPower > nowPlaying > idle`) and one-shot expiry scheduling (zero timers at steady state).
- **Modules** (`Perch/Core/IslandModule.swift`): Unified `IslandModule` protocol with lazy instantiation—disabled modules allocate nothing and run nothing.
- **Now Playing (M2)** (`Perch/Modules/Media/`): Replaceable `MediaProvider` protocol backed by vendored [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause, compiled into the app bundle by `Scripts/build-mediaremote-adapter.sh`). Runs in event-driven `stream` mode with exponential backoff reconnect (`1s → 30s`), guaranteed child cleanup on quit, off-main-thread ImageIO artwork downscaling (`128 px`, 2-image current/previous cache), and a progress bar timer active strictly while expanded and visibly playing.
- **Settings** (`Perch/UI/SettingsView.swift`, `Perch/Core/SettingsStore.swift`): Lazily allocated `NSWindow` backed by `UserDefaults`, released on close.

## Permissions

- **Milestone 1–2:** None required. Launch at login uses `SMAppService.mainApp` and may show a standard macOS Login Items approval prompt in **System Settings → General → Login Items**.

## Private or Undocumented APIs

- **Screen lock notifications:** `DistributedNotificationCenter` observers for `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked` in [ScreenGeometry.swift](Perch/Window/ScreenGeometry.swift): undocumented macOS lock/unlock notifications used strictly to hide the island and halt work while the screen is locked. Supplemented by public `NSWorkspace.sessionDidResignActiveNotification` / `sessionDidBecomeActiveNotification`.
- **MediaRemote via `mediaremote-adapter`:** [MediaRemoteAdapterProvider.swift](Perch/Modules/Media/MediaRemoteAdapterProvider.swift) invokes Apple's platform binary `/usr/bin/perl` with vendored `ThirdParty/mediaremote-adapter` (`MediaRemoteAdapter.framework`), which accesses Apple's private `MediaRemote.framework` (required since macOS 15.4 restricted direct third-party MediaRemote access). Isolated behind `MediaProvider` so it can be replaced cleanly if Apple restricts it.

## Uninstall

1. Disable **Launch at Login** in the Perch menu bar item (or **Settings**), then quit Perch.
2. Delete the app bundle (`build/` or `/Applications/Perch.app` if copied there).
3. Remove stored preferences:
   ```bash
   defaults delete com.perch.mac
   ```
4. *(Optional)* Remove the `Perch Local Dev` certificate from **Keychain Access → login**.
