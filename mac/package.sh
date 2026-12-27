#!/bin/bash
# Local preview. No installation, upload or change to the running application.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${EMBEDDED_ROUTER:?Set EMBEDDED_ROUTER to the output of assist/router/pack.mjs}"
export EMBEDDED_ROUTER
mkdir -p assist/.build
tmp=$(mktemp -d "$PWD/assist/.build/router-check.XXXXXX")
stage="$tmp/unpacked"
app="$tmp/桐木.app"
copy="$stage/桐木.app"
cleanup() {
    local registry=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    local candidate
    for candidate in "$app" "$copy"; do
        if [[ -x "$registry" && -d "$candidate" ]]; then
            "$registry" -u "$candidate" >/dev/null 2>&1 || true
        fi
    done
    rm -rf "$tmp"
}
trap cleanup EXIT
mkdir "$stage"
zip="$tmp/桐木-Mac-arm64.zip"
bash mac/build.sh "$app"
/usr/bin/ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$zip"
/usr/bin/ditto -x -k "$zip" "$stage"
codesign --verify --deep --strict "$copy"
(
 cd "$stage"
 export PATH=/usr/bin:/bin
 unset NODE_PATH NODE_OPTIONS
 "$copy/Contents/MacOS/Tongmu" --test-bridge
 printf '%s\n' '{"text":"检查下回归验证的证据链完整吗"}' '{"text":"帮我确认每个会后任务都有截止日期"}' '{"text":"先别检查测试记录"}' |
  "$copy/Contents/MacOS/node" "$copy/Contents/Resources/assist/desktop.mjs" > responses.jsonl
 "$copy/Contents/MacOS/node" --input-type=module <<'JS'
import {readFileSync,readdirSync} from 'node:fs'
import assert from 'node:assert/strict'
assert.deepEqual(readdirSync('.').filter(p=>p!=='responses.jsonl'),['桐木.app'])
const replies=readFileSync('responses.jsonl','utf8').trim().split('\n').map(x=>JSON.parse(x))
assert.deepEqual(replies.map(r=>r.via==='bge'?r.i:r.state),[0,1,'paused'])
console.log('PASS unpacked model, no external Node or Python')
JS
)
bash tests/watch.sh "$copy"
out=$(mktemp -d "$PWD/assist/.build/release.XXXXXX")
mv "$zip" "$out/"
du -sh "$out/桐木-Mac-arm64.zip"
