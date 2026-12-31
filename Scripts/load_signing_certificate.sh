#!/bin/bash
# GitHub Actions only (both release workflows): puts the signing certificate from the
# repository secrets into a temporary keychain, so package_release.sh can sign the app.
set -euo pipefail

for name in SIGNING_CERTIFICATE SIGNING_CERTIFICATE_PASSWORD SPARKLE_PRIVATE_KEY; do
  [ -n "${!name:-}" ] || { echo "::error::The $name secret is missing. See \"Releasing\" in README.md."; exit 1; }
done
KEYCHAIN="$RUNNER_TEMP/signing.keychain-db"
PASSWORD="$(uuidgen)"
base64 --decode <<< "$SIGNING_CERTIFICATE" > "$RUNNER_TEMP/signing.p12"
security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
security import "$RUNNER_TEMP/signing.p12" -k "$KEYCHAIN" -P "$SIGNING_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
rm "$RUNNER_TEMP/signing.p12"
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASSWORD" "$KEYCHAIN" > /dev/null
security list-keychains -d user -s "$KEYCHAIN" login.keychain-db
