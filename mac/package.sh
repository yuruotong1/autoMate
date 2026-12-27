#!/bin/bash
# Local preview. No installation, upload or change to the running application.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assist/.build
if [[ -n "${1:-}" ]]; then
 mkdir "$1" # Refuse to reuse a package directory with stale files.
 out=$(cd "$1" && pwd)
else
 out=$(mktemp -d "$PWD/assist/.build/release.XXXXXX")
fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/tongmu-check.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$out/桐木.app"
bash mac/build.sh "$app"
python3 mac/update_feed.py metadata "$app/Contents/Info.plist" > "$out/release.json"
archive=$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1])).archive' "$out/release.json")
zip="$out/$archive"
/usr/bin/ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$zip"
/usr/bin/ditto -x -k "$zip" "$stage"
copy="$stage/桐木.app"
codesign --verify --deep --strict "$copy"
(
 cd "$stage"
 export PATH=/usr/bin:/bin
 unset NODE_PATH NODE_OPTIONS
 "$copy/Contents/MacOS/Tongmu" --test-bridge
 printf '%s\n' '{"text":"检查测试记录"}' '{"text":"核对会议纪要"}' '{"text":"先别检查测试记录"}' |
  "$copy/Contents/MacOS/node" "$copy/Contents/Resources/assist/desktop.mjs" > responses.jsonl
 "$copy/Contents/MacOS/node" --input-type=module <<'JS'
import {readFileSync,readdirSync} from 'node:fs'
import assert from 'node:assert/strict'
assert.deepEqual(readdirSync('.').filter(p=>p!=='responses.jsonl'),['桐木.app'])
const replies=readFileSync('responses.jsonl','utf8').trim().split('\n').map(x=>JSON.parse(x))
assert.deepEqual(replies.map(r=>r.i??r.state),[0,1,'paused'])
console.log('PASS unpacked workflows, no external Node or Python')
JS
)
bash tests/watch.sh "$copy"
du -sh "$app" "$zip"
