# Perch

A lightweight, native macOS notch utility built with Swift, SwiftUI, and AppKit. Perch blends into the MacBook hardware notch (and renders as a sleek floating pill on notchless or external displays) with native Liquid Glass styling and near-zero idle resource usage.

## Features

- **AirDrop Drop Zone & Shelf** — Drag files, folders, promised files (Photos, Mail, Safari), links, text, or images onto the notch to hand off to Apple's AirDrop picker or park temporarily on an in-memory **Shelf** (up to 20 items, drag-out to Finder/Mail/Slack, configurable auto-expiry, lazy `<= 64 pt` Quick Look thumbnails released on collapse). Includes a **"Send via AirDrop…"** menu bar item for keyboard and VoiceOver access.
- **Now Playing** — Album artwork, playback controls, progress scrubber, brief track-change peeks, and adaptive accent colors/icons matching your media app.
- **Notification Glow** *(opt-in)* — Subtle ambient lighting around the notch contour (or floating pill) in the notifying app's brand, icon, or custom color. Includes **Pulse**, **Halo**, and **Minimal** styles, per-app rules, and an optional static unread rim that clears automatically when you switch to that app.
- **Coding Agents** — Live status for concurrent **Claude Code** and **Codex** sessions (*working*, *needs input*, *done*) showing project folder names only.
- **Power & Devices** — Battery/charging alerts, Bluetooth & AirPods audio connection notices, and live volume/mute peeks.
- **Apple Shortcuts (App Intents)** — Trigger Perch natively from Apple Shortcuts and Spotlight with **Start Island Timer** (with pause/resume/+1m/stop controls in the expanded island), **Stop Island Timer**, and **Show Island Message**.
- **First-Launch Walkthrough** — Short, skippable 4-step setup guide for Coding Agents hooks, Notification Glow Accessibility access, and Launch at Login (re-open anytime from **Perch → Setup Walkthrough…**).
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
<summary><strong>Code signing: Apple Shortcuts & persistent macOS permissions</strong></summary>

`./Scripts/build.sh` automatically selects the best valid signing identity in your Keychain in this order:
1. `Developer ID Application` (distribution)
2. `Apple Development` (**recommended** — free Apple ID works, required by macOS for **Apple Shortcuts / App Intents** registration, and keeps permissions stable across rebuilds)
3. `Perch Local Dev` (trusted self-signed cert — keeps Accessibility/Login Item state stable, but does not carry an Apple Team ID for Shortcuts)
4. Ad-hoc (`-`) fallback

To create a free **Apple Development** certificate:
1. Open **Xcode → Settings → Accounts** and sign in with your Apple ID.
2. Select your Personal Team, click **Manage Certificates…**, click **`+`**, and choose **Apple Development**.
3. Rebuild with `./Scripts/build.sh Release` and copy `Perch.app` into `/Applications`.

</details>

## Optional Feature Setup

- **AirDrop Drop Zone & Shelf:** Enabled by default. Configure **Show drop targets** (*Near the notch* or *As soon as a file drag starts*) and **Shelf auto-expiry** (default 24 hours) under **Perch → Settings → AirDrop & Shelf**, or use **Perch menu bar → Send via AirDrop…** without dragging.
  - **Limits:** AirDrop is exposed to macOS apps solely through Apple's public `NSSharingService(named: .sendViaAirDrop)` system picker. Perch does not list nearby devices in the island or preselect recipients, never uses private frameworks, and never claims a transfer was "delivered" or "accepted" (it shows *"Sent"* only after the system `didShareItems` callback, and shows nothing if you close the picker). On macOS 27+, holding a drag at the very top screen edge can trigger Mission Control; switch **Show drop targets** to *As soon as a file drag starts* if you prefer not to drag to the top edge.
- **Notification Glow:** Open **Perch → Settings → Notification Glow**, toggle it on, grant **Accessibility** access when prompted, and pick the apps you want to watch (use **Preview Glow** to test styles and colors anytime).
- **Coding Agents (Claude Code & Codex):** Open **Perch → Settings → Coding Agents** and click **Install** next to Claude Code or Codex. *(Codex requires approving user hooks once via `/hooks` inside Codex.)*
- **Apple Shortcuts:** Requires signing with an Apple-issued certificate (a free **Apple Development** cert in Xcode works; `./Scripts/build.sh` picks it up automatically) and copying `Perch.app` to `/Applications`. Then open **Shortcuts**, create a shortcut (`⌘N`), and search **Perch** for **Start Island Timer**, **Stop Island Timer**, or **Show Island Message** (presets also appear under **App Shortcuts** and Spotlight).
- **Setup Walkthrough:** Opens automatically on first launch and can be reopened anytime from the menu bar (**Perch → Setup Walkthrough…**) or **Settings → Shortcuts & Diagnostics**.
- **Run unit tests:**
  ```bash
  xcodebuild -project Perch.xcodeproj -scheme Perch -derivedDataPath build/DerivedData test
  ```

## Privacy & Permissions

- **Core features (including AirDrop Drop Zone & Shelf):** No special permissions required. Drag detection uses `NSEvent.addGlobalMonitorForEvents` for mouse drag/up events only (no Accessibility, Bluetooth, Local Network, or Files & Folders permission needed). Original files and folders are held by URL without copying; temporary copies for file promises, raw images, or AirDrop text live under `~/Library/Caches/com.perch.mac/Drops/<uuid>/`, are deleted on share/failure/cancel/shelf-removal/expiry, and orphaned folders are swept at launch. Filenames and file contents are never logged.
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
