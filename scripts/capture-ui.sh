#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project LyricsDrive.xcodeproj -scheme LyricsDrive -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath build/Simulator \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
  "SPOTIFY_CLIENT_ID=${SPOTIFY_CLIENT_ID:-}" build > build/simulator-build.log 2>&1 || { tail -n 100 build/simulator-build.log; exit 1; }
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices=json.load(sys.stdin)["devices"]
candidates=[(runtime,d) for runtime,items in devices.items() if "iOS" in runtime for d in items if "iPhone" in d["name"] and d.get("isAvailable",True)]
if not candidates: raise SystemExit("No available iPhone simulator")
runtime, chosen=max(candidates,key=lambda pair:(pair[0],pair[1]["name"]))
print(chosen["udid"])
')
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time '9:41' --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100
xcrun simctl install "$device" build/Simulator/Build/Products/Debug-iphonesimulator/LyricsDrive.app
xcrun simctl ui "$device" appearance light
xcrun simctl launch "$device" io.github.lyricsdrive.personal --ui-preview --standby-preview
sleep 8
xcrun simctl io "$device" screenshot build/UI-light.png
xcrun simctl terminate "$device" io.github.lyricsdrive.personal
xcrun simctl ui "$device" appearance dark
xcrun simctl launch "$device" io.github.lyricsdrive.personal --ui-preview --settings-preview --offline-preview
sleep 8
xcrun simctl io "$device" screenshot build/UI-dark.png
xcrun simctl terminate "$device" io.github.lyricsdrive.personal
xcrun simctl ui "$device" appearance light
xcrun simctl launch "$device" io.github.lyricsdrive.personal --ui-preview --settings-preview --standby-preview
sleep 8
xcrun simctl io "$device" screenshot build/UI-settings.png
xcrun simctl terminate "$device" io.github.lyricsdrive.personal
