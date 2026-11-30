#!/bin/bash
# Clean release: rebuilds FunMac.app, replaces /Applications/FunMac.app, and
# writes dist/FunMac.dmg (the app plus an Applications shortcut to drag onto).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

pkill -x FunMac 2>/dev/null || true
rm -rf build dist
"$ROOT_DIR/scripts/build.sh" release

rm -rf /Applications/FunMac.app
cp -R build/FunMac.app /Applications/FunMac.app
echo "Installed /Applications/FunMac.app"

STAGING="$ROOT_DIR/dist/dmg-staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R build/FunMac.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "FunMac" -srcfolder "$STAGING" -ov -format UDZO "$ROOT_DIR/dist/FunMac.dmg" >/dev/null
rm -rf "$STAGING"
echo "Wrote $ROOT_DIR/dist/FunMac.dmg"
