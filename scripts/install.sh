#!/usr/bin/env bash
#
# install.sh — Build a Release version of Vibe Pocket and install it to
# /Applications. Suitable for daily personal use on the local machine.
#
# - Uses ad-hoc / "Sign to Run Locally" code signing (no Apple Developer
#   account required).
# - Preserves user data (SwiftData store + Keychain items) across reinstalls
#   because the bundle ID stays constant: com.vibepocket.app.
# - Closes the running instance, replaces /Applications/VibePocket.app, then
#   re-launches.

set -euo pipefail

cd "$(dirname "$0")/.."
PROJECT_ROOT="$(pwd)"
APP_NAME="VibePocket"
BUNDLE_ID="com.vibepocket.app"
DEST="/Applications/${APP_NAME}.app"
BUILD_DIR="${PROJECT_ROOT}/build"

echo "==> Vibe Pocket installer"
echo "    Project: ${PROJECT_ROOT}"
echo "    Target:  ${DEST}"
echo

LSREG="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"

# 0. Pre-cleanup — unregister any stale build paths from earlier xcodebuild
# runs. macOS auto-registers every .app it produces, so this prevents the
# "two Vibe Pockets in Finder" issue when this script is run multiple times.
echo "==> Pre-clean: unregistering stale build copies"
DERIVED_DEBUG_GLOB="${HOME}/Library/Developer/Xcode/DerivedData/${APP_NAME}-"*"/Build/Products/Debug/${APP_NAME}.app"
DERIVED_RELEASE_GLOB="${HOME}/Library/Developer/Xcode/DerivedData/${APP_NAME}-"*"/Build/Products/Release/${APP_NAME}.app"
for p in ${DERIVED_DEBUG_GLOB} ${DERIVED_RELEASE_GLOB}; do
  if [ -d "$p" ]; then
    "${LSREG}" -u "$p" 2>/dev/null || true
    rm -rf "$p"
  fi
done
"${LSREG}" -u "${PROJECT_ROOT}/build/Build/Products/Release/${APP_NAME}.app" 2>/dev/null || true
"${LSREG}" -u "${PROJECT_ROOT}/build/Build/Products/Debug/${APP_NAME}.app" 2>/dev/null || true
rm -rf "${PROJECT_ROOT}/build"

# 1. Make sure xcodegen is available so project.yml is in sync with the
#    generated .xcodeproj.
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "✗ xcodegen not found. Install it first:" >&2
  echo "    brew install xcodegen" >&2
  exit 1
fi

echo "==> Regenerating Xcode project from project.yml"
xcodegen generate >/dev/null

# 1b. Render the Icon Composer source into AppIcon.appiconset PNGs so actool
# has up-to-date assets to bake into the bundle.
ICON_SRC="${PROJECT_ROOT}/VibePocket/Resources/AppIcon.icon"
ICON_DEST="${PROJECT_ROOT}/VibePocket/Resources/Assets.xcassets/AppIcon.appiconset"
if [ -d "${ICON_SRC}" ]; then
  echo "==> Rendering app icon from ${ICON_SRC##*/}"
  "${PROJECT_ROOT}/scripts/build-icon.py" "${ICON_SRC}" "${ICON_DEST}" >/dev/null
fi

# 2. Run unit tests to catch regressions before clobbering /Applications.
echo "==> Running unit tests"
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -destination 'platform=macOS' \
  -configuration Debug \
  test \
  | (grep -E "Test run|TEST SUCCEEDED|TEST FAILED" || true) | tail -5

# 3. Release build with ad-hoc signing.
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

PRODUCT="${BUILD_DIR}/Build/Products/Release/${APP_NAME}.app"
if [ ! -d "${PRODUCT}" ]; then
  echo "✗ Build product not found at ${PRODUCT}" >&2
  exit 1
fi

# 4. Stop the currently-running app (if any) so we can replace it.
if pgrep -fq "${APP_NAME}.app/Contents/MacOS/${APP_NAME}"; then
  echo "==> Closing running instance"
  osascript -e "tell application \"${APP_NAME}\" to quit" 2>/dev/null || true
  sleep 1
  pkill -f "${APP_NAME}.app" 2>/dev/null || true
  sleep 1
fi

# 5. Replace /Applications/VibePocket.app.
echo "==> Installing to ${DEST}"
rm -rf "${DEST}"
cp -R "${PRODUCT}" "${DEST}"

# 6. Verify the signature.
echo "==> Verifying signature"
codesign --verify --deep --verbose=1 "${DEST}" 2>&1 | tail -3

# 7. Unregister intermediate build paths so Finder/Spotlight only show the
#    /Applications copy. xcodebuild auto-registers anything it produces.
echo "==> Unregistering intermediate build copies from LaunchServices"
LSREG="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"
"${LSREG}" -u "${BUILD_DIR}/Build/Products/Release/${APP_NAME}.app" 2>/dev/null || true
DERIVED_DEBUG="${HOME}/Library/Developer/Xcode/DerivedData/${APP_NAME}-"*"/Build/Products/Debug/${APP_NAME}.app"
for p in ${DERIVED_DEBUG}; do
  [ -d "$p" ] && "${LSREG}" -u "$p" 2>/dev/null || true
done

# Remove the intermediate Release build dir to keep the project clean.
rm -rf "${BUILD_DIR}"

# Refresh Dock & Finder so the icon cache picks up the install.
killall Dock 2>/dev/null || true
killall Finder 2>/dev/null || true

# 8. Launch from /Applications.
echo "==> Launching"
open "${DEST}"

echo
echo "✓ Installed Vibe Pocket to ${DEST}"
echo "  Bundle ID: ${BUNDLE_ID}"
echo "  Data:      ~/Library/Containers/${BUNDLE_ID}/Data/"
echo
echo "  To uninstall completely (destroys data!):"
echo "    rm -rf '${DEST}' '~/Library/Containers/${BUNDLE_ID}'"
echo "    security delete-generic-password -s '${BUNDLE_ID}.vault' || true"
