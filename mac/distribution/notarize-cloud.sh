#!/bin/bash
# Only run this step with a trusted checkout and the publisher's credentials.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ "$GITHUB_REF" == refs/heads/master && "$GITHUB_EVENT_NAME" == workflow_dispatch ]]
: "${MAC_CERT_P12:?Missing Developer ID certificate}"
: "${MAC_CERT_PASSWORD:?Missing certificate password}"
: "${APPLE_API_KEY_P8:?Missing App Store Connect API key}"
: "${APPLE_API_KEY_ID:?Missing key ID}"
: "${APPLE_API_ISSUER:?Missing issuer ID}"
umask 077
out=$1
app="$out/桐木.app"
zip="$out/$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1])).archive' "$out/release.json")"
stage=$(mktemp -d "$RUNNER_TEMP/tongmu-notary.XXXXXX")
chain="$stage/signing.keychain-db"
cleanup() {
    security delete-keychain "$chain" >/dev/null 2>&1 || true
    rm -rf "$stage"
}
trap cleanup EXIT
pass=$(openssl rand -hex 32)
printf '%s' "$MAC_CERT_P12" | base64 -D > "$stage/cert.p12"
printf '%s' "$APPLE_API_KEY_P8" | base64 -D > "$stage/key.p8"
unset MAC_CERT_P12 APPLE_API_KEY_P8
security create-keychain -p "$pass" "$chain"
security set-keychain-settings -lut 3600 "$chain"
security unlock-keychain -p "$pass" "$chain"
security import "$stage/cert.p12" -k "$chain" -P "$MAC_CERT_PASSWORD" -T /usr/bin/codesign
unset MAC_CERT_PASSWORD
rm "$stage/cert.p12"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$chain" >/dev/null
security list-keychains -d user -s "$chain" "$HOME/Library/Keychains/login.keychain-db"
identity=$(security find-identity -v -p codesigning "$chain" | python3 -I -c '
import re,sys
found=re.findall(r"^\s*\d+\) ([A-Fa-f0-9]{40}) \"Developer ID Application: .+ \(([A-Z0-9]{10})\)\"\s*$",sys.stdin.read(),re.M)
if len(found)!=1: raise SystemExit("Expected one valid Developer ID Application identity")
print(*found[0])')
export TONGMU_TEAM_ID=${identity##* }
bash mac/distribution/sign-app.sh "$app" "${identity%% *}"
ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$stage/submit.zip"
xcrun notarytool submit "$stage/submit.zip" --key "$stage/key.p8" \
    --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER" \
    --wait --timeout 30m --output-format json > "$stage/result.json"
python3 -I -c '
import json,sys
data=json.load(open(sys.argv[1]))
if data["status"]!="Accepted": raise SystemExit("Apple rejected submission "+data["id"])
' "$stage/result.json"
xcrun stapler staple "$app"
ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$stage/verified.zip"
ditto -x -k "$stage/verified.zip" "$stage/check"
copy="$stage/check/桐木.app"
bash mac/distribution/verify.sh release "$copy"
xcrun stapler validate "$copy"
syspolicy_check distribution "$copy"
mv "$stage/verified.zip" "$zip"
