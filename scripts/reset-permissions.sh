#!/bin/bash
# Forgets every privacy grant for both Ultra Mac variants, so the next launch
# asks again and the grant attaches to the current signed build.
set -euo pipefail
for bundle in com.funmac.app com.funmac.app.dev; do
  tccutil reset All "$bundle" || true
done
echo "Permissions reset for com.funmac.app and com.funmac.app.dev"
