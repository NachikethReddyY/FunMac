#!/bin/bash
# Clean release: rebuilds UltraMac.app, replaces /Applications/UltraMac.app, and
# writes dist/UltraMac.dmg (the app plus an Applications shortcut to drag onto).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

pkill -x UltraMac 2>/dev/null || true
rm -rf build dist
"$ROOT_DIR/scripts/build.sh" release

rm -rf /Applications/UltraMac.app
cp -R build/UltraMac.app /Applications/UltraMac.app
echo "Installed /Applications/UltraMac.app"

STAGING="$ROOT_DIR/dist/dmg-staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R build/UltraMac.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "Ultra Mac" -srcfolder "$STAGING" -ov -format UDZO "$ROOT_DIR/dist/UltraMac.dmg" >/dev/null
rm -rf "$STAGING"
echo "Wrote $ROOT_DIR/dist/UltraMac.dmg"
