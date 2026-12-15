#!/usr/bin/env bash
set -euo pipefail

# Packages Perch.app into a compressed drag-to-Applications DMG for distribution.
#
# Usage:
#   ./Scripts/create-dmg.sh
#
# Optional environment variables for signed/notarized public releases:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE="perch-notary"   # keychain profile created via `xcrun notarytool store-credentials`
#   SKIP_BUILD=1                    # reuse existing build/DerivedData/Build/Products/Release/Perch.app

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="${ROOT_DIR}/build/DerivedData/Build/Products/Release/Perch.app"
DIST_DIR="${ROOT_DIR}/dist"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/perch-dmg-stage.XXXXXX")"
RW_DMG="${STAGE_DIR}/Perch-rw.dmg"
MOUNT_DIR=""

cleanup() {
  if [ -n "${MOUNT_DIR}" ] && [ -d "${MOUNT_DIR}" ]; then
    hdiutil detach "${MOUNT_DIR}" -force >/dev/null 2>&1 || true
  fi
  rm -rf "${STAGE_DIR}"
}
trap cleanup EXIT

if [ "${SKIP_BUILD:-0}" != "1" ]; then
  echo "==> Building Release Perch.app..."
  "${ROOT_DIR}/Scripts/build.sh" Release
fi

if [ ! -d "${APP_PATH}" ]; then
  echo "Error: Release app not found at ${APP_PATH}" >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${APP_PATH}/Contents/Info.plist" 2>/dev/null || echo "0.1.0")"
ARCH="$(uname -m)"
DMG_NAME="Perch-${VERSION}-${ARCH}.dmg"
FINAL_DMG="${DIST_DIR}/${DMG_NAME}"
VOLUME_NAME="Perch"

mkdir -p "${DIST_DIR}"
rm -f "${FINAL_DMG}" "${FINAL_DMG}.sha256"

# Copy app into clean staging folder
PAYLOAD_DIR="${STAGE_DIR}/payload"
mkdir -p "${PAYLOAD_DIR}/.background"
ditto "${APP_PATH}" "${PAYLOAD_DIR}/Perch.app"

# Optional Developer ID re-signing (inside-out with Hardened Runtime & secure timestamp)
if [ -n "${SIGN_IDENTITY:-}" ]; then
  echo "==> Signing nested binaries & Perch.app with '${SIGN_IDENTITY}' (Hardened Runtime)..."
  ADAPTER_DIR="${PAYLOAD_DIR}/Perch.app/Contents/Resources/MediaRemoteAdapter"
  if [ -d "${ADAPTER_DIR}/MediaRemoteAdapter.framework" ]; then
    codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY}" \
      "${ADAPTER_DIR}/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter"
    codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY}" \
      "${ADAPTER_DIR}/MediaRemoteAdapter.framework"
  fi
  if [ -f "${ADAPTER_DIR}/MediaRemoteAdapterTestClient" ]; then
    codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY}" \
      "${ADAPTER_DIR}/MediaRemoteAdapterTestClient"
  fi
  ENTITLEMENTS_ARGS=()
  if [ -f "${ROOT_DIR}/Perch/Perch.entitlements" ]; then
    ENTITLEMENTS_ARGS=(--entitlements "${ROOT_DIR}/Perch/Perch.entitlements")
  fi
  codesign --force --options runtime --timestamp \
    "${ENTITLEMENTS_ARGS[@]}" \
    --sign "${SIGN_IDENTITY}" \
    "${PAYLOAD_DIR}/Perch.app"
fi

echo "==> Verifying Perch.app code signature..."
codesign --verify --deep --strict "${PAYLOAD_DIR}/Perch.app"

# Add /Applications drop target symlink and custom Retina background
ln -s /Applications "${PAYLOAD_DIR}/Applications"
swift "${ROOT_DIR}/Scripts/generate-dmg-background.swift" "${PAYLOAD_DIR}/.background/background.png"

