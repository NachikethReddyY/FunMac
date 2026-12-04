#!/bin/bash
# Builds the dev variant (UltraMac-Dev.app, blue icon) and opens it. It is a
# separate app with its own permissions, so it never disturbs the installed one.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
pkill -x UltraMac-Dev 2>/dev/null || true
"$ROOT_DIR/scripts/build.sh" dev
open "$ROOT_DIR/build/UltraMac-Dev.app"
