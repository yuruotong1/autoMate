# <img src="imgs/logo.png" width="32" alt=""> autoMate · 桐木

**写材料时帮你找遗漏，开完会帮你盯待办。** 桐木支持 Apple 芯片 Mac 和 Windows x64，核对材料无需注册。

[下载桐木 · Mac 和 Windows](https://github.com/yuruotong1/autoMate/blob/desktop-updates/README.md)

把一份测试记录拖进来，看看哪里缺了证据。把会议纪要放进来，看看谁答应在什么时候做什么。已归档的项目文件有变动，桐木下次打开会接着核对。

**Desktop preview · macOS 14+ (Apple Silicon) · Windows x64**. This branch replaces the v4 server. For the original web chat, notes, files, reminders, MCP server and setup guides, see [the v4.6.0 snapshot](https://github.com/yuruotong1/autoMate/tree/backup/pre-desktop-20261226). Older releases still contain the previous software. This preview does not migrate, read, or delete your old data.

<img src="imgs/window-callout.png" width="532" alt="例会纪要样例中的负责人、截止日期与贴纸连线">

*本机标注组件的离线排版示例，使用虚构表单。*

[开发交接与测试进度](docs/handoff.md) · [桌面版验收清单](docs/acceptance.md)

## 先试一次

打开[下载页](https://github.com/yuruotong1/autoMate/blob/desktop-updates/README.md)，选 Mac 或 Windows。可以把同一个链接发给试用者，发布新版后链接不变。

打开「桐木」，切换示例的「原稿」和「修改稿」，看看实际结果和证据编号怎么补。拖入自己的材料就能核对。识别不出类型时，选一次标准即可，不需要建项目。点「复制清单」发给同事，清单会列出问题和行号。

### 实时建议（0.7.0 开始试用）

点一次跟随，桐木会在页面停稳后识别可见文字。写下「回归验证结果正常」，会提示补充实际观测值。改成「实测偏差 0.2 mm」，提示就会撤下。会议纪要里的「请小周尽快提交复核材料」和方法开发计划书里的「抽取若干样品重复测量」也可以试。

- Windows 点「跟随窗口」，选一个文档或浏览器窗口。小窗会留在最上层，默认自动识别场景，也可以手动切换。有建议时点「查看原句」就能核对识别结果，页面变化时原句会一起收起。即使切到其他应用，所选窗口仍在跟随。按小窗里的「停止」、在小窗按 Esc 或最小化小窗即可结束。
- Mac 在工作台点「跟随网页」，15 秒内切到 Safari、Chrome、Edge、Firefox、Brave 或 Arc。离开这个窗口就停止。核对办公软件请用下方的「跟随文档」。
- 网页跟随按窗口和标题识别，标题变化即停止。同标题的不同标签页可能无法区分。识别出密码、验证码等字样会停下，处理敏感内容前请主动停止。
- 跟随默认关闭。画面和识别文字只在本机内存处理，不进入待办。构建时用仓库里的中文例句训练小型分类模型，运行时配合字段规则给建议。它只覆盖上述三类中文表达，可能漏掉小字、复杂表格或上下文，无法判断整份材料是否合格。

### Windows

按 Ctrl + O 打开文件，也可以按 Ctrl + V 粘贴正文或截图。支持 DOCX、带文字的 PDF、TXT、Markdown、TSV、PNG、JPEG 和 WebP。一次最多打开 20 份，每份上限 32 MB、50 万字。粘贴内容和图片默认检查已看到的字段。确认内容完整后可点「按完整文档查漏」。

- 会议纪要支持三列表格、明确的负责人分工和未完成的勾选项。能识别「明天」和带具体时间的日期。确认提取结果后点「加入待办」。也可以直接输入「明天下午三点半提醒我复核报告」，按回车保存。点识别出的时间即可调整。运行时才会发出提醒。误删待办或草稿后，30 秒内可以点「撤销」。
- 打开按章节编号或按字段填写的方法开发计划书，点「带入草稿」，已有内容会自动填入新草稿。编辑时自动保存，可导出 Word。
- 打开的原文只留在本次会话，修改文件后会自动复查，退出后重新打开即可。草稿和待办保存在本机应用数据目录中的 `workspace.json` 和恢复副本。两端数据独立，未接入云同步。跨重启项目关联、语音和自定义场景见下方 Mac 版。

在 Windows 上使用 Node.js 24 开发和打包，在仓库根目录运行

```sh
npm ci --prefix windows
npm test --prefix windows
npm start --prefix windows
npm run dist --prefix windows
```

### Mac

有材料时，在访达中右键点 Word、PDF、文本或截图，选「打开方式 → 桐木」。也可以把材料拖到桐木应用图标。第一次打开无需先建项目。刚打开的材料排在「本次核对」，单份材料直接显示前三处问题。点原文行可展开上下文。回原来的编辑器修改并保存，桐木会复查仍在关联的文件。需要停止时点「保存原件后自动复查」旁的菜单。

没有材料时，直接启动桐木。首次启动会打开工作台。先看看示例里为什么只写「通过」还不够。切到「修改稿」，对比实际观测值和证据编号。示例使用虚构数据，不写入项目。之后可右键桌面图标打开「工作台」，或在桐木内按 ⌘1。

1. 每批最多打开 20 份本地文件，每份不超过 32 MB。可以拖入材料，或在工作台按 ⌘V 粘贴本地文件、截图或正文。也可以点「核对文件」。支持每行一个「字段名：值」，也能读取简单 Word 表格、制表符和 Markdown 表格中的成对字段。点开核对记录可看依据，点「查看第几行」展开附近原文。行号指提取后的文本行，可能与 Word 的排版、分页不同。
2. 材料中有明确的「项目编号」或「项目名称」，并匹配场景的多项字段时，桐木会尝试自动建项。截图、片段和识别出的历史参考不会自动建项。粘贴正文缺少字段时先按片段核对，可在详情点「按完整文档查漏」。文件中的复杂表格和图片仍请核对原件。
3. 桐木按标题、关键词和字段匹配场景。查看核对记录可纠正项目和场景。未确定归属的材料只在当前会话中显示。已归档的完整项目文件会在本机记住位置，重启后接着复查。
4. 从完整会议纪要自动提取待办，也可以直接说话或打字交代一件事。打开「待办」可增改、勾选和安排提醒。「进展」列出最近的变动。

### 离开后接着跟进

- 桐木运行时会检查主动导入的文件是否更新。退出期间不读文件、不发提醒。下次启动先复查已关联原件，再按更新后的日期提醒。上一版本没有保存位置的记录需要重新打开一次原件。
- 暂时读不到原件时，保留上次结果，暂停相关提醒和跨文档比对。原件回到原处后自动恢复。文件已移动时，点记录里的「重新定位原件」，选择能识别为同项目、同类型的材料。独立创建和手动调整的待办不依赖原件。
- 点记录里的「停止复查」会移除文件位置，保留核对快照和待办。正常跟进的待办继续按已有日期提醒，已暂停的待办可以手动编辑。需要再次关联时，重新打开原件。
- 项目、草稿、关联文件路径、核对结果及必要的原文片段、归类偏好和待办保存在本机应用支持目录下的 `桐木/Workspace/records.json`。截图、粘贴文字、历史示例和未归档的材料不建立跨重启文件关联。屏幕跟随始终单独开启。
- 误删待办、核对记录或项目时，在工作台点「撤销」，或在没有编辑文字时按 ⌘Z。可以从最近一次移除开始连续撤销。30 秒内没有继续移除或撤销、关闭提示或退出应用后失效。撤销不会覆盖后来做的修改，重新导入有冲突时保留新记录。恢复关联文件后先复查原件，再做提醒和比对。
- 工作台在同一目录保留一份本机副本 `records.json.recovery` 和校验值 `records.json.sha256`，随保存更新，不保留历史版本。主文件缺失或无法解析时，启动会尝试从校验通过的副本恢复，损坏原件另存为 `records.json.damaged-*`。这些文件可能含有相同的敏感内容，请一并保护。两份都无法恢复时停止写入，可从工作台打开记录文件夹。磁盘丢失仍需独立备份。

### 交代一件事

按 ⌥ 空格后打字或点麦克风说「明天下午三点提醒我核对材料」「十分钟后提醒我联系小周」「帮我记一下整理记录」。也可以在工作台的「待办」里直接写「下周二上午九点半核对样品」。首次使用就能记录个人事项。

提到唯一的已知项目名称或编号时会归到该项目。没有匹配、同时提到多个项目或与所选项目冲突时，会先记入个人待办。在项目页的「待办」里直接记事会默认归入该项目。说「查看待办」或右键桌面图标可以打开列表。

在本机按时间词解析一次性提醒。优先使用明确的日期和时刻，支持今天、明天、后天、星期和相对时长，仅有日期时按本地 17 点处理。没有解析出时间或时间已过的提醒请求会保留为待办，请点开补充时间。暂不支持周期提醒。直接交代的提醒按指定时间触发，手动添加和纪要提取的事项在距离截止超过 30 分钟时默认增加一次提前提醒。桐木运行时短暂显示桌面提示并保留工作台提醒，退出期间错过的提醒在下次启动时显示。点「知道了」只关闭提醒，勾选后才算完成。

直接粘贴下面这段普通笔记也能试用，无需建立项目。

```text
会议纪要
行动项
- 小林负责整理日志，2028年3月8日前完成。
- [ ] 小周：明天核对样品
- [x] 会议室已预订
```

「可跟进的事项」列出本次材料中识别到的候选项，最多显示 20 条。点「记到个人待办」或「记到项目待办」会单独记下这一条，可在待办中调整或移除。已勾选的行跳过。普通笔记仅解析行尾明确的年月日和可选时刻，相对时间会保留在原文中，不从阅读时间推算。普通笔记、截图和缺失字段的片段不会自动安排提醒。

完整会议纪要可使用简单的 Word 表格、Markdown 表格、制表符分隔的三列，或每条任务从「待办事项」开始分三行填写。示例如下。

| 待办事项 | 负责人 | 截止日期 |
| --- | --- | --- |
| 补交标签原始图像 | 小周 | 2027-01-15 16:30 |
| 核对方法名称 | 小林 | 2027-01-16 |

已关联的原文件更新后，自动同步未被手动修改的同名任务。标题更改视为新任务，原条目暂停提醒。手动编辑、已完成或已移除的待办不会随同一份纪要的常规复查反复建立。只粘贴片段、参考样例、屏幕跟随和未归类的材料均不自动创建待办。合并单元格和复杂排版请核对原件。

### 边写边核对

在工作台点「跟随文档」，再切到前台的 Word、WPS、Pages、文本编辑、预览或 Notion 桌面版。建议在文档标题中写明项目编号，在正文中每行填写一个字段。打开对应文档后会按窗口标题、项目编号和可见字段重新匹配场景。可尝试在测试记录中写入「实际结果：通过」，再将其替换为观测值。

- 跟随默认关闭。没有系统录屏授权时可以继续使用核对文件和粘贴正文。右键悬浮图标或菜单栏眼睛可停止跟随，隐藏悬浮窗、打开场景编辑器、启动逐步指导和退出也会停止跟随。停止看屏不影响单独选取的文件更新检查。
- 切换窗口或修改内容时会撤下旧提示。点提示或小图标可去工作台查看上次识别的字段、核对依据和纠正归属。本次跟随期间，纠正只适用于原窗口和同一标题。若没有识别出字段或项目，可改用文件核对。仅凭窗口无法可靠区分同标题标签页。
- 跟随只在本机处理指定应用的前台文档窗口，不保存画面或识别原文。标题中明确匹配项目编号、识别到至少两个核对字段并保持稳定五秒后，「进展」会记下时间、场景和核对数量。半小时内同类结果只记一次。屏幕内容不会自动生成或完成待办。处理敏感信息前请停止跟随。

### 悬浮窗

点击桌面小图标展开桐木，跟随文档或有工作提醒时会打开工作台。切回其他应用或点回练习表单时，悬浮窗自动缩成 26 × 26 的图标，再次点击可恢复草稿或查看当前步骤。收起期间，已开启的语音输入和指导会继续运行，麦克风和眼睛标记分别表示语音输入和看屏。

右键点图标或展开的悬浮窗，可以停止语音输入、结束指导、隐藏悬浮窗或退出桐木。隐藏会停止语音输入和指导。要重新显示，点菜单栏里的桐木图标或按 ⌥ 空格。

点悬浮图标，点「…」，选「练习 · 填写检测申请」。自己勾选红圈里的「非标方法」，填写编号 `FG-017`，再填写名称「兼容性测试」。填对后红圈会移动。练习只读取这张本地表单的状态，不需要录屏权限，内容不会保存或提交。

### 跟着场景操作

1. 打开要处理的页面。点「…」选择场景，或在场景与标准点「开始指导」。浮窗会显示当前步骤、提示和进度。你负责操作，桐木不控制键盘、鼠标，也不会提交数据。
2. 有录屏权限时，桐木查看启动时鼠标所在的显示器。比如选择「会议纪要检查」，当会议时间、参会人员和议题都有值后，桐木会接着核对待办。缺少截止日期时，能唯一定位就会圈出对应位置。红圈不拦截点击。
3. 屏幕变化后会重新核对。画面上有明确的完成依据才会自动前进。仅出现按钮、文字不清、多个同名目标、需专业判断时，请自行核对后点「下一步」。可以点「上一步」回看。
4. 点暂停或按 ⌥ 空格可暂停和继续。点 × 结束指导。结束、隐藏悬浮窗、打开场景与标准或同一步停留 10 分钟后停止看屏。菜单栏眼睛图标表示正在观察。日常待机不会持续抓屏。
5. 未开启录屏权限时可以直接翻看文字指引，或点粘贴图标核对一张截图。需要实时圈选时可点「去设置」自行开启录屏，再点「重试」。不需要辅助功能权限，不主动弹出整屏共享选择器，保留系统隐私指示。

### 用已有资料指导写作

拖入方法开发计划书，或粘贴正文。计划书里的「一、方法名称」「（三）适用范围」「5.1 检测参数」和 Markdown 小标题下可以接一段正文。保留提纲中的字段名称。核对记录里能展开有问题的行及附近原文，点「在访达中显示」可以找到当前关联的本地原件。

- **接着原文写**。在项目页或核对记录里点这个按钮，把这份计划书中明确的内容带到新草稿，跳到首个待补项。重名字段、占位值和已发现的冲突不直接带入。有多份计划书时请点开要用的那份。只适用于与内置九项提纲字段一致的写作场景。原件不变，草稿独立保存，后续修改原件不会覆盖你的草稿。
- **还没有项目编号**。完整计划书没有填写项目标识行、能识别唯一的方法名称和至少三项字段时，点「建项目并续写」可直接用方法名称命名项目。也可以点开记录选择已有项目。其他文件不会仅凭相同的方法标题自动归入这个项目。截图、参考资料和未确认完整的粘贴片段不提供此操作。
- **从头写**。在左侧选择项目，点「撰写」旁的文档名称。全新安装自带三章九项的方法开发计划书提纲，无需录屏。项目要求中可以设置「方法名称：标签打印清晰度测量」。新草稿会尝试带入项目要求或同项目完整材料中一致的方法名称、产品名称、软件版本、检测标准和技术依据，并显示来源。手动修改或清空后保留你的选择。填写时，右侧会指出和项目要求、同项目已核对原件的差异。遇到矛盾请回查原件。离开写作页后，可在同一个项目中点「继续写作」。也可在场景与标准导入 [虚构的写作练习](tests/writing-sample.json)，试用带示例的写作格式。

在场景与标准点「导入场景」，选择包含参考原文的单个技能 JSON 文件。导入会复制资料并拒绝同名覆盖。来源为 Notion 时，Markdown 中的 Notion 页面链接会列在对应章节。导入保留当时的资料，后续编辑不会回写 Notion 或自动拉取更新。

同一写作场景在每个项目中分别保留一份本机草稿，随项目存储和删除。直接从工作台总览或菜单打开的独立草稿继续使用原有本机偏好设置，不自动归入项目。项目草稿导出时带项目名称和已有编号。点「导出草稿」可以另存为 Word (.docx) 或 Markdown (.md)。导出的 Word 采用新的标题、章节和字段排版，不复刻原文档的表格、批注或图片。已关联的本地原件不能作为导出目标。工作台上的「原文」显示最初材料的核对结果，项目草稿的填写进度单独显示。

左侧写自己的内容，右侧随焦点切换提示和旧例。「帮我看看这一章」只把本章草稿和写作要点交给本机模型，旧案例单独展示，修改建议不会自动改稿。进度仅用于查漏，不作为专业审查结论。复制全文或导出草稿时不会混入案例，未填字段显示「待补充」。

已有 Word 或 Notion 文档时，可按相同字段名和全角冒号排版，点「在其他应用写」启用看屏提示。文件核对支持的编号分段解析不用于屏幕截图。只核对当前可见的文字，表格、跨行内容和部分遮挡可能影响识别。外部文档和本机草稿分别保存。

技能 JSON 由 `name`、可选的 `keys` 和 `steps` 数组构成。每个步骤包含 `name`，可选 `desc`、`reference`（内嵌的 Markdown 参考资料）和 `fields`（逗号分隔）。写作技能的每个步骤都须有非空 `writing` 数组，每项提供 `label` 和 `prompt`，可附 `example`。字段名自动用作看屏检查项。可用 `Tongmu --test-writing /path/to/skill.json` 在临时场景与标准验证写作包。

### 写自己的场景

点「… → 场景与标准」或按 ⌘,，点「＋」新建。每步写一件事，第一行是标题，后面写说明。建议将界面上实际显示的名称放进「」中。例如下面三行各写成一步。

- 点击「新增」
- 选择「非标方法」
- 在「方法编号」输入「FG-017」

桐木会尝试找到步骤中的目标文字。填值核对需要屏幕清楚显示同一行的字段名、冒号和内容，选择核对需要明确的已选状态。没有可验证的结果时，点「下一步」继续。翻页仅切换提示，不代表提交或通过验收。

- 用 ⌘V 或 Ctrl+V 在光标处插入截图和文件，图片下方可以继续写字。也能拖入文件、点段落旁的「＋」或步骤右上角的回形针。点图片或文件名可预览。新附件复制到本机应用支持目录，旧附件路径保留。移除引用不会删除原件。
- 拖动步骤编号旁的六个点排序，点击两步之间的箭头插入新步骤。编辑停顿约半秒、切换技能、关闭窗口或退出时会自动保存。顶部箭头或正文中的 ⌘Z 和 ⇧⌘Z 可撤销和重做。每个技能在本机保留 20 次改动，重启后仍可撤销。指导时跳过空步骤。
- 场景与标准「问 AI」可阅读整份技能和引用资料，留空点「总结」或直接输入问题。指导时按顺序整理步骤与附件，先用屏幕文字定位和核对，复杂步骤再用本地视觉模型结合画面和资料生成提示。附件内容不能作为当前页面已完成的证据，技能内容不加入日常聊天历史。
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
bash tests/workspace.sh
bash tests/center.sh
./mac/build.sh
"assist/.build/桐木.app/Contents/MacOS/Tongmu" --test-guidance
"assist/.build/桐木.app/Contents/MacOS/Tongmu" --test-writing tests/writing-sample.json
bash tests/watch.sh  # synthetic frames, no capture permissions needed
open "assist/.build/桐木.app"
```

The script builds the native panel, bundles Node, the local MCP tools and (when an update key is configured) Sparkle 2.11.1, signs the bundle ad hoc, verifies its signature and runs layout and workflow smoke tests. Sparkle is fetched from its official release with a pinned SHA-256 checksum. The script does not notarize or distribute binaries. The app runs without a web server. Skills are saved in local app preferences. The MCP filesystem server exposes only the bundled reference guides to the workflow runner.

## 云端开发与试用版更新

代码可以一直在云端改。GitHub Actions 的 `Desktop checks` 会在 Windows 和 Apple Silicon Mac 上打包、启动验收，并用一次性密钥检查更新包和更新说明的签名。普通提交和 PR 都不会发布给试用设备。

普通检查不上传安装包，也不建立 npm 缓存。发布时 Windows 安装包只在两台构建机器间临时传递，发布作业结束就删除，另设一天过期。`Clean Actions storage` 会在构建结束后和每天清理：删除超过 1 天的临时产物、超过 7 天的已完成运行记录，以及 7 天未使用的旧缓存。供设备更新的安装包保存在 Releases，清理工作流不会删除它们。

首次配置时，在装有 Node.js 和已登录 GitHub CLI 的云端运行一次：

```sh
bash mac/setup-updates.sh
```

它会建立本项目的更新签名密钥，将私钥保存为仓库 secret `SPARKLE_PRIVATE_KEY`，公钥保存为仓库 variable `SPARKLE_PUBLIC_KEY`。私钥备份留在 `~/.config/automate/sparkle-ed25519.key`，不要提交到 Git。已有配置时脚本会停止，不会换掉旧设备信任的密钥。没有配置密钥的本地构建仍可运行，自动更新仅在配置公钥的发布版启用。

调试完成后打开 [Publish desktop preview](https://github.com/yuruotong1/autoMate/actions/workflows/desktop-release.yml)，选择 master，点「Run workflow」。两项都可以留空，默认沿用桌面版本号和最新提交标题，构建号自动递增。也可以在云端运行

```sh
gh workflow run desktop-release.yml --ref master
```

两端安装包放在同一个 `desktop-v版本-构建号` 预发布版本中。上传并回读核对两个安装包后，一起更新 `desktop-updates` 分支的 `appcast.xml` 和 `windows.json`。签名不符或旧构建号会中止发布，失败后请发起一次新的工作流。

Windows 首次安装后，启动时和运行期间每小时检查一次更新。点左下角「有更新」，确认后下载并校验安装包，安装完成后重新启动。点「关于桐木」可关闭自动检查。更新说明、版本、构建号和安装包的 SHA-256 摘要由发布端签名，签名密钥不随应用发放。

其它设备第一次从预发布版本下载 `autoMate-…-mac-arm64.zip`，解压后将「桐木.app」放进「应用程序」。0.4.4 及更早的桌面版需要手动替换一次。之后默认每小时检查一次。发现新版时，点菜单栏的「有更新」查看改动，确认后下载、验证、安装并重启。右键菜单栏图标或点悬浮窗「…」，也可以选「检查更新…」或关闭「自动检查更新」。退出前会自动保存技能，保存失败会返回编辑器，已保存的技能、附件及应用支持目录中的模型保留。

Mac 试用包面向 Apple Silicon、macOS 14+，仍使用临时代码签名，尚未经过 Apple 公证。其它 Mac 首次打开时可能需要在「系统设置 → 隐私与安全性」中允许打开。这个工作流打的是标准版，不携带 BGE、Gemma 权重或 LiteRT 运行库。需要本地模型的实验构建请看下文。

更新发布工具的本地测试：

```sh
python3 -m unittest discover -s tests -p 'test_updates.py' -v
bash mac/package.sh  # 不再要求内置向量模型；也仍接受 EMBEDDED_ROUTER
```

### 配置发布者身份

[云端签名和升级验收](docs/distribution.md)说明如何启用 Mac 公证和 Windows 发布者签名。启用后仍使用原来的发布入口，版本号和说明均可留空。

### 独立内测包

在 Apple 芯片的 Mac 上安装 Xcode 命令行工具，在仓库根目录运行 `bash mac/beta.sh`。构建使用已纳入 Git 的工作区文件、校验过的 Node.js 和锁文件中的运行依赖。安装盘的 Finder 布局在临时 Python 环境中生成，依赖按版本和哈希校验。成功后在输出的 `assist/.build/beta.*/` 目录运行 `shasum -a 256 -c SHA256.txt`，核对安装盘、应用压缩包和试用材料。

安装盘和应用压缩包包含同一份桐木，任选其一。打开安装盘，将桐木拖到「应用程序」，推出安装盘后从「应用程序」启动。更新时先退出旧版，在原位置替换。项目和偏好保存在应用包外。构建和解包验证使用的临时应用会在脚本退出时清理。

内测包只有本机临时签名，尚未公证，其他 Mac 可能阻止打开。包内含核对规则、OCR 和本地工作台，排除个人资料、语义路由权重和生成式聊天模型。可以说「打开工作台」「十分钟后提醒我检查版本」或「查看待办」。写作页显示本章待补项，场景编辑器隐藏模型问答入口。

### 公开分发前

- `bash mac/release.sh --check` 仅检查本机工具、有效的 Developer ID Application 证书及私钥和钥匙串配置名称。存在多个有效身份时通过 `TONGMU_SIGN_ID` 指定证书指纹。`TONGMU_NOTARY_PROFILE` 填已有 notarytool 钥匙串配置的名称。本地检查不验证远程凭据。
- 仅在获准向 Apple 发送安装包后运行 `bash mac/release.sh --notarize`。脚本从已提交的代码构建，分别为内置 Node 和主程序签名，提交应用进行公证。通过后装订票据，再生成和公证已签名的安装盘。脚本不会发布到 GitHub。超时先按本地 `notary.*/` 目录里的任务 ID 查询结果。
- 公开发布前还需在另一台 Mac 上从实际下载的文件验证首次启动和升级。[Apple 软件分发指南](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)和[公证流程](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

## 离线测试构建

在支持的 Mac 上，解压后打开桐木即可。无须安装推理环境，无需登录。语音使用系统听写，屏幕图像由 Tesseract 转成文字。内置的 BGE 只负责中文语义匹配。试试输入「帮我看看散会后谁负责，哪天交」。目前语义匹配仅覆盖两条预设技能，改动技能集合时回退到关键词。普通构建不含聊天模型。

本地对话测试版可在构建前将环境变量 `LITERT_LIB` 指向 LiteRT-LM 0.21.0 的 arm64 动态库。本机开发可在签名前将已有的 `gemma-4-E2B-it.litertlm` 放在应用包的 `Contents/Resources/` 下，或在签名后放在应用同级目录或 `~/Library/Application Support/桐木/Models/`。不要把带权重的本地测试包当作发布包。普通对话接收主动提交的文字和最多三轮简短历史。主动问图会单独传入当次截图与 OCR 参考文字，不拼接历史，也不把图像对话放入历史。模型不接收原始麦克风音频。缺少模型时仍支持本地核对、记录待办和打开工作台。运行 `node tests/dialog.mjs "$APP" --live` 检查本地模型，再用 `"$APP/Contents/MacOS/Tongmu" --test-voice` 回放模拟识别结果，不会开启麦克风、扬声器或抓屏。运行 `"$APP/Contents/MacOS/Tongmu" --test-skill-ai` 可用临时文档和应用图标检查多步骤图文问答。

### 桌面验收

1. 在悬浮窗粘贴「你好」并回车，确认回答保留。再逐键输入 `6-3`，点箭头，确认可以继续输入。空输入按回车不清除回答。
2. 点击麦克风，检查系统权限提示和「在听」状态。点方块后应恢复输入框。输入 `/语音自检`，本地合成语音「请问三加五等于几」送入系统识别器，核对转写，有本地模型时再核对回答。自检不打开麦克风，也不测试外放。
3. 输入 `/收音自检`，看到提示后对着麦克风说「三加五等于几」。识别到算式或超时后自动结束，全程不外放。
4. 验收真人对话时，在安静环境中说完一句，停顿后不点停止，确认回答以文字显示且没有播报。接着说下一句，检查是否能连续提问。按 Esc 后确认麦克风已释放。

以下仅供开发者复现。使用 experiments/router/README.md 指定的两个模型文件、onnxruntime-web@1.23.2 与 @huggingface/tokenizers@0.3.0 的 npm 包目录，以及微软 onnxruntime v1.23.2 源码根目录的 LICENSE 和 ThirdPartyNotices.txt。打包脚本核对文件校验值并预计算示例向量，避免每次启动都编码 19 条参考文本。

```sh
export EMBEDDED_ROUTER="$PWD/assist/.build/embedded"
node assist/router/pack.mjs "$MODEL_DIR" "$ORT_WEB_DIR" "$TOKENIZERS_DIR" "$NOTICES_DIR" "$EMBEDDED_ROUTER"
bash mac/package.sh
```

脚本在临时目录构建并解包检查，通过后仅在新的 release 子目录保留 ZIP。仅为本地预览，未公证。发布前必须复核模型转换版本、分词器和依赖的许可与声明。共享推理模块使用单线程 WebAssembly，宿主需提供本地资源读取接口，桌面窗口、音频与权限交互仍需逐平台实现。只有 Apple Silicon Mac 通过本地测试。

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
