#!/bin/bash
# Build a self-contained, synthetic demo and test the actual unzipped materials.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assist/.build
s=$(mktemp -d "$PWD/assist/.build/tryout.XXXXXX")
trap 'rm -rf "$s"' EXIT
mkdir -p "$s/src/桐木试用材料" "$s/unpacked"
demo="$s/src/桐木试用材料"
cat > "$demo/TM-12 会议纪要.txt" <<'NOTE'
项目编号：TM-12
项目名称：标签试验
会议时间：2027-02-01 10:00
参会人员：小林、小周
会议议题：确认方法开发计划和样品安排
待办事项：补交标签原始图像
负责人：小周
截止日期：2027-02-02 17:00
NOTE
# A genuine OOXML form with a four-cell metadata row and a numbered outline.
python3 - "$demo/TM-12 方法开发计划书.docx" <<'PYTHON'
from xml.sax.saxutils import escape
import zipfile,sys
def paragraph(text,heading=False,size=22,shade="263536",align="left"):
    props='<w:b/>' if heading else ''
    after=95 if heading else 145
    return f'<w:p><w:pPr><w:spacing w:before="40" w:after="{after}"/><w:jc w:val="{align}"/></w:pPr><w:r><w:rPr><w:rFonts w:eastAsia="PingFang SC"/>{props}<w:color w:val="{shade}"/><w:sz w:val="{size}"/></w:rPr><w:t>{escape(text)}</w:t></w:r></w:p>'
doc=paragraph('方法开发计划书',True,36,'096B58','center')
doc+='<w:tbl><w:tblPr><w:tblW w:w="9600" w:type="dxa"/></w:tblPr><w:tblGrid>'+4*'<w:gridCol w:w="2400"/>'+'</w:tblGrid><w:tr>'
for i,value in enumerate(['项目编号','TM-12','项目名称','标签试验']):
    color="E2F2ED" if i%2==0 else "F4F7F6"
    doc+=f'<w:tc><w:tcPr><w:tcW w:w="2400" w:type="dxa"/><w:shd w:fill="{color}"/></w:tcPr>'+paragraph(value,i%2==0,21,"094F44","center")+'</w:tc>'
doc+='</w:tr></w:tbl>'
for heading,body in [
  ('一、方法名称','标签边缘清晰度测量'),
  ('二、需求与缺口','拟增加对打印标签边缘模糊的量化评价。'),
  ('三、适用范围','仅限本次试验的纸质标签和打印机。'),
  ('四、技术依据','内部试验草案 A 版'),
  ('五、检测参数','边缘过渡距离，单位 mm。'),
  ('六、判定与记录','拟按草案限值比较，保留采集图像和测量表。'),
  ('七、样品与环境','同批纸质标签，记录室内温度和湿度。'),
  ('八、验证设计','待补充'),
  ('九、证据与交付','拟提交原始图像、测量表和方法说明。')]:
    doc+=paragraph(heading,True,23,'096B58')+paragraph(body,False,22,'A0471F' if body=='待补充' else '263536')
doc+='<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1160" w:left="1150" w:bottom="1160" w:right="1150"/></w:sectPr>'
with zipfile.ZipFile(sys.argv[1],"w",zipfile.ZIP_DEFLATED) as z:
    z.writestr('[Content_Types].xml','<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>')
    z.writestr('_rels/.rels','<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>')
    z.writestr('word/document.xml','<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'+doc+'</w:body></w:document>')
PYTHON
cat > "$demo/TM-12 测试记录.txt" <<'NOTE'
项目编号：TM-12
项目名称：标签试验
产品名称：标签打印机
软件版本：v1.0
测试环境：23 ℃
预期结果：误差小于 0.5 mm
实际结果：通过
证据编号：待补充
NOTE
cat > "$demo/TM-12 第二次会议纪要.md" <<'NOTE'
# 标签试验 · 第二次会议纪要

项目编号：TM-12
项目名称：标签试验
会议时间：2026-12-01 10:00
参会人员：小周、小林
会议议题：准备扩项材料，复核记录

| 待办事项 | 负责人 | 截止日期 |
| --- | --- | --- |
| 整理原始日志 | 小林 | 2027-01-12 15:00 |
| 复核样品标签照片 | 小周 | 2027-01-15 17:00 |
NOTE
cat > "$demo/TM-123 测试记录.txt" <<'NOTE'
项目编号：TM-123
项目名称：照度试验
产品名称：照度计
软件版本：v1.0
测试环境：室温 23 ℃
预期结果：示值误差小于 2%
实际结果：示值误差 1.1%
证据编号：E-24
NOTE
cat > "$demo/先看这里.md" <<'NOTE'
# 写材料少漏项，开完会有下文

把「TM-12 测试记录.txt」拖进桐木。看第 7、8 行，一处只写了「通过」，一处没有证据编号。打开原文件，把「通过」改成「测得 0.2 mm」，把「待补充」改成「E-17」，保存。等几秒，原来的两条提示就会消失。

## 让桐木接着盯

拖入「TM-12 第二次会议纪要.md」。两条待办都在「标签试验」里。退出桐木，修改原件里小林的截止日期，再打开桐木。只有小林那一条会跟着改。

没有项目编号也可以试。复制「日常会议纪要.txt」里的文字，回到工作台按 ⌘V。桐木会列出两条建议，跳过已完成的一条。想跟进哪一条，点「记到个人待办」。

## 试试写材料

拖入「TM-12 方法开发计划书.docx」。点开核对记录，找到「验证设计」，查看上下文。点「接着原文写」，另外八项会带入草稿，光标落在要补的那一项。写下拟如何重复测量，再返回工作台。点「继续写作」检查已保存的内容，再从「导出草稿」另存为 Word。新文件按章节排版，原始 Word 文件不会改变。

## 试用说明

这些内容都是虚构的。请在未使用 TM-12、TM-123 编号的环境中试用。检查结果只用于提示，工作结论请核对原件。无需录屏，也无需登录。

桐木运行时复查已关联的项目原件，原件位置、结果和待办保存在本机。点记录中的「停止复查」可移除位置。练习结束后可从项目名旁的「项目要求」删除练习项目，原始文件会保留。

适用于 Apple Silicon Mac，macOS 14 或更高版本。试用版使用临时签名，尚未公证，不含生成式聊天模型。如果系统阻止启动，请保留安全设置。
NOTE
cat > "$demo/日常会议纪要.txt" <<'NOTE'
会议纪要
行动项
- 小林负责整理日志，2028年3月8日前完成。
- [ ] 小周：明天核对样品
- [x] 会议室已预订
NOTE
(cd "$s/src" && ditto -c -k --keepParent --norsrc --noextattr --noacl 桐木试用材料 "$s/桐木试用材料.zip")
ditto -x -k "$s/桐木试用材料.zip" "$s/unpacked"
node --input-type=module -e "import {DEFAULTS} from './studio-model.mjs';console.log(JSON.stringify(DEFAULTS))" > "$s/samples.json"
files=()
for i in mac/*.swift;do if [[ "$i" != "mac/main.swift" ]];then files+=("$i");fi;done
swiftc -swift-version 5 -module-cache-path "$PWD/assist/.build/cache" -target arm64-apple-macosx14.0 "${files[@]}" tests/tryout/main.swift -o "$s/check"
"$s/check" "$s/unpacked"
out=$(mktemp -d "$PWD/assist/.build/verified.XXXXXX")
mv "$s/桐木试用材料.zip" "$out/"
echo "PASS $out"
