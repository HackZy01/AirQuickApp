#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="$ROOT/.build/airquick-app/nearby-sdk-product"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/airquick-hotspot.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
xcrun clang -fobjc-arc -fblocks -Werror -Wno-nullability-completeness \
  -DAQ_HOTSPOT_WAIT=AQHotspotTestWait -DAQ_HOTSPOT_CONNECT_GRACE_SEC=0.4 \
  -DAQ_HOTSPOT_CONNECT_RETRY_NSEC='(20LL * NSEC_PER_MSEC)' \
  -include "$ROOT/tests/hotspot-mock/test-clock.h" -I "$ROOT/tests/hotspot-mock" -I "$SDK" \
  "$ROOT/scripts/nearby-app/GNCHotspotMedium.m" \
  "$ROOT/tests/hotspot-mock/test-hotspot.m" -framework Foundation -framework Network -o "$TMP/test-hotspot"
"$TMP/test-hotspot"

# Both iOS targets link the same SDK. Use bundle metadata to exercise its runtime guard.
bundle="$TMP/Share.appex/Contents"
mkdir -p "$bundle/MacOS"
cat > "$bundle/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>test-hotspot</string>
<key>CFBundleIdentifier</key><string>dev.airquick.hotspot-fixture</string>
<key>NSExtension</key><dict/>
</dict></plist>
PLIST
cp "$TMP/test-hotspot" "$bundle/MacOS/test-hotspot"
"$bundle/MacOS/test-hotspot" --extension
