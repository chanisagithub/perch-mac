#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-Release}"
DERIVED_DATA="${ROOT_DIR}/build/DerivedData"
PREFERRED_IDENTITY="${PERCH_CODE_SIGN_IDENTITY:-Perch Local Dev}"

VALID_HASHES="$(security find-identity -v -p codesigning | grep -F "\"${PREFERRED_IDENTITY}\"" | awk '{print $2}' || true)"
HASH_COUNT="$(printf "%s\n" "${VALID_HASHES}" | grep -c . || true)"

if [ "${HASH_COUNT}" -eq 1 ]; then
  SIGN_IDENTITY="${VALID_HASHES}"
  echo "Signing with persistent local identity: ${PREFERRED_IDENTITY} (${SIGN_IDENTITY})"
elif [ "${HASH_COUNT}" -gt 1 ]; then
  SIGN_IDENTITY="$(printf "%s\n" "${VALID_HASHES}" | head -n1)"
  echo "Warning: Multiple valid '${PREFERRED_IDENTITY}' certificates found; using ${SIGN_IDENTITY}."
  echo "         Delete duplicate certificates in Keychain Access → login → My Certificates."
else
  SIGN_IDENTITY="-"
  if security find-identity -p codesigning | grep -Fq "\"${PREFERRED_IDENTITY}\""; then
    echo "Note: '${PREFERRED_IDENTITY}' exists in keychain but is not yet trusted for Code Signing."
    echo "      Open Keychain Access → login → My Certificates → double-click '${PREFERRED_IDENTITY}'"
    echo "      → expand Trust → set Code Signing to 'Always Trust'."
  else
    echo "Note: '${PREFERRED_IDENTITY}' not found in keychain; falling back to ad-hoc signing ('-')."
  fi
  echo "      Falling back to ad-hoc signing ('-') for this build."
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
