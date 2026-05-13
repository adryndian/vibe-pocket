#!/usr/bin/env bash
#
# build-dmg.sh — Produce a distributable DMG for Vibe Pocket.
#
# Output layout when the user double-clicks the DMG:
#
#   ┌─────────────────────────────────────┐
#   │  VibePocket.app   →   Applications  │   (symlink)
#   └─────────────────────────────────────┘
#
# User drags the app onto the Applications symlink. Done.
#
# The DMG is ad-hoc signed because we don't ship with an Apple Developer ID.
# That means the first time a user opens the app on a fresh Mac they may
# need to right-click → Open (or remove the quarantine attribute) — see
# README → Install for instructions.
#
# Usage:
#   ./scripts/build-dmg.sh                 # auto-read version from project.yml
#   ./scripts/build-dmg.sh 1.0.1           # override version

set -euo pipefail

cd "$(dirname "$0")/.."
PROJECT_ROOT="$(pwd)"

APP_NAME="VibePocket"
DISPLAY_NAME="Vibe Pocket"
BUNDLE_ID="com.vibepocket.app"

# Version: argument > project.yml MARKETING_VERSION > "0.0.0"
if [ "${1:-}" != "" ]; then
  VERSION="$1"
else
  VERSION="$(grep -E '^[[:space:]]+MARKETING_VERSION:' project.yml \
              | head -n 1 | awk -F'"' '{print $2}')"
  VERSION="${VERSION:-0.0.0}"
fi

BUILD_DIR="${PROJECT_ROOT}/build"
DIST_DIR="${PROJECT_ROOT}/dist"
STAGE_DIR="${BUILD_DIR}/dmg-stage"
DMG_BASENAME="${APP_NAME}-${VERSION}"
DMG_PATH="${DIST_DIR}/${DMG_BASENAME}.dmg"
PRODUCT_APP="${BUILD_DIR}/Build/Products/Release/${APP_NAME}.app"

LSREG="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"

echo "==> Vibe Pocket DMG builder"
echo "    Project:  ${PROJECT_ROOT}"
echo "    Version:  ${VERSION}"
echo "    Output:   ${DMG_PATH}"
echo

# ─── 0. Sanity ──────────────────────────────────────────────────────
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "✗ xcodegen not found. Install with: brew install xcodegen" >&2
  exit 1
fi
if ! command -v hdiutil >/dev/null 2>&1; then
  echo "✗ hdiutil missing — are you on macOS?" >&2
  exit 1
fi

mkdir -p "${DIST_DIR}"

# ─── 1. Regenerate project + render icon ────────────────────────────
echo "==> Regenerating Xcode project from project.yml"
xcodegen generate >/dev/null

ICON_SRC="${PROJECT_ROOT}/VibePocket/Resources/AppIcon.icon"
ICON_DEST="${PROJECT_ROOT}/VibePocket/Resources/Assets.xcassets/AppIcon.appiconset"
if [ -d "${ICON_SRC}" ]; then
  echo "==> Rendering app icon"
  "${PROJECT_ROOT}/scripts/build-icon.py" "${ICON_SRC}" "${ICON_DEST}" >/dev/null
fi

# ─── 2. Tests must pass before we ship ──────────────────────────────
echo "==> Running unit tests"
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -destination 'platform=macOS' \
  -configuration Debug \
  test \
  | (grep -E "Test run|TEST SUCCEEDED|TEST FAILED|fail|error:" || true) | tail -10

# ─── 3. Build Release ───────────────────────────────────────────────
echo "==> Building Release configuration"
rm -rf "${BUILD_DIR}"
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -destination 'platform=macOS' \
  -configuration Release \
  -derivedDataPath "${BUILD_DIR}" \
  build \
  >/dev/null

if [ ! -d "${PRODUCT_APP}" ]; then
  echo "✗ Build product not found at ${PRODUCT_APP}" >&2
  exit 1
fi

# Verify ad-hoc signature is intact.
codesign --verify --deep --strict "${PRODUCT_APP}" 2>&1 | tail -3

# ─── 4. Stage DMG contents ──────────────────────────────────────────
echo "==> Staging DMG contents"
rm -rf "${STAGE_DIR}"
mkdir -p "${STAGE_DIR}"
cp -R "${PRODUCT_APP}" "${STAGE_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGE_DIR}/Applications"

# ─── 5. Create the DMG ──────────────────────────────────────────────
# UDZO = compressed read-only, the standard distribution format.
echo "==> Creating DMG"
rm -f "${DMG_PATH}"
hdiutil create \
  -volname "${DISPLAY_NAME}" \
  -srcfolder "${STAGE_DIR}" \
  -ov \
  -format UDZO \
  -fs HFS+ \
  -imagekey zlib-level=9 \
  "${DMG_PATH}" \
  >/dev/null

# ─── 6. Verify mount & content ──────────────────────────────────────
echo "==> Verifying DMG"
hdiutil verify "${DMG_PATH}" | tail -3

# ─── 7. Cleanup intermediate registrations ──────────────────────────
"${LSREG}" -u "${PRODUCT_APP}" 2>/dev/null || true

# ─── 8. Generate checksum ───────────────────────────────────────────
echo "==> Computing SHA-256 checksum"
(cd "${DIST_DIR}" && shasum -a 256 "${DMG_BASENAME}.dmg" > "${DMG_BASENAME}.dmg.sha256")

# ─── 9. Summary ─────────────────────────────────────────────────────
SIZE=$(du -h "${DMG_PATH}" | awk '{print $1}')
SHA=$(awk '{print $1}' < "${DIST_DIR}/${DMG_BASENAME}.dmg.sha256")

echo
echo "✓ Built ${DMG_BASENAME}.dmg (${SIZE})"
echo "  Path:   ${DMG_PATH}"
echo "  SHA256: ${SHA}"
echo
echo "Next steps:"
echo "  1. Test:    open '${DMG_PATH}'"
echo "  2. Release: gh release create v${VERSION} '${DMG_PATH}' '${DMG_PATH}.sha256' \\"
echo "                 --title 'Vibe Pocket v${VERSION}' --notes-file CHANGELOG.md"
