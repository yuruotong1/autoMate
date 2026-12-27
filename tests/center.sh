#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assist/.build
tmp=$(mktemp -d "$PWD/assist/.build/center.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
node assist/live/train.mjs "$tmp/live-model.json"
node --input-type=module -e "import {DEFAULTS} from './studio-model.mjs';console.log(JSON.stringify(DEFAULTS))" > "$tmp/samples.json"
printf '产品名称：记录仪\n软件版本：v2\n测试环境：空载\n预期结果：测量误差小于1度\n实际结果：通过\n证据编号：待补充\n' > "$tmp/record.txt"
printf '会议时间：上午\n参会人员：小周\n会议议题：审核\n负责人：小周\n截止日期：2024-01-02\n待办事项：补交记录\n' > "$tmp/QB-12 会议纪要.txt"
sed -e 's/通过/测量误差0.2度/' -e 's/待补充/E-123/' "$tmp/record.txt" > "$tmp/revised.txt"
textutil -convert docx "$tmp/record.txt" -output "$tmp/AC-11 测试记录.docx"
textutil -convert docx "$tmp/revised.txt" -output "$tmp/updated.docx"
# Real OOXML table, including row and cell metadata lost by plain-text export.
python3 - "$tmp/AC-11 会议纪要.docx" <<'PYTHON'
import sys,zipfile
path=sys.argv[1]
rows=[["待办事项","负责人","截止日期"],["提交方法说明","王华","2027-04-18"],["核对报告","陈明","2027-04-19"]]
def p(v):
    return '<w:p><w:r><w:t>'+v+'</w:t></w:r></w:p>'
def table(rows):
    return '<w:tbl><w:tblPr/><w:tblGrid>'+('<w:gridCol w:w="2800"/>'*len(rows[0]))+'</w:tblGrid>'+''.join('<w:tr>'+''.join('<w:tc><w:tcPr><w:tcW w:w="2800" w:type="dxa"/></w:tcPr>'+p(cell)+'</w:tc>' for cell in row)+'</w:tr>' for row in rows)+'</w:tbl>'
with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED) as z:
    z.writestr('[Content_Types].xml','<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>')
    z.writestr('_rels/.rels','<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>')
    z.writestr('word/document.xml','<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'+p('项目编号：AC-11')+p('会议时间：2027-02-12')+p('参会人员：王华、陈明')+p('会议议题：审报告')+table(rows)+'</w:body></w:document>')
PYTHON
files=()
for i in mac/*.swift; do
  if [[ "$i" != "mac/main.swift" ]]; then files+=("$i"); fi
done
swiftc -swift-version 5 -module-cache-path "$PWD/assist/.build/cache" -target arm64-apple-macosx14.0 "${files[@]}" tests/center/main.swift -o "$tmp/check"
"$tmp/check" "$tmp" "$@"
