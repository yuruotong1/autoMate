#!/bin/bash
# Functional checks against the real Sparkle distribution, without installing an app.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?Package directory required}"
key="${2:?Test key file required}"
sparkle=$(bash mac/sparkle.sh)
stage=$(mktemp -d "${TMPDIR:-/tmp}/automate-update-test.XXXXXX")
trap 'rm -rf "$stage"' EXIT
"$out/桐木.app/Contents/MacOS/Tongmu" --test-updater
cp "$out/appcast.xml" "$stage/appcast.xml"
python3 - "$stage/appcast.xml" <<'PY'
import sys
from pathlib import Path
path = Path(sys.argv[1])
data = path.read_bytes()
changed = data.replace(b'<title>', b'<title>Changed ', 1)
assert changed != data
path.write_bytes(changed)
PY
if "$sparkle/bin/sign_update" --ed-key-file "$key" --verify "$stage/appcast.xml" > "$stage/verify.log" 2>&1; then
 echo 'FAIL modified appcast was accepted' >&2; exit 1
fi
archive=$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1])).archive' "$out/release.json")
signature=$(python3 - "$out/appcast.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
print(ET.parse(sys.argv[1]).find('./channel/item/enclosure').get('{http://www.andymatuschak.org/xml-namespaces/sparkle}edSignature'))
PY
)
# This is an intentionally corrupted file, not a second application build.
printf 'incomplete download\n' > "$stage/invalid.zip"
if "$sparkle/bin/sign_update" --ed-key-file "$key" --verify "$stage/invalid.zip" "$signature" > "$stage/verify.log" 2>&1; then
 echo 'FAIL incomplete archive was accepted' >&2; exit 1
fi
"$sparkle/bin/sign_update" --ed-key-file "$key" --verify "$out/$archive" "$signature"
echo 'PASS valid archive, incomplete download and modified feed checks'
