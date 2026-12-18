#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-Release}"
DERIVED_DATA="${ROOT_DIR}/build/DerivedData"

VALID_IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
SIGN_IDENTITY="-"

select_matching_identity() {
  local pattern="$1"
  printf "%s\n" "${VALID_IDENTITIES}" | grep -E "${pattern}" | head -n1 || true
}

if [ -n "${PERCH_CODE_SIGN_IDENTITY:-}" ]; then
  if [ "${PERCH_CODE_SIGN_IDENTITY}" = "-" ]; then
    SIGN_IDENTITY="-"
    echo "Signing ad-hoc ('-') as requested by PERCH_CODE_SIGN_IDENTITY."
  else
    MATCH="$(printf "%s\n" "${VALID_IDENTITIES}" | grep -F "${PERCH_CODE_SIGN_IDENTITY}" | head -n1 || true)"
    if [ -n "${MATCH}" ]; then
      SIGN_IDENTITY="$(printf "%s\n" "${MATCH}" | awk '{print $2}')"
      SIGN_LABEL="$(printf "%s\n" "${MATCH}" | sed -E 's/^[[:space:]]*[0-9]+\)[[:space:]]+[0-9A-F]+[[:space:]]+"(.*)"$/\1/')"
      echo "Signing with requested identity: ${SIGN_LABEL} (${SIGN_IDENTITY})"
    else
      echo "Warning: Requested PERCH_CODE_SIGN_IDENTITY '${PERCH_CODE_SIGN_IDENTITY}' is not a valid code-signing identity."
      echo "         Falling back to ad-hoc signing ('-')."
    fi
  fi
else
  # Prefer Apple-issued identities (which embed a TeamIdentifier required by macOS App Intents / Shortcuts),
  # then a trusted persistent local certificate, and finally ad-hoc signing.
  MATCH="$(select_matching_identity '"Developer ID Application:')"
  if [ -z "${MATCH}" ]; then
    MATCH="$(select_matching_identity '"Apple Development:')"
  fi
  if [ -z "${MATCH}" ]; then
    MATCH="$(select_matching_identity '"Perch Local Dev"')"
  fi

  if [ -n "${MATCH}" ]; then
    SIGN_IDENTITY="$(printf "%s\n" "${MATCH}" | awk '{print $2}')"
    SIGN_LABEL="$(printf "%s\n" "${MATCH}" | sed -E 's/^[[:space:]]*[0-9]+\)[[:space:]]+[0-9A-F]+[[:space:]]+"(.*)"$/\1/')"
    echo "Signing with identity: ${SIGN_LABEL} (${SIGN_IDENTITY})"
  else
    echo "Note: No valid Apple Development, Developer ID Application, or trusted 'Perch Local Dev' certificate found."
    echo "      Create a free Apple Development certificate in Xcode → Settings → Accounts → Manage Certificates…"
    echo "      to enable macOS Shortcuts (App Intents) registration and stable permissions."
    echo "      Falling back to ad-hoc signing ('-') for this build."
  fi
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
