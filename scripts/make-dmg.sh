#!/usr/bin/env bash
# Builds a universal app and packages it as build/EnvManager-<version>.dmg (for people) and
# .zip (for the in-app updater).
set -euo pipefail

cd "$(dirname "$0")/.."

UNIVERSAL="${UNIVERSAL:-1}" ./scripts/build-app.sh

VERSION="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)"
APP="build/Env Manager.app"
DMG="build/EnvManager-${VERSION}.dmg"
ZIP="build/EnvManager-${VERSION}.zip"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG" "$ZIP"
# hdiutil occasionally fails with "Resource busy" on CI machines; retry a few times.
for attempt in 1 2 3; do
  if hdiutil create -volname "Env Manager" -srcfolder "$STAGING" -ov -format UDZO "$DMG"; then
    break
  fi
  if [[ $attempt == 3 ]]; then
    echo "hdiutil failed" >&2
    exit 1
  fi
  sleep 5
done
ditto -c -k --keepParent "$APP" "$ZIP"

if [[ "${SIGN_IDENTITY:--}" != "-" ]]; then
  codesign --force --sign "$SIGN_IDENTITY" "$DMG"
fi

echo "Created $DMG and $ZIP"
