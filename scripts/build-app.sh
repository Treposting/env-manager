#!/usr/bin/env bash
# Builds "Env Manager.app" into ./build.
#
#   ./scripts/build-app.sh                       # release build for this Mac's CPU
#   UNIVERSAL=1 ./scripts/build-app.sh           # Apple Silicon + Intel
#   SIGN_IDENTITY="My Cert" ./scripts/build-app.sh
#
# Without SIGN_IDENTITY the app is signed ad hoc.
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
APP="build/Env Manager.app"

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c "$CONFIG" --product EnvManager ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/EnvManager" "$APP/Contents/MacOS/EnvManager"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# The icon is drawn by a script, so there are no image files in the repo. macOS 26 uses the
# Icon Composer version; older systems use the .icns.
rm -rf build/AppIcon.iconset build/AppIcon.icon
swift scripts/make-icon.swift build/AppIcon.iconset build/AppIcon.icon
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
if xcrun actool build/AppIcon.icon --compile "$APP/Contents/Resources" \
    --platform macosx --minimum-deployment-target 13.0 --app-icon AppIcon \
    --output-partial-info-plist build/icon-info.plist --errors --warnings; then
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
else
  echo "warning: actool failed; using the .icns icon only" >&2
fi

# The hardened runtime keeps other programs from loading code into the app to read its secrets.
codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP"
echo "Built $APP"