# Use app icon as DMG volume icon
if [ -f "${PAYLOAD_DIR}/Perch.app/Contents/Resources/AppIcon.icns" ]; then
  cp "${PAYLOAD_DIR}/Perch.app/Contents/Resources/AppIcon.icns" "${PAYLOAD_DIR}/.VolumeIcon.icns"
fi

echo "==> Creating temporary read-write disk image..."
hdiutil create \
  -volname "${VOLUME_NAME}" \
  -srcfolder "${PAYLOAD_DIR}" \
  -ov \
  -format UDRW \
  -fs HFS+ \
  -size 32m \
  "${RW_DMG}" >/dev/null

echo "==> Mounting image to configure Finder drag-to-Applications layout..."
ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "${RW_DMG}")"
DEVICE="$(echo "${ATTACH_OUT}" | awk '/^\/dev\// {print $1; exit}')"
MOUNT_DIR="$(echo "${ATTACH_OUT}" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [ -z "${MOUNT_DIR}" ] || [ ! -d "${MOUNT_DIR}" ]; then
  echo "Error: Failed to determine mounted DMG path" >&2
  exit 1
fi

# Mark custom volume icon attribute if SetFile is available
SETFILE_BIN="$(xcrun -f SetFile 2>/dev/null || true)"
if [ -n "${SETFILE_BIN}" ] && [ -f "${MOUNT_DIR}/.VolumeIcon.icns" ]; then
  "${SETFILE_BIN}" -a C "${MOUNT_DIR}" || true
fi

# Configure clean Finder window bounds, icon size, background, and positions (best-effort)
if osascript <<EOF >/dev/null 2>&1
tell application "Finder"
  tell disk "${VOLUME_NAME}"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 140, 800, 520}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 96
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.png"
    set position of item "Perch.app" of container window to {165, 185}
    set position of item "Applications" of container window to {435, 185}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
then
  echo "    Configured Finder window layout."
else
  echo "    Note: Skipped Finder visual layout (Finder AppleEvents unavailable); DMG contents remain intact."
fi

# Ensure Spotlight does not keep files open before detaching
rm -rf "${MOUNT_DIR}/.fseventsd" "${MOUNT_DIR}/.Trashes" 2>/dev/null || true
sync

echo "==> Detaching temporary disk image..."
for attempt in 1 2 3 4 5; do
  if hdiutil detach "${DEVICE}" >/dev/null 2>&1; then
    MOUNT_DIR=""
    break
  fi
  sleep 1
done
if [ -n "${MOUNT_DIR}" ]; then
  hdiutil detach "${DEVICE}" -force >/dev/null 2>&1 || true
  MOUNT_DIR=""
fi

echo "==> Compressing final read-only DMG (${DMG_NAME})..."
hdiutil convert "${RW_DMG}" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -ov \
  -o "${FINAL_DMG}" >/dev/null

# Optional DMG signing and Apple notarization
if [ -n "${SIGN_IDENTITY:-}" ]; then
  echo "==> Signing DMG with '${SIGN_IDENTITY}'..."
  codesign --force --timestamp --sign "${SIGN_IDENTITY}" "${FINAL_DMG}"
fi

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "==> Submitting DMG for Apple notarization (profile: ${NOTARY_PROFILE})..."
  xcrun notarytool submit "${FINAL_DMG}" --keychain-profile "${NOTARY_PROFILE}" --wait
  echo "==> Stapling notarization ticket..."
  xcrun stapler staple "${FINAL_DMG}"
fi

echo "==> Verifying final DMG integrity..."
hdiutil verify "${FINAL_DMG}" >/dev/null

# Write SHA-256 checksum sidecar for release publishing
(cd "${DIST_DIR}" && shasum -a 256 "${DMG_NAME}" > "${DMG_NAME}.sha256")

echo ""
echo "Created DMG: ${FINAL_DMG}"
echo "Size:        $(du -h "${FINAL_DMG}" | awk '{print $1}')"
echo "SHA-256:     $(cat "${FINAL_DMG}.sha256")"
