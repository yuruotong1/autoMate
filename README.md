# <img src="imgs/logo.png" width="32" alt=""> autoMate · 桐木

A local macOS workflow guide. Pick a skill and follow on-screen instructions and highlights as you work.

**Desktop preview · Apple Silicon · macOS 14+**. This branch replaces the v4 server. For the original web chat, notes, files, reminders, MCP server and setup guides, see [the v4.6.0 snapshot](https://github.com/yuruotong1/autoMate/tree/backup/pre-desktop-20261226). Older releases still contain the previous software. This preview does not migrate, read, or delete your old data.

<img src="imgs/window-callout.png" width="532" alt="例会纪要样例中的负责人、截止日期与贴纸连线">

*本机标注组件的离线排版示例，使用虚构表单。*

## 先试一次

点击桌面小图标展开桐木。切回其他应用或点回练习表单时，悬浮窗自动缩成 26 × 26 的图标，再次点击可恢复草稿或查看当前步骤。收起期间，已开启的语音输入和指导会继续运行，麦克风和眼睛标记分别表示语音输入和看屏。

右键点图标或展开的悬浮窗，可以停止语音输入、结束指导、隐藏悬浮窗或退出桐木。隐藏会停止语音输入和指导。要重新显示，点菜单栏里的桐木图标或按 ⌥ 空格。

点悬浮图标，点「…」，选「练习 · 填写检测申请」。自己勾选红圈里的「非标方法」，填写编号 `FG-017`，再填写名称「兼容性测试」。填对后红圈会移动。练习只读取这张本地表单的状态，不需要录屏权限，内容不会保存或提交。

### 跟着技能操作

1. 打开要处理的页面。点「…」选择技能，或在技能库点「开始指导」。浮窗会显示当前步骤、提示和进度。你负责操作，桐木不控制键盘、鼠标，也不会提交数据。
2. 有录屏权限时，桐木查看启动时鼠标所在的显示器。比如选择「会议纪要检查」，当会议时间、参会人员和议题都有值后，桐木会接着核对待办。缺少截止日期时，能唯一定位就会圈出对应位置。红圈不拦截点击。
3. 屏幕变化后会重新核对。画面上有明确的完成依据才会自动前进。仅出现按钮、文字不清、多个同名目标、需专业判断时，请自行核对后点「下一步」。可以点「上一步」回看。
4. 点暂停或按 ⌥ 空格可暂停和继续。点 × 结束指导。结束、隐藏悬浮窗、打开技能库或同一步停留 10 分钟后停止看屏。菜单栏眼睛图标表示正在观察。日常待机不会持续抓屏。
5. 未开启录屏权限时可以直接翻看文字指引，或点粘贴图标核对一张截图。需要实时圈选时可点「去设置」自行开启录屏，再点「重试」。不需要辅助功能权限，不主动弹出整屏共享选择器，保留系统隐私指示。

### 用已有资料指导写作

可以先在技能库导入 [虚构的写作练习](tests/writing-sample.json)，试写一份标签打印机测试方法开发计划书。示例仅用于演示软件操作。

在技能库点「导入技能」，选择包含参考原文的单个技能 JSON 文件。导入会复制资料并拒绝同名覆盖。来源为 Notion 时，Markdown 中的 Notion 页面链接会列在对应章节。导入保留当时的资料，后续编辑不会回写 Notion 或自动拉取更新。

选择写作技能，分章填写。左侧写自己的内容，右侧随焦点切换提示和旧例。每份技能保留一份本地草稿。「帮我看看这一章」只把本章草稿和写作要点交给本机模型，旧案例单独展示，修改建议不会自动改稿。进度仅用于查漏，不作为专业审查结论。复制全文或导出 Markdown 时不会混入案例，未填字段显示「待补充」。

已有 Word 或 Notion 文档时，可按相同字段名和全角冒号排版，点「在其他应用写」启用看屏提示。只核对当前可见的文字，表格、跨行内容和部分遮挡可能影响识别。外部文档和本机草稿分别保存。

技能 JSON 由 `name`、可选的 `keys` 和 `steps` 数组构成。每个步骤包含 `name`，可选 `desc`、`reference`（内嵌的 Markdown 参考资料）和 `fields`（逗号分隔）。写作技能的每个步骤都须有非空 `writing` 数组，每项提供 `label` 和 `prompt`，可附 `example`。字段名自动用作看屏检查项。可用 `Tongmu --test-writing /path/to/skill.json` 在临时技能库验证写作包。

### 写自己的技能

点「… → 技能库」或按 ⌘,，点「＋」新建。每步写一件事，第一行是标题，后面写说明。建议将界面上实际显示的名称放进「」中。例如下面三行各写成一步。

- 点击「新增」
- 选择「非标方法」
- 在「方法编号」输入「FG-017」

桐木会尝试找到步骤中的目标文字。填值核对需要屏幕清楚显示同一行的字段名、冒号和内容，选择核对需要明确的已选状态。没有可验证的结果时，点「下一步」继续。翻页仅切换提示，不代表提交或通过验收。

- 用 ⌘V 或 Ctrl+V 在光标处插入截图和文件，图片下方可以继续写字。也能拖入文件、点段落旁的「＋」或步骤右上角的回形针。点图片或文件名可预览。新附件复制到本机应用支持目录，旧附件路径保留。移除引用不会删除原件。
- 拖动步骤编号旁的六个点排序，点击两步之间的箭头插入新步骤。编辑停顿约半秒、切换技能、关闭窗口或退出时会自动保存。顶部箭头或正文中的 ⌘Z 和 ⇧⌘Z 可撤销和重做。每个技能在本机保留 20 次改动，重启后仍可撤销。指导时跳过空步骤。
- 技能库「问 AI」可阅读整份技能和引用资料，留空点「总结」或直接输入问题。指导时按顺序整理步骤与附件，先用屏幕文字定位和核对，复杂步骤再用本地视觉模型结合画面和资料生成提示。附件内容不能作为当前页面已完成的证据，技能内容不加入日常聊天历史。
- 支持常见图片、PDF（含扫描页）、Word、RTF、Markdown、纯文本、CSV 等。最多 80 步、32 个附件，每个附件最多 32 MB。问答最多拼入 4 张图，看屏时为当前画面和 3 张参考图，其他图片只提取文字。PDF 最多读取前 12 页，纯文本最多读取开头 64 KiB。正文与附件合计约 4800 字，超限会提示截取或无法读取。

### 日常提问

- ⌥ 空格呼出助手。快捷键冲突时点菜单栏图标，右键可隐藏或退出。点麦克风开始连续语音输入，短暂停顿后自动提交。回复只显示文字。点方块、说「停止监听」或在助手内按 Esc 结束，静默 2 分钟或连续运行 10 分钟也会停止。
- 输入或说「帮我圈出屏幕上的截止日期」会读取当前显示器一次。也可直接粘贴截图提问。桌面贴纸可拖动，输入 `/画板` 可自行画框、圈、箭头或文字。按 Esc 或「完成」退出绘制。
- 开发预览版在本机处理图像。标准构建不带大模型，本地测试构建可选用 LiteRT-LM 和 Gemma 4 E2B。持续指导时最多每秒比较两帧，画面变化后约 0.7 秒取样，常规重查最短间隔 3 秒，只保留最新待处理画面。小字、动画和遮挡都可能影响定位。重要事项请对照原件确认。

## Build and test

Use an Apple Silicon Mac with Swift 6 command line tools, macOS 14+ SDK features, native arm64 Node.js 24+, npm and Python 3. Run from the repository root.

```sh
(cd assist && npm ci --ignore-scripts && npm test)
node --test tests/steps.mjs
./mac/build.sh
"assist/.build/桐木.app/Contents/MacOS/Tongmu" --test-guidance
"assist/.build/桐木.app/Contents/MacOS/Tongmu" --test-writing tests/writing-sample.json
bash tests/watch.sh  # synthetic frames, no capture permissions needed
open "assist/.build/桐木.app"
```

The script builds the native panel, bundles Node, the local MCP tools and Sparkle 2.11.1, signs the bundle ad hoc, verifies its signature and runs layout and workflow smoke tests. Sparkle is fetched from its official release with a pinned SHA-256 checksum. The script does not notarize or distribute binaries. The app runs without a web server. Skills are saved in local app preferences. The MCP filesystem server exposes only the bundled reference guides to the workflow runner.

## 云端开发与试用版更新

代码可以一直在云端改。GitHub Actions 的 `Desktop checks` 会在 Apple Silicon Mac 上编译、解压验收，并用一次性密钥检查更新包和更新说明的签名。普通提交和 PR 都不会发布给试用设备。

Actions 不上传安装包产物，也不建立 npm 缓存。`Clean Actions storage` 会在构建结束后和每天清理：删除超过 1 天的临时产物、超过 7 天的已完成运行记录，以及 7 天未使用的旧缓存。供设备更新的安装包保存在 Releases，清理工作流不会删除它们。

首次配置时，在装有 Node.js 和已登录 GitHub CLI 的云端运行一次：

```sh
bash mac/setup-updates.sh
```

它会建立本项目的更新签名密钥，将私钥保存为仓库 secret `SPARKLE_PRIVATE_KEY`，公钥保存为仓库 variable `SPARKLE_PUBLIC_KEY`。私钥备份留在 `~/.config/automate/sparkle-ed25519.key`，不要提交到 Git。已有配置时脚本会停止，不会换掉旧设备信任的密钥。没有配置密钥的本地构建仍可运行，点「检查更新」会说明需要安装发布版。

调试完成后，到 Actions → `Publish desktop preview` → `Run workflow`，选择要分发的代码分支，填写改动说明。版本号可留空使用 `mac/Info.plist` 的值，也可填写如 `0.4.6`；构建编号自动递增。同一个版本号可以多次发布试用构建。也可以在云端执行：

```sh
gh workflow run desktop-release.yml --ref master -f version=0.4.5 -f notes='接入点击更新'
```

这个工作流需要先合入默认分支才会出现在 Actions 的手动运行入口。它会测试、打包、签名，将 ZIP 发布到独立的 `desktop-v版本-构建号` 预发布版本，最后更新 `desktop-updates` 分支里的签名更新列表。只有完整上传并核对过的安装包才会出现在列表里。签名不符、旧构建号或发布失败都会停止，不替换现有更新列表；失败后重新运行一次新的工作流，不复用已经发布的构建号。旧 v4/v5 服务器发行版不参与桌面更新。

其它设备第一次从预发布版本下载 `autoMate-…-mac-arm64.zip`，解压后将「桐木.app」放进「应用程序」。0.4.4 及更早的桌面版需要手动替换一次。之后默认每小时检查一次。发现新版时，点菜单栏的「有更新」查看改动，确认后下载、验证、安装并重启。右键菜单栏图标或点悬浮窗「…」，也可以选「检查更新…」或关闭「自动检查更新」。退出前会自动保存技能，保存失败会返回编辑器，已保存的技能、附件及应用支持目录中的模型保留。

目前试用包面向 Apple Silicon、macOS 14+，仍使用临时代码签名，尚未经过 Apple 公证。其它 Mac 首次打开时可能需要在「系统设置 → 隐私与安全性」中允许打开。这个工作流打的是标准版，不携带 BGE、Gemma 权重或 LiteRT 运行库。需要本地模型的实验构建请看下文。

更新发布工具的本地测试：

```sh
python3 -m unittest discover -s tests -p 'test_updates.py' -v
bash mac/package.sh  # 不再要求内置向量模型；也仍接受 EMBEDDED_ROUTER
```

## 离线测试构建

在支持的 Mac 上，解压后打开桐木即可。无须安装推理环境，无需登录。语音使用系统听写，屏幕图像由 Tesseract 转成文字。内置的 BGE 只负责中文语义匹配。试试输入「帮我看看散会后谁负责，哪天交」。目前语义匹配仅覆盖两条预设技能，改动技能集合时回退到关键词。普通构建不含聊天模型。

本地对话测试版可在构建前将环境变量 `LITERT_LIB` 指向 LiteRT-LM 0.21.0 的 arm64 动态库。本机开发可在签名前将已有的 `gemma-4-E2B-it.litertlm` 放在应用包的 `Contents/Resources/` 下，或在签名后放在应用同级目录或 `~/Library/Application Support/桐木/Models/`。不要把带权重的本地测试包当作发布包。普通对话接收主动提交的文字和最多三轮简短历史。主动问图会单独传入当次截图与 OCR 参考文字，不拼接历史，也不把图像对话放入历史。模型不接收原始麦克风音频。缺少模型时只提供简单问候与技能提示。运行 `node tests/dialog.mjs "$APP" --live` 检查本地模型，再用 `"$APP/Contents/MacOS/Tongmu" --test-voice` 回放模拟识别结果，不会开启麦克风、扬声器或抓屏。运行 `"$APP/Contents/MacOS/Tongmu" --test-skill-ai` 可用临时文档和应用图标检查多步骤图文问答。

### 桌面验收

1. 在悬浮窗粘贴「你好」并回车，确认回答保留。再逐键输入 `6-3`，点箭头，确认可以继续输入。空输入按回车不清除回答。
2. 点击麦克风，检查系统权限提示和「在听」状态。点方块后应恢复输入框。输入 `/语音自检`，本地合成语音「请问三加五等于几」送入系统识别器，核对转写及回答。自检不打开麦克风，也不测试外放。
3. 输入 `/收音自检`，看到提示后对着麦克风说「三加五等于几」。识别到算式或超时后自动结束，全程不外放。
4. 验收真人对话时，在安静环境中说完一句，停顿后不点停止，确认回答以文字显示且没有播报。接着说下一句，检查是否能连续提问。按 Esc 后确认麦克风已释放。

以下仅供开发者复现。使用 experiments/router/README.md 指定的两个模型文件、onnxruntime-web@1.23.2 与 @huggingface/tokenizers@0.3.0 的 npm 包目录，以及微软 onnxruntime v1.23.2 源码根目录的 LICENSE 和 ThirdPartyNotices.txt。打包脚本核对文件校验值并预计算示例向量，避免每次启动都编码 19 条参考文本。

```sh
export EMBEDDED_ROUTER="$PWD/assist/.build/embedded"
node assist/router/pack.mjs "$MODEL_DIR" "$ORT_WEB_DIR" "$TOKENIZERS_DIR" "$NOTICES_DIR" "$EMBEDDED_ROUTER"
bash mac/package.sh
```

打包会在新的 release 子目录构建 App 和 ZIP，将 ZIP 解压到隔离目录进行检查。通过后再使用。仅为本地预览，未公证。发布前必须复核模型转换版本、分词器和依赖的许可与声明。共享推理模块使用单线程 WebAssembly，宿主需提供本地资源读取接口，桌面窗口、音频与权限交互仍需逐平台实现。只有 Apple Silicon Mac 通过本地测试。

## Optional Python tool

The small Python adapter reuses the v4 ToolRegistry with just one read-only tool, workflow.inspect. With Python 3.10+ and the Node dependencies installed, run:

```sh
printf '会议纪要\n会议时间：周六\n参会人员：甲\n会议议题：安排\n负责人：乙\n' | python3 -m automate
```

It delegates to the same JSONL checker as the app and returns the missing field 截止日期. It uses the two bundled workflows only. It does not load desktop preferences or start the old agent service.

## Local replay

The test generates a synthetic minute of reading, scrolling and typing, and compares the prior exact JPEG comparison at 2-second intervals with the current policy at 0.5-second intervals. Counts are OCR candidates assuming no backlog. Two synthetic Chinese documents then pass through real local OCR in a shared process. No live screen or microphone input is used. The timing and thresholds are engineering defaults, not an accuracy or battery benchmark.

## Credits

- [Open Skydive](https://github.com/Rikinshah787/open-skydive/blob/main/src/capture.rs) — adapted grayscale signature and absolute differences for local form changes. [MIT](vendor/OpenSkydive/LICENSE).
- [Marigold](https://github.com/whoisjson0/marigold/blob/main/Sources/Marigold/Gate/SalienceGate.swift) — adapted settle time and minimum trigger interval for a selected window. [MIT](vendor/Marigold/LICENSE).

- [OpenQuack](https://github.com/larryxiao/openquack/blob/fc695f453e36ed52c2b9742c815d54f92c13d1eb/Sources/OpenQuackApp/RecordingOverlay.swift) — adapted NSPanel setup and screen positioning in mac/FloatPanel.swift. [MIT](vendor/OpenQuack/LICENSE).
- [HotKey](https://github.com/soffes/HotKey/tree/v0.2.1) — vendored Swift sources with an explicit retroactive conformance annotation for Swift 6. [MIT](vendor/HotKey/LICENSE).
- [MCP TypeScript SDK](https://github.com/modelcontextprotocol/typescript-sdk), [filesystem server](https://github.com/modelcontextprotocol/servers/tree/main/src/filesystem) and [Tesseract.js](https://github.com/naptha/tesseract.js) — versions pinned in assist/package-lock.json.
- [Sparkle](https://sparkle-project.org/) — update UI, signed feeds and archives, installation and relaunch. The official distribution's license is included as `Sparkle-LICENSE` inside the app.
