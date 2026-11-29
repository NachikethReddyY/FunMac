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
codesign --sign "${CODESIGN_IDENTITY:--}" --force "$APP_DIR"
printf 'Built %s\n' "$APP_DIR"
