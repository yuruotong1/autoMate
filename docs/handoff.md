# 桐木桌面版开发交接

0.6.0 延续了 `codex/work-assistant` 的工作台，新增 Windows 桌面版和两端点击更新。后续开发从 master 继续，发布方式见[云端开发与试用版更新](../README.md#云端开发与试用版更新)。

## 先跑通一件事

用访达打开一份脱敏的扩项材料，让桐木识别项目和场景，指出要补的内容及依据。用户在原编辑器里修改，保存后应看到新结果。第二个用例是打开会议纪要，检查负责人、日期和待办，重复打开不重复提醒。

首次使用无需填写项目表。能推断的信息直接带入，无法判断时只询问缺失项。保留连续语音输入和文字提示，操作由用户执行。真实资料、模型、签名和安装包不放入源码仓库。

## 接手位置

| 工作 | 代码入口 |
| --- | --- |
| 打开文件、唤起工作台 | [文件类型](../mac/Info.plist)和[应用入口](../mac/main.swift) |
| 排队核对、重复打开、原件复查 | [WorkCenter](../mac/WorkCenter.swift) 和 [WorkFiles](../mac/WorkFiles.swift) |
| 项目识别、场景和字段依据 | [WorkIntake](../mac/WorkIntake.swift) 和 [WorkReview](../mac/WorkReview.swift) |
| 本次核对、原文展开、归类 | [WorkView](../mac/WorkView.swift) 中的 `OpenReview` 和 `ReportDetail` |
| 待办、进度、恢复 | [WorkLedger](../mac/WorkLedger.swift) 和 [WorkStore](../mac/WorkStore.swift) |

## 已验证和待验证

- `bash tests/finder.sh --preview` 已通过。macOS 打开虚构 Word 文件，识别一个项目和两处问题。再向原进程发送 Markdown 和 Word，生成一条待办。测试使用单独的应用标识和临时存储，未手动验证访达菜单的显示顺序。
- `bash tests/center.sh` 已通过。覆盖连续打开、重复文件、混合成功与失败、重启复查、归类和提醒。重复打开未改动文件时，只改变呈现顺序，保留原时间和进展。
- `bash tests/center.sh --live` 需在已解锁、显示器点亮的图形会话中重跑。本轮后两次运行时锁屏，无法读取测试窗口。真实 Word 和 WPS 的窗口跟随仍需单独验收。
- 在 Apple 芯片 Mac 上运行 `bash mac/beta.sh` 验证 0.5.9 的打包、解压、签名检查和安装盘。正式分发还需 Developer ID 签名、Apple 公证和另一台 Mac 的下载安装验收。详见[验收清单](acceptance.md)和[分发说明](../README.md#独立内测包)。

## 0.6.0 复查

Mac 的临时核对只改本次显示结果，不能覆盖旧项目和待办归属。Windows 在 `windows/ui/review.mjs` 识别材料，使用 `studio-model.mjs` 的测试和会议字段。运行 `npm test --prefix windows` 检查去重前的提取、恢复和签名校验。打包后运行 `Tongmu.exe --smoke-test`，会在独立临时目录验收示例、Word、PDF、OCR、待办和草稿，不会写入真实工作区。
