#!/bin/bash
# Opt-in integration test in a logged-in Mac session. Exercise Launch Services
# against an isolated build with its own identifier, defaults and workspace.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assist/.build
tmp=$(mktemp -d "$PWD/assist/.build/finder.XXXXXX")
app="$tmp/DeliveryTest.app"
cleanup(){
    local registry=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    if [[ -x "$registry" && -d "$app" ]]; then "$registry" -u "$app" >/dev/null 2>&1 || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp mac/Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string "local.tongmu.test.$(uuidgen)" "$app/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string DeliveryTest "$app/Contents/Info.plist"
cp imgs/logo.png "$app/Contents/Resources/"
node --input-type=module -e "import {DEFAULTS} from './studio-model.mjs';console.log(JSON.stringify(DEFAULTS))" > "$app/Contents/Resources/samples.json"
swiftc -swift-version 5 -D FINDER_TEST -module-cache-path "$PWD/assist/.build/cache" -target arm64-apple-macosx14.0 mac/*.swift vendor/HotKey/*.swift tests/finder/Probe.swift -o "$app/Contents/MacOS/Tongmu"
codesign -s - "$app"
printf '项目编号：FA-808\n项目名称：测温仪验证\n产品名称：温度记录仪\n软件版本：v2\n测试环境：室温 20 ℃\n预期结果：偏差小于 1 ℃\n实际结果：通过\n证据编号：待补充\n' > "$tmp/sample.txt"
textutil -convert docx "$tmp/sample.txt" -output "$tmp/测试记录.docx"
printf '项目编号：FA-808\n项目名称：测温仪验证\n会议时间：上午\n参会人员：小周\n会议议题：审核\n负责人：小周\n截止日期：2038-01-02\n待办事项：补交记录\n' > "$tmp/会议纪要.md"
swift -module-cache-path "$PWD/assist/.build/cache" tests/finder/Launch.swift "$tmp"
if [[ "${1:-}" == --preview ]];then cp "$tmp/window.png" assist/.build/finder-window.png;fi
