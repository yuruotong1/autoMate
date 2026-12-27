#!/bin/bash
# Fail before starting any code from a package with the wrong identity.
set -euo pipefail
export LC_ALL=C
mode=${1:?expected beta or release}
app=${2:?missing app}
case "$mode" in beta|release) ;; *) exit 64;; esac
codesign --verify --deep --strict "$app"
check_binary() {
    local binary="$1" id="$2" entitlement="$3" details
    details=$(codesign --display --verbose=4 "$binary" 2>&1)
    grep -Fqx "Identifier=$id" <<< "$details"
    grep -Eq '^CodeDirectory .*flags=.*[(,]runtime[,)]' <<< "$details"
    if [[ "$mode" == release ]]; then
        grep -q '^Authority=Developer ID Application:' <<< "$details"
        grep -Fqx "TeamIdentifier=${TONGMU_TEAM_ID:?missing team}" <<< "$details"
        grep -q '^Timestamp=.' <<< "$details"
    else
        grep -Fxq 'Signature=adhoc' <<< "$details"
    fi
    codesign -d --entitlements - --xml "$binary" 2>/dev/null |
        python3 -I -c 'import plistlib,sys
if plistlib.loads(sys.stdin.buffer.read()) != {sys.argv[1]:True}:
    raise SystemExit("Unexpected entitlements on "+sys.argv[2])' "$entitlement" "$id"
}
check_binary "$app" local.tongmu.mini com.apple.security.device.audio-input
check_binary "$app/Contents/MacOS/node" local.tongmu.mini.node com.apple.security.cs.allow-jit
framework="$app/Contents/Frameworks/Sparkle.framework"
if [[ -d "$framework" ]]; then
    for helper in "$framework" "$framework/Versions/B/"{Autoupdate,Updater.app,XPCServices/Downloader.xpc,XPCServices/Installer.xpc}; do
        details=$(codesign --display --verbose=4 "$helper" 2>&1)
        grep -Eq '^CodeDirectory .*flags=.*[(,]runtime[,)]' <<< "$details"
        if [[ "$mode" == release ]]; then
            grep -Fqx "TeamIdentifier=$TONGMU_TEAM_ID" <<< "$details"
            grep -q '^Timestamp=.' <<< "$details"
        else
            grep -Fxq 'Signature=adhoc' <<< "$details"
        fi
    done
fi
echo "PASS $mode signature, hardened runtime and per-executable entitlements"
