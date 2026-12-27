#!/bin/bash
# Prepare signed assets locally. This script never uploads or installs anything.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?Usage: sign-release.sh PACKAGE_DIRECTORY PRIVATE_KEY_FILE [REPOSITORY]}"
key="${2:?Private key file required}"
repository="${3:-yuruotong1/autoMate}"
plist="$out/桐木.app/Contents/Info.plist"
public=$(node mac/update-key.mjs public "$key")
embedded=$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$plist")
[[ "$public" == "$embedded" ]] || { echo 'Signing key does not match the application public key' >&2; exit 1; }
sparkle=$(bash mac/sparkle.sh)
archive=$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1])).archive' "$out/release.json")
[[ -f "$out/release-notes.txt" ]] || printf '%s\n' '桌面试用版更新。' > "$out/release-notes.txt"
signature=$("$sparkle/bin/sign_update" --ed-key-file "$key" -p "$out/$archive")
"$sparkle/bin/sign_update" --ed-key-file "$key" --verify "$out/$archive" "$signature"
python3 mac/update_feed.py appcast --plist "$plist" --archive "$out/$archive" \
 --signature "$signature" --repository "$repository" --notes "$out/release-notes.txt" --output "$out/appcast.xml"
"$sparkle/bin/sign_update" --ed-key-file "$key" "$out/appcast.xml"
"$sparkle/bin/sign_update" --ed-key-file "$key" --verify "$out/appcast.xml"
(cd "$out" && shasum -a 256 "$archive" > SHA256SUMS)
