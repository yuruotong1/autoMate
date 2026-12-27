#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assist/.build
tmp=$(mktemp -d "$PWD/assist/.build/center.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
node --input-type=module -e "import {DEFAULTS} from './studio-model.mjs';console.log(JSON.stringify(DEFAULTS))" > "$tmp/samples.json"
printf '产品名称：记录仪\n软件版本：v2\n测试环境：空载\n预期结果：测量误差小于1度\n实际结果：通过\n证据编号：待补充\n' > "$tmp/record.txt"
printf '会议时间：上午\n参会人员：小周\n会议议题：审核\n负责人：小周\n截止日期：2024-01-02\n待办事项：补交记录\n' > "$tmp/QB-12 会议纪要.txt"
sed -e 's/通过/测量误差0.2度/' -e 's/待补充/E-123/' "$tmp/record.txt" > "$tmp/revised.txt"
textutil -convert docx "$tmp/record.txt" -output "$tmp/AC-11 测试记录.docx"
textutil -convert docx "$tmp/revised.txt" -output "$tmp/updated.docx"
files=()
for i in mac/*.swift; do
  if [[ "$i" != "mac/main.swift" ]]; then files+=("$i"); fi
done
swiftc -swift-version 5 -module-cache-path "$PWD/assist/.build/cache" -target arm64-apple-macosx14.0 "${files[@]}" tests/center/main.swift -o "$tmp/check"
"$tmp/check" "$tmp" "$@"
