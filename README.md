# <img src="imgs/logo.png" width="32" alt=""> autoMate · 桐木

A small, local macOS workflow assistant. Click the floating icon, type a task, and check one step at a time.

**Desktop preview · Apple Silicon · macOS 14+**. This branch replaces the v4 server. For the original web chat, notes, files, reminders, MCP server and setup guides, see [the v4.6.0 snapshot](https://github.com/yuruotong1/autoMate/tree/backup/pre-desktop-20261226). Older releases still contain the previous software. This preview does not migrate, read, or delete your old data.

## 先试一次

点击蓝色「A」悬浮图标，输入「核对会议纪要」，按回车。第一步会提示核对会议时间。点提示看说明，点「下一步」检查待办，点「完成」收起。按 Esc 可以暂时收起并保留本次草稿。

- 点「…」选择技能或打开编辑器。每个步骤可填说明、必填字段、标准和本地附件路径。附件仅供手动打开查看。
- 用 ⌥ 空格呼出助手。如有快捷键冲突，点菜单栏图标。右键菜单栏图标可隐藏或退出。
- 点击麦克风才请求授权，中文听写依赖系统的本地语音识别支持。停止后先核对文字，再手动提交。
- 「选择窗口并持续观察」只处理你选中的一个窗口。观察时菜单栏会显示状态，收起面板不会停止观察。可从菜单栏右键停止。
- 两个内置样例是测试记录预审和会议纪要检查。按关键词匹配技能，按每行一个「字段名：值」核对缺项。人工点「下一步」只切换提示，不代表验收通过。

这是开发预览版。文字路径使用规则匹配，图片路径使用本机 OCR，可能漏识别。没有内置大模型、自动键鼠接管或云同步。Quicker 动作需本机另有协议处理器，且须在确认框中手动同意。尚未验证所有系统版本的听写、实时窗口观察及跨应用快捷键。

## Build and test

Use an Apple Silicon Mac with Swift 6 command line tools, macOS 14+ SDK features, native arm64 Node.js 22+ and npm. Run from the repository root.

```sh
(cd assist && npm ci --ignore-scripts && npm test)
./mac/build.sh
open "assist/.build/桐木.app"
```

The script builds the native panel, bundles Node and the local MCP tools, signs the bundle ad hoc, verifies its signature and runs layout and workflow smoke tests. It does not notarize or distribute binaries. The app runs without a web server. Skills are saved in local app preferences. The MCP filesystem server exposes only the bundled reference guides to the workflow runner.

## Optional Python tool

The small Python adapter reuses the v4 ToolRegistry with just one read-only tool, workflow.inspect. With Python 3.10+ and the Node dependencies installed, run:

```sh
printf '会议纪要\n会议时间：周六\n参会人员：甲\n会议议题：安排\n负责人：乙\n' | python3 -m automate
```

It delegates to the same JSONL checker as the app and returns the missing field 截止日期. It uses the two bundled workflows only. It does not load desktop preferences or start the old agent service.

## Credits

- [OpenQuack](https://github.com/larryxiao/openquack/blob/fc695f453e36ed52c2b9742c815d54f92c13d1eb/Sources/OpenQuackApp/RecordingOverlay.swift) — adapted NSPanel setup and screen positioning in mac/FloatPanel.swift. [MIT](vendor/OpenQuack/LICENSE).
- [HotKey](https://github.com/soffes/HotKey/tree/v0.2.1) — vendored Swift sources with an explicit retroactive conformance annotation for Swift 6. [MIT](vendor/HotKey/LICENSE).
- [MCP TypeScript SDK](https://github.com/modelcontextprotocol/typescript-sdk), [filesystem server](https://github.com/modelcontextprotocol/servers/tree/main/src/filesystem) and [Tesseract.js](https://github.com/naptha/tesseract.js) — versions pinned in assist/package-lock.json.
