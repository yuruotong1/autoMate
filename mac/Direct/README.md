# 桐木 SkyCUA

这是独立的 Apple Silicon 开发目标。悬浮窗接收一条语音或文字指令，交给本机的 SkyCUA 27B 四位量化模型判断动作。普通版仍然使用原有的构建入口。

按 **⌥ 空格** 打开输入框，输入后按回车，或点麦克风说一句话。执行中点停止按钮或按 Esc 可取消。桌面操作前先切到目标窗口。桐木会检测窗口切换、遮挡和重复动作，无法确认落点时会停止。模型可能判断错误，请在可撤销的任务中使用。

- 桌面操作需要系统允许控制目标 App 和录屏。语音输入另需麦克风和本机中文听写资源。请按系统提示授权。
- 明确的网页搜索会把搜索词交给默认浏览器打开必应。该流程只给模型看输入栏，其他桌面操作使用目标窗口截图。
- 当前支持操作窗口和打开搜索结果，尚不支持阅读多个网页并生成文字摘要。模型运行在本机，浏览器和被操作的应用仍可联网。

## 准备本机运行环境

使用支持 macOS 27.3 SDK 的 Xcode 命令行工具、Python 3.12 和 Apple Silicon Mac。以下命令从仓库根目录运行。首次准备会下载模型和代码，已有相同环境可跳过。模型权重和签名材料留在本机。

```bash
root="$HOME/Library/Application Support/SkyCUA"
mkdir -p "$root"
git clone https://github.com/Accio-org/SkyCUA.git "$root/SkyCUA"
git -C "$root/SkyCUA" checkout --detach 41490cd327296e3fdfae4b166487cea679f2cfa6
python3.12 -m venv "$root/venv"
"$root/venv/bin/python" -m pip install \
  'mlx-vlm @ git+https://github.com/vanch007/mlx-vlm.git@5f1ccf8dc2b655ce085677739dbdca497f0c2cbf' \
  'mlx==0.33.0' 'transformers==5.27.1' 'huggingface-hub==2.9.0'
"$root/venv/bin/hf" download vanch007/SkyCUA-27B-mlx-4bit \
  --revision 7e0e3f0d5a3f04c00110d00f93b8c99ce92cfc24 \
  --local-dir "$root/SkyCUA-27B-mlx-4bit"
```

## 测试与构建

```bash
bash tests/direct/test.sh
# 仅第一次在本机生成开发签名时运行下一行
/usr/bin/python3 mac/Direct/local-sign.py --create
bash mac/Direct/build.sh
open "assist/.build/桐木 SkyCUA.app"
```

测试使用合成中文语音、模拟窗口和真实的本机模型，不会点击实际桌面或打开搜索结果。需安装中文系统语音 Tingting。macOS 26 及以上还会测试本机听写。

签名脚本将本机开发身份导入用户钥匙串，后续构建复用同一身份。请保留原签名、应用标识和安装位置。系统决定是否保留权限。此构建未做分发公证。
