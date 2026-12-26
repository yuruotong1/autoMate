# 端侧工作流选择实验

2026-12-26，Apple Silicon，64 GB，客户端基线 95348c4。脚本只用合成文本和图片，运行时不采集屏幕、不操作桌面、不调用云端模型。实验代码未接入客户端。

## 如何读结果

候选为测试记录预审（0）、会议纪要检查（1）、保持安静（-1）。profiles.json 中的 19 条描述按组向量化，减去整体中心再归一化，各组取最高两项余弦相似度的均值。没有微调。分数不代表概率。

在 32 张常规和 16 张易混淆的合成图片上，用客户端的 window_text 和 region 提取文字。每组正负各半。下表复用相同 OCR 结果，先按期望介入与否分组，再比较候选。每张图单独统计，未计入通知冷却。

| 方案 | 正确选中 / 24 | 错选 | 漏掉 | 误报 / 24 |
|---|---:|---:|---:|---:|
| keyword 现有关键词 | 8 | 0 | 16 | 16 |
| rule 字段规则 | 11 | 0 | 13 | 8 |
| semantic BGE 三类取最高 | 23 | 1 | 0 | 18 |
| routed 规则无法判断时才调 BGE | 21 | 0 | 3 | 8 |
| verified 先看字段再让 BGE 复核 | 21 | 0 | 3 | 6 |

verified 在 48 例中放行 31 例，要求最高分至少 0.15 且领先第二名至少 0.05。audit.mjs 为比较各策略实际对全部 OCR 文本计算向量。top 为强制二选一。verified 在易混淆组仍有 4/8 误报，包含只读模板。合成数据不能推算日常打扰次数或长期功耗。

results.json 保存分组计数和时间，verifiedErrors 为组内从零起算的下标。replayOnly 是 routed 的图片处理耗时，不含窗口稳定等待和通知。warmMs 用 64 条文本各重复 5 次，计编码及相似度。processStartMs 用常规组 routed 请求的 7 条文字逐次新建进程，包含 Python 启动、校验、初始化、参考向量和首次打分，系统可复用文件缓存。两个时延均不含 OCR。

## 本地复现

从仓库根目录运行。需 macOS、Swift、系统简体中文句向量、Node 22+、Python 3.12。先准备 assist 的 npm 依赖，在独立 Python 环境安装 numpy==2.3.5、onnxruntime==1.23.2、tokenizers==0.22.1。模型取自 [Xenova 导出](https://huggingface.co/Xenova/bge-small-zh-v1.5/tree/75c43b069aac4d136ba6bc1122f995fedcfd2781)，bge.py 会校验两个文件。

```sh
D="$PWD/assist/.build/router"
mkdir -p "$D"
base=https://huggingface.co/Xenova/bge-small-zh-v1.5/resolve/75c43b069aac4d136ba6bc1122f995fedcfd2781
curl -fL "$base/onnx/model_quantized.onnx" -o "$D/bge.onnx"
curl -fL "$base/tokenizer.json" -o "$D/bge-tokenizer.json"
swiftc -O -module-cache-path "$D/cache" experiments/router/Embed.swift -o "$D/embed"
swiftc -O -module-cache-path "$D/cache" experiments/router/Render.swift -o "$D/render"
export VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1
REPORT="$D/apple.json" node experiments/router/run.mjs "$D/embed"
REPORT="$D/bge.json" node experiments/router/run.mjs python3 experiments/router/bge.py "$D"
node experiments/router/replay.mjs "$D"
node experiments/router/replay.mjs "$D" --hard
node experiments/router/audit.mjs "$D"
node experiments/router/wake.mjs "$D"
```

两次回放复用临时图片文件名，文字和判定分别保存在 screen.json 和 hard.json。audit.json 记录每例分数。
