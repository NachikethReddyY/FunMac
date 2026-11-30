#!/bin/bash
# Builds one app bundle into build/.
#   scripts/build.sh release   FunMac.app      black icon, com.funmac.app
#   scripts/build.sh dev       FunMac-Dev.app  blue icon,  com.funmac.app.dev
# Each variant has its own bundle id, so macOS keeps their permissions separate.
set -euo pipefail

VARIANT="${1:-release}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

case "$VARIANT" in
  release)
    APP_NAME="FunMac"; DISPLAY_NAME="FunMac"
    BUNDLE_ID="com.funmac.app"; ICON_BUNDLE="FunMac.icon" ;;
  dev)
    APP_NAME="FunMac-Dev"; DISPLAY_NAME="FunMac Dev"
    BUNDLE_ID="com.funmac.app.dev"; ICON_BUNDLE="FunMac-Dev.icon" ;;
  *)
    echo "Unknown variant '$VARIANT'. Use release or dev." >&2
    exit 2 ;;
esac

# A stable identity keeps macOS permission grants across rebuilds. Without one
# the build is ad-hoc signed and every rebuild looks like a new app.
SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
  if security find-identity -p codesigning | grep -q '"FunMac Local Signing"'; then
    SIGN_IDENTITY="FunMac Local Signing"
  else
    SIGN_IDENTITY="-"
    echo "warning: no 'FunMac Local Signing' identity; signing ad-hoc, permissions will reset on every build" >&2
  fi
fi

swift build -c release

APP_DIR="$ROOT_DIR/build/$APP_NAME.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
cp ".build/release/FunMac" "$APP_DIR/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"
PLIST="$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy \
  -c "Set :CFBundleIdentifier $BUNDLE_ID" \
  -c "Set :CFBundleName $DISPLAY_NAME" \
  -c "Add :CFBundleDisplayName string $DISPLAY_NAME" \
  -c "Set :CFBundleExecutable $APP_NAME" \
  "$PLIST"

# App icon: compile the Icon Composer bundle for this variant with actool.
ICON_OUT="$ROOT_DIR/build/icon-$VARIANT"
rm -rf "$ICON_OUT"
mkdir -p "$ICON_OUT"
ICON_NAME="${ICON_BUNDLE%.icon}"
xcrun actool "$ROOT_DIR/$ICON_BUNDLE" --compile "$ICON_OUT" \
  --output-format human-readable-text --warnings --errors \
  --output-partial-info-plist "$ICON_OUT/partial.plist" \
  --app-icon "$ICON_NAME" --include-all-app-icons NO \
  --development-region en --target-device mac \
  --minimum-deployment-target 15.0 --platform macosx >/dev/null
mkdir -p "$APP_DIR/Contents/Resources"
cp "$ICON_OUT/Assets.car" "$ICON_OUT/$ICON_NAME.icns" "$APP_DIR/Contents/Resources/"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleIconFile string $ICON_NAME" \
  -c "Add :CFBundleIconName string $ICON_NAME" \
  "$PLIST"

codesign --sign "$SIGN_IDENTITY" --force "$APP_DIR"
echo "Built $APP_DIR (signed: $SIGN_IDENTITY)"
