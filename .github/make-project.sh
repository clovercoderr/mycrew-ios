#!/bin/bash
# For the macOS runners: fetches XcodeGen, checks that it is the known file, and makes MyCrew.xcodeproj.
set -euo pipefail
cd "$(dirname "$0")/.."
folder=$(mktemp -d)
curl -sSfL -o "$folder/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  $folder/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$folder/xcodegen.zip" -d "$folder"
"$folder/xcodegen/bin/xcodegen" generate
