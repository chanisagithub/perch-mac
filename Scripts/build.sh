#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-Release}"
DERIVED_DATA="${ROOT_DIR}/build/DerivedData"
PREFERRED_IDENTITY="${PERCH_CODE_SIGN_IDENTITY:-Perch Local Dev}"

if security find-identity -v -p codesigning | grep -Fq "\"${PREFERRED_IDENTITY}\""; then
  SIGN_IDENTITY="${PREFERRED_IDENTITY}"
  echo "Signing with persistent local identity: ${SIGN_IDENTITY}"
else
  SIGN_IDENTITY="-"
  echo "Note: '${PREFERRED_IDENTITY}' not found in keychain; falling back to ad-hoc signing ('-')."
  echo "      See README.md to create '${PREFERRED_IDENTITY}' so macOS permissions survive rebuilds."
fi

xcodebuild \
  -project "${ROOT_DIR}/Perch.xcodeproj" \
  -scheme Perch \
  -configuration "${CONFIG}" \
  -derivedDataPath "${DERIVED_DATA}" \
  PERCH_CODE_SIGN_IDENTITY="${SIGN_IDENTITY}" \
  build

APP_PATH="${DERIVED_DATA}/Build/Products/${CONFIG}/Perch.app"
echo "Built: ${APP_PATH}"
