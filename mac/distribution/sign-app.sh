#!/bin/bash
# Sign every nested executable before signing the enclosing application.
set -euo pipefail
cd "$(dirname "$0")/../.."
app=$1
identity=$2
timestamp=--timestamp
mode=release
if [[ "$identity" == - ]]; then
    timestamp=--timestamp=none
    mode=beta
fi
framework="$app/Contents/Frameworks/Sparkle.framework"
if [[ -d "$framework" ]]; then
    version="$framework/Versions/B"
    for helper in XPCServices/Downloader.xpc XPCServices/Installer.xpc Autoupdate Updater.app; do
        codesign --force --sign "$identity" "$timestamp" --options runtime \
            --preserve-metadata=entitlements "$version/$helper"
    done
    codesign --force --sign "$identity" "$timestamp" --options runtime "$framework"
fi
codesign --force --sign "$identity" "$timestamp" --options runtime --identifier local.tongmu.mini.node \
    --entitlements mac/distribution/allow-jit.plist "$app/Contents/MacOS/node"
codesign --force --sign "$identity" "$timestamp" --options runtime \
    --entitlements mac/distribution/audio-input.plist "$app"
bash mac/distribution/verify.sh "$mode" "$app"
