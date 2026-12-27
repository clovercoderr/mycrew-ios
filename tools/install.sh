#!/bin/bash
# Builds MyCrew signed for development and puts it on the devices you name. Touches no other app.
#   tools/install.sh <udid> [<udid> ...]     the ids are in: xcrun devicectl list devices
# Signs with the certificate and team profile already on this Mac (the "*" one covers MyCrew) and changes nothing at Apple.
# When the profile has run out or lacks a device: open the project in Xcode once and press Run for that device.
# A device has to be unlocked and in Developer Mode. An older copy keeps its sign-in.
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -gt 0 ] || { sed -n 2,6p "$0"; exit 2; }
DD=.local/dd LOG=.local/install.log
mkdir -p .local
xcodegen generate -q
for udid in "$@"; do
  if ! lockf -k /tmp/ios-build.lock nice -n 19 xcodebuild build -project MyCrew.xcodeproj -scheme MyCrew -configuration Release \
    -destination "platform=iOS,id=$udid" -derivedDataPath "$DD" -jobs 4 >"$LOG" 2>&1; then
    grep -E "error:" "$LOG" | sort -u
    if grep -qi "developer mode" "$LOG"; then echo "On the device: Settings > Privacy & Security > Developer Mode, turn it on."; fi
    echo "$udid: not built, see $LOG"; exit 1
  fi
  xcrun devicectl device install app --device "$udid" "$DD/Build/Products/Release-iphoneos/MyCrew.app"
  echo "$udid: installed"
done
