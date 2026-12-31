#!/bin/bash
# Dev loop: rebuild, refresh the installed app in /Applications, launch.
# FDA grants persist across runs because the signature is stable
# ("PrivacyLens Dev" certificate — do not switch back to ad-hoc).
#
# Usage: ./Scripts/install_dev.sh [Debug|Release]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-Debug}"
APP_NAME="PrivacyLens"

# Counts as the last release, so the app only offers releases that are newer.
VERSION="$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || echo v1.0.0)"

echo "==> Building ($CONFIG)…"
LOG="build.noindex/build.log"
mkdir -p build.noindex
if ! xcodebuild -project "$APP_NAME.xcodeproj" -scheme "$APP_NAME" \
      -destination "generic/platform=macOS" -derivedDataPath build.noindex \
      -configuration "$CONFIG" build \
      MARKETING_VERSION="${VERSION#v}" CURRENT_PROJECT_VERSION="${VERSION#v}" > "$LOG" 2>&1; then
    tail -40 "$LOG"
    echo "❌ Build failed. Full log: $LOG"
    exit 1
fi

echo "==> Refreshing /Applications/$APP_NAME.app…"
killall "$APP_NAME" 2>/dev/null || true
ditto "build.noindex/Build/Products/$CONFIG/$APP_NAME.app" "/Applications/$APP_NAME.app"

echo "==> Launching…"
open "/Applications/$APP_NAME.app"

echo "✅ Installed and launched: /Applications/$APP_NAME.app"
