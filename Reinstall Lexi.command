#!/bin/zsh
# Rebuilds Lexi and reinstalls it on your iPhone, renewing the free 7-day signing.
# Double-click this file in Finder. Your saved words are kept.

cd "$(dirname "$0")" || exit 1
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
BUILD_DIR="$HOME/Library/Caches/LexiBuild"
BUNDLE_ID="com.vismay.lexi077"

finish() {
  echo
  read -k 1 "?Press any key to close…"
  exit "$1"
}

echo "📱 Looking for your iPhone…"
DEVICES_JSON=$(mktemp)
xcrun devicectl list devices --json-output "$DEVICES_JSON" >/dev/null 2>&1
DEVICE=$(python3 - "$DEVICES_JSON" <<'EOF'
import json, sys
devices = json.load(open(sys.argv[1]))["result"]["devices"]
phones = [d for d in devices
          if d["hardwareProperties"].get("platform") == "iOS"
          and d["hardwareProperties"].get("reality") == "physical"
          and d["connectionProperties"].get("pairingState") == "paired"]
# Prefer a phone that's connected right now (cable first, then Wi-Fi).
phones.sort(key=lambda d: (d["connectionProperties"].get("tunnelState") != "connected",
                           d["connectionProperties"].get("transportType") != "wired"))
if phones:
    print(phones[0]["hardwareProperties"]["udid"])
EOF
)
rm -f "$DEVICES_JSON"

if [[ -z "$DEVICE" ]]; then
  echo "❌ No iPhone found. Plug it in with a cable, unlock it, and try again."
  finish 1
fi

echo "🔨 Building Lexi (about a minute)…"
LOG="$BUILD_DIR/last-build.log"
mkdir -p "$BUILD_DIR"
xcodebuild -project Lexi.xcodeproj -scheme Lexi -configuration Debug \
  -destination "id=$DEVICE" -derivedDataPath "$BUILD_DIR" \
  -allowProvisioningUpdates build > "$LOG" 2>&1
BUILD_STATUS=$?
APP="$BUILD_DIR/Build/Products/Debug-iphoneos/Lexi.app"
if [[ $BUILD_STATUS -ne 0 || ! -d "$APP" ]]; then
  grep -E "error:" "$LOG" | sort -u | head -5
  echo "❌ Build failed. Open Lexi.xcodeproj in Xcode and check Signing & Capabilities."
  echo "   Full log: $LOG"
  finish 1
fi

echo "📲 Installing on your iPhone…"
if ! xcrun devicectl device install app --device "$DEVICE" "$APP" >/dev/null 2>&1; then
  echo "❌ Install failed. Make sure the iPhone is unlocked and connected, then try again."
  finish 1
fi

xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE_ID" >/dev/null 2>&1 \
  || echo "ℹ️  Installed. Unlock your iPhone and open Lexi."

echo "✅ Done! Lexi is good for another 7 days (until $(date -v+7d '+%A, %d %B'))."
finish 0
