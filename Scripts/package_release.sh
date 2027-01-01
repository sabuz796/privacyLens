#!/bin/bash
# Builds PrivacyLens and packages a distributable PrivacyLens.dmg
# ready to attach to a GitHub Release.
#
# Usage: [VERSION=v1.2.3] ./Scripts/package_release.sh [Release|Debug]
#
# With SPARKLE_PRIVATE_KEY set (and VERSION) it also writes appcast.xml, the file
# installed copies read to find the update. Attach it to the same release.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-Release}"
APP_NAME="PrivacyLens"
IDENTITY="PrivacyLens Dev"
APP="build.noindex/Build/Products/$CONFIG/$APP_NAME.app"
DMG="$APP_NAME.dmg"
STAGE="build.noindex/dmg-staging"

echo "==> Building ($CONFIG)…"
# Xcode only accepts a certificate this Mac trusts, and CI doesn't trust ours.
# So CI builds ad-hoc and codesign, which doesn't mind, signs the result below.
SIGN_ARGS=""
if [ -n "${CI:-}" ]; then
    SIGN_ARGS="CODE_SIGN_IDENTITY=-"
fi
if [ -n "${VERSION:-}" ]; then
    SIGN_ARGS="$SIGN_ARGS MARKETING_VERSION=${VERSION#v} CURRENT_PROJECT_VERSION=${VERSION#v}"
fi
LOG="build.noindex/build.log"
mkdir -p build.noindex
if ! xcodebuild -project "$APP_NAME.xcodeproj" -scheme "$APP_NAME" \
      -destination "generic/platform=macOS" -derivedDataPath build.noindex \
      -configuration "$CONFIG" build $SIGN_ARGS > "$LOG" 2>&1; then
    tail -40 "$LOG"
    echo "❌ Build failed. Full log: $LOG"
    exit 1
fi

if [ -n "${CI:-}" ]; then
    codesign --force --sign "$IDENTITY" --options runtime "$APP/Contents/Frameworks/Sparkle.framework"
    codesign --force --sign "$IDENTITY" --options runtime --entitlements Config/PrivacyLens.entitlements "$APP"
fi

echo "==> Verifying code signature…"
codesign --verify --deep --strict "$APP"
# Any other certificate would make macOS forget Full Disk Access after the update.
if ! grep -qx "Authority=$IDENTITY" <<< "$(codesign -dvv "$APP" 2>&1)"; then
    echo "❌ Not signed with the \"$IDENTITY\" certificate."
    exit 1
fi

echo "==> Creating DMG (drag-to-Applications layout)…"
rm -f "$DMG"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"

if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
    echo "==> Writing appcast.xml…"
    TOOLS="build.noindex/SourcePackages/artifacts/sparkle/Sparkle/bin"
    FEED="build.noindex/appcast"
    rm -rf "$FEED" appcast.xml
    mkdir -p "$FEED"
    cp "$DMG" "$FEED/"
    # What the update window shows: this version's part of the changelog.
    awk -v version="${VERSION#v}" '/^## /{ on = $2 == version; next } on' CHANGELOG.md > "$FEED/$APP_NAME.md"
    grep -q . "$FEED/$APP_NAME.md" || { echo "❌ CHANGELOG.md has no \"## ${VERSION#v}\" part."; exit 1; }
    printf '%s' "$SPARKLE_PRIVATE_KEY" | "$TOOLS/generate_appcast" --ed-key-file - --embed-release-notes \
        --download-url-prefix "https://github.com/sabuz796/privacyLens/releases/download/${VERSION:?}/" "$FEED"
    # The app only installs what its own public key confirms, so confirm it here first.
    swift Scripts/verify_appcast.swift "$FEED/appcast.xml" "$DMG" "$APP"
    mv "$FEED/appcast.xml" appcast.xml
fi

echo "==> SHA-256 (put this in the release notes):"
shasum -a 256 "$DMG" | sed 's/^/    /'

echo "✅ Done: $DMG — attach it to your GitHub Release."
