#!/usr/bin/env bash
set -euo pipefail

# Compiles vendored ungive/mediaremote-adapter (BSD-3-Clause) for arm64 macOS
# directly with Apple clang (no CMake required) and places the framework, Perl
# runner, and test client into the target destination directory.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_DIR="${ROOT_DIR}/ThirdParty/mediaremote-adapter"
OUT_DIR="${1:-${BUILT_PRODUCTS_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/MediaRemoteAdapter}"
MIN_MACOS="${MACOSX_DEPLOYMENT_TARGET:-27.2}"
SIGN_ID="${PERCH_CODE_SIGN_IDENTITY:-${EXPANDED_CODE_SIGN_IDENTITY:-}}"
if [ -z "${SIGN_ID}" ]; then
  SIGN_ID="-"
fi

FW_DIR="${OUT_DIR}/MediaRemoteAdapter.framework"
FW_BIN="${FW_DIR}/Versions/A/MediaRemoteAdapter"
TEST_BIN="${OUT_DIR}/MediaRemoteAdapterTestClient"
SCRIPT_DST="${OUT_DIR}/mediaremote-adapter.pl"

mkdir -p "${OUT_DIR}"

# Skip recompilation when outputs are newer than all vendored sources.
NEEDS_BUILD=0
if [ ! -f "${FW_BIN}" ] || [ ! -f "${TEST_BIN}" ] || [ ! -f "${SCRIPT_DST}" ]; then
  NEEDS_BUILD=1
else
  if [ -n "$(find "${SRC_DIR}" -type f -newer "${FW_BIN}" 2>/dev/null | head -n 1)" ]; then
    NEEDS_BUILD=1
  fi
fi

if [ "${NEEDS_BUILD}" -eq 0 ]; then
  exit 0
fi

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf "${FW_DIR}"
mkdir -p "${FW_DIR}/Versions/A/Headers" "${FW_DIR}/Versions/A/Resources"

xcrun --sdk macosx clang -arch arm64 -isysroot "${SDK_PATH}" -mmacosx-version-min="${MIN_MACOS}" \
  -dynamiclib -fobjc-arc -fvisibility=default -O2 \
  -install_name "@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" \
  -I"${SRC_DIR}/include" -I"${SRC_DIR}/src" \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  "${SRC_DIR}/src/adapter/env.m" \
  "${SRC_DIR}/src/adapter/get.m" \
  "${SRC_DIR}/src/adapter/globals.m" \
  "${SRC_DIR}/src/adapter/keys.m" \
  "${SRC_DIR}/src/adapter/now_playing.m" \
  "${SRC_DIR}/src/adapter/repeat.m" \
  "${SRC_DIR}/src/adapter/seek.m" \
  "${SRC_DIR}/src/adapter/send.m" \
  "${SRC_DIR}/src/adapter/shuffle.m" \
  "${SRC_DIR}/src/adapter/speed.m" \
  "${SRC_DIR}/src/adapter/stream.m" \
  "${SRC_DIR}/src/adapter/commands.m" \
  "${SRC_DIR}/src/adapter/test.m" \
  "${SRC_DIR}/src/private/MediaRemote.m" \
  "${SRC_DIR}/src/utility/Debounce.m" \
  "${SRC_DIR}/src/utility/helpers.m" \
  -o "${FW_BIN}"

cp "${SRC_DIR}/include/MediaRemoteAdapter.h" "${FW_DIR}/Versions/A/Headers/"
cat > "${FW_DIR}/Versions/A/Resources/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
  <key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>MediaRemoteAdapter</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>0.1.0</string>
</dict>
</plist>
EOF

ln -s A "${FW_DIR}/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "${FW_DIR}/MediaRemoteAdapter"
ln -s Versions/Current/Headers "${FW_DIR}/Headers"
ln -s Versions/Current/Resources "${FW_DIR}/Resources"

xcrun --sdk macosx clang -arch arm64 -isysroot "${SDK_PATH}" -mmacosx-version-min="${MIN_MACOS}" \
  -fobjc-arc -O2 -Wno-gnu-folding-constant \
  -I"${SRC_DIR}/src/test" \
  -framework Foundation -framework MediaPlayer \
  "${SRC_DIR}/src/test/main.m" \
  "${SRC_DIR}/src/test/NowPlayingTest.m" \
  -o "${TEST_BIN}"

cp "${SRC_DIR}/bin/mediaremote-adapter.pl" "${SCRIPT_DST}"
cp "${SRC_DIR}/LICENSE" "${OUT_DIR}/LICENSE"
chmod +x "${SCRIPT_DST}"

# Sign bundled helper artifacts (ad-hoc fallback if identity cannot sign nested helpers)
/usr/bin/codesign --force --deep --sign - "${FW_DIR}"
/usr/bin/codesign --force --sign - "${TEST_BIN}"
