#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
swift build -c release
APP_DIR="$ROOT_DIR/build/FunMac.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
cp .build/release/FunMac "$APP_DIR/Contents/MacOS/FunMac"
cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"

# App icon: compile the Icon Composer bundle with actool when it exists.
if [ -d "$ROOT_DIR/FunMac.icon" ]; then
  ICON_OUT="$ROOT_DIR/build/icon"
  rm -rf "$ICON_OUT"
  mkdir -p "$ICON_OUT"
  xcrun actool "$ROOT_DIR/FunMac.icon" --compile "$ICON_OUT" \
    --output-format human-readable-text --warnings --errors \
    --output-partial-info-plist "$ICON_OUT/partial.plist" \
    --app-icon FunMac --include-all-app-icons NO \
    --development-region en --target-device mac \
    --minimum-deployment-target 15.0 --platform macosx >/dev/null
  mkdir -p "$APP_DIR/Contents/Resources"
  cp "$ICON_OUT/Assets.car" "$ICON_OUT/FunMac.icns" "$APP_DIR/Contents/Resources/"
  /usr/libexec/PlistBuddy \
    -c "Add :CFBundleIconFile string FunMac" \
    -c "Add :CFBundleIconName string FunMac" \
    "$APP_DIR/Contents/Info.plist"
fi
codesign --sign "${CODESIGN_IDENTITY:--}" --force "$APP_DIR"
printf 'Built %s\n' "$APP_DIR"
