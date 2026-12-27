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
app="$out/桐木.app"
copy="$stage/桐木.app"
cleanup() {
    local registry=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    local candidate
    for candidate in "$app" "$copy"; do
        if [[ -x "$registry" && -d "$candidate" ]]; then
            "$registry" -u "$candidate" >/dev/null 2>&1 || true
        fi
    done
    rm -rf "$stage"
}
trap cleanup EXIT
if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    export NODE_NOTICE="$(dirname "$(command -v node)")/../LICENSE"
    export DEPENDENCY_NOTICE="$stage/Dependencies.txt"
    node mac/notices.mjs > "$DEPENDENCY_NOTICE"
fi
bash mac/build.sh "$app"
# The license now lives in Resources. Verify extraction in an empty directory.
rm -f "$stage/Dependencies.txt"
bash mac/distribution/sign-app.sh "$app" -
python3 mac/update_feed.py metadata "$app/Contents/Info.plist" > "$out/release.json"
archive=$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1])).archive' "$out/release.json")
zip="$out/$archive"
/usr/bin/ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$zip"
/usr/bin/ditto -x -k "$zip" "$stage"
bash mac/distribution/verify.sh beta "$copy"
if [[ -n "${GITHUB_ACTIONS:-}" ]]; then node mac/check-bundle.mjs "$copy"; fi
"$copy/Contents/MacOS/Tongmu" --test-guidance
"$copy/Contents/MacOS/Tongmu" --test-writing "$PWD/tests/writing-sample.json"
(
 cd "$stage"
 export PATH=/usr/bin:/bin
 unset NODE_PATH NODE_OPTIONS
 "$copy/Contents/MacOS/Tongmu" --test-bridge
 if [[ -n "${EMBEDDED_ROUTER:-}" ]]; then
  printf '%s\n' '{"text":"检查下回归验证的证据链完整吗"}' '{"text":"帮我确认每个会后任务都有截止日期"}' '{"text":"先别检查测试记录"}'
 else
  printf '%s\n' '{"text":"检查测试记录"}' '{"text":"核对会议纪要"}' '{"text":"先别检查测试记录"}'
 fi |
  "$copy/Contents/MacOS/node" "$copy/Contents/Resources/assist/desktop.mjs" > responses.jsonl
 "$copy/Contents/MacOS/node" --input-type=module <<'JS'
import {readFileSync,readdirSync} from 'node:fs'
import assert from 'node:assert/strict'
assert.deepEqual(readdirSync('.').filter(p=>p!=='responses.jsonl'),['桐木.app'])
const replies=readFileSync('responses.jsonl','utf8').trim().split('\n').map(x=>JSON.parse(x))
assert.deepEqual(replies.map(r=>r.i??r.state),[0,1,'paused'])
if(process.env.EMBEDDED_ROUTER)assert.deepEqual(replies.slice(0,2).map(r=>r.via),['bge','bge'])
console.log('PASS unpacked workflows, no external Node or Python')
JS
)
bash tests/watch.sh "$copy"
du -sh "$zip"
