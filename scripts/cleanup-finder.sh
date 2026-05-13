#!/usr/bin/env bash
#
# cleanup-finder.sh — Remove "extra" Vibe Pocket entries from Finder /
# Spotlight / Open With… menus.
#
# Why this exists:
#   Every time `xcodebuild build` produces a `.app`, macOS auto-registers
#   that bundle with LaunchServices. So running tests / iterating in Xcode
#   leaves stale Debug & Release builds tagged as "Vibe Pocket" in Finder.
#   This script unregisters them and deletes the loose copies, leaving only
#   /Applications/VibePocket.app.
#
# Usage:
#   ./scripts/cleanup-finder.sh

set -euo pipefail

APP_NAME="VibePocket"
LSREG="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"

cd "$(dirname "$0")/.."
PROJECT_ROOT="$(pwd)"

echo "==> Currently registered ${APP_NAME} paths:"
"${LSREG}" -dump 2>/dev/null | grep -A 1 "${APP_NAME}.app" | grep "path:" | sort -u || true
echo

unreg_and_delete() {
  local path="$1"
  if [ -d "$path" ]; then
    "${LSREG}" -u "$path" 2>/dev/null || true
    rm -rf "$path"
    echo "  ✓ Removed $path"
  fi
}

echo "==> Cleaning DerivedData copies"
for p in "${HOME}/Library/Developer/Xcode/DerivedData/${APP_NAME}-"*"/Build/Products/Debug/${APP_NAME}.app"; do
  unreg_and_delete "$p"
done
for p in "${HOME}/Library/Developer/Xcode/DerivedData/${APP_NAME}-"*"/Build/Products/Release/${APP_NAME}.app"; do
  unreg_and_delete "$p"
done

echo "==> Cleaning project-local intermediate build/"
unreg_and_delete "${PROJECT_ROOT}/build/Build/Products/Debug/${APP_NAME}.app"
unreg_and_delete "${PROJECT_ROOT}/build/Build/Products/Release/${APP_NAME}.app"
rm -rf "${PROJECT_ROOT}/build"

echo "==> Refreshing Dock & Finder"
killall Dock 2>/dev/null || true
killall Finder 2>/dev/null || true

echo
echo "==> Final registered ${APP_NAME} paths:"
"${LSREG}" -dump 2>/dev/null | grep -A 1 "${APP_NAME}.app" | grep "path:" | sort -u || true
echo
echo "✓ Done. /Applications/VibePocket.app should be the only one left."
