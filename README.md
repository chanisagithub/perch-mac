# Perch

A lightweight, native macOS notch utility built with Swift, SwiftUI, and AppKit. Perch blends into the MacBook hardware notch (and renders as a sleek floating pill on notchless or external displays) with native Liquid Glass styling and near-zero idle resource usage.

## Features

- **Now Playing** — Album artwork, playback controls, progress scrubber, brief track-change peeks, and adaptive accent colors/icons matching your media app.
- **Notification Glow** *(opt-in)* — Subtle ambient lighting around the notch contour (or floating pill) in the notifying app's brand, icon, or custom color. Includes **Pulse**, **Halo**, and **Minimal** styles, per-app rules, and an optional static unread rim that clears automatically when you switch to that app.
- **Coding Agents** — Live status for concurrent **Claude Code** and **Codex** sessions (*working*, *needs input*, *done*) showing project folder names only.
- **Power & Devices** — Battery/charging alerts, Bluetooth & AirPods audio connection notices, and live volume/mute peeks.
- **Optional Extras** *(off by default)* — Line-synced lyrics (LRCLIB), Weather (Open-Meteo), and rounded bottom screen corners.
- **Native macOS Craft** — Liquid Glass appearance, multi-display support, and automatic support for macOS **Reduce motion** and **Reduce transparency**.

## Requirements

- Apple Silicon Mac (`arm64`)
- macOS 27.2 or later
- Xcode 27.2 or later (with Command Line Tools installed)

## Install from Source

1. **Clone the repository**
   ```bash
   git clone https://github.com/chanisagithub/perch-mac.git
   cd perch-mac
   ```

2. **Build the Release app**
   ```bash
   ./Scripts/build.sh Release
   ```

3. **Install to `/Applications` and launch**
   ```bash
   cp -R build/DerivedData/Build/Products/Release/Perch.app /Applications/
   open /Applications/Perch.app
   ```

   Alternatively, package a drag-to-Applications disk image (`dist/Perch-<version>-arm64.dmg`):
   ```bash
   ./Scripts/create-dmg.sh
   open dist/Perch-*.dmg
   ```

4. **Open Settings** — Click the Perch icon in your menu bar (or hover over the notch and click the gear icon) to configure modules, display placement, and **Launch at Login**.

<details>
<summary><strong>Optional: Keep macOS permissions across rebuilds (self-signed certificate)</strong></summary>

By default, `./Scripts/build.sh` uses ad-hoc signing (`-`), which works immediately on your Mac. If you rebuild Perch often and want Accessibility permissions and Login Item state to persist across rebuilds without an Apple Developer account:

1. Open **Keychain Access** (`/System/Applications/Utilities/Keychain Access.app`).
2. Choose **Keychain Access → Certificate Assistant → Create a Certificate…**
3. Set **Name** to `Perch Local Dev`, **Identity Type** to `Self-Signed Root`, **Certificate Type** to `Code Signing`, and **Keychain** to `login`, then click **Create**.
4. In **Keychain Access → login → My Certificates**, double-click **Perch Local Dev**, expand **Trust**, and set **Code Signing** to **Always Trust**.
5. Rebuild with `./Scripts/build.sh Release` — the build script detects and uses `Perch Local Dev` automatically.

</details>

## Optional Feature Setup

- **Notification Glow:** Open **Perch → Settings → Notification Glow**, toggle it on, grant **Accessibility** access when prompted, and pick the apps you want to watch (use **Preview Glow** to test styles and colors anytime).
- **Coding Agents (Claude Code & Codex):** Open **Perch → Settings → Coding Agents** and click **Install** next to Claude Code or Codex. *(Codex requires approving user hooks once via `/hooks` inside Codex.)*
- **Run unit tests:**
  ```bash
  xcodebuild -project Perch.xcodeproj -scheme Perch -derivedDataPath build/DerivedData test
  ```

## Privacy & Permissions

- **Core features:** No special permissions required.
- **Notification Glow *(off by default)*:** Requires **Accessibility** access (`System Settings → Privacy & Security → Accessibility`) to detect incoming Notification Center banners. Reads only app names in memory — message text is never stored or logged.
- **Coding Agents:** Listens strictly on `127.0.0.1` with a local bearer token; never stores or forwards prompts or code.
- **Network usage:** Zero outbound network requests unless you enable **Synced Lyrics** (`lrclib.net`, track metadata only) or **Weather** (`open-meteo.com`, manual city name or optional Location Services).

## Uninstall

1. If installed, remove coding agent hooks in **Perch → Settings → Coding Agents → Uninstall**.
2. Disable **Launch at Login** in Perch, then quit the app.
3. Delete `/Applications/Perch.app`, `~/Library/Application Support/Perch`, and `~/Library/Caches/com.perch.mac`.
4. Clear preferences:
   ```bash
   defaults delete com.perch.mac
   ```
5. *(Optional)* Remove the `Perch Local Dev` certificate in **Keychain Access** if you created one.

## Credits

- Now Playing media integration uses [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause).
