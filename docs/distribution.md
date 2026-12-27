# 发布者签名与升级验收

试用设备只需手动安装一次。云端更新用仓库原有的 Ed25519 密钥验证，两种系统的发布者身份由各自的证书验证。更换发布者证书时保留原有更新密钥和应用 ID。

## 一次性配置

由发布负责人在 GitHub Actions 的 Secrets and variables 中完成。以下凭据只适用于拥有可导出身份的发布者。不要在聊天、源码或发布说明中填写私钥和密码。使用硬件令牌或托管签名服务时，应接入该服务的签名工具，不导出私钥。

| 类型 | 名称 | 用途 |
| --- | --- | --- |
| Secret | `MAC_CERT_P12` | 仅包含一个有效 Developer ID Application 身份和私钥的 PKCS#12 文件，编码为 Base64 |
| Secret | `MAC_CERT_PASSWORD` | 上述文件的密码 |
| Secret | `APPLE_API_KEY_P8` | 用于公证的 App Store Connect 团队密钥文件，编码为 Base64 |
| Variable | `APPLE_API_KEY_ID` 和 `APPLE_API_ISSUER` | 上述团队密钥的 ID 和签发者 ID |
| Secret | `WINDOWS_CERT_PFX` 和 `WINDOWS_CERT_PASSWORD` | Windows 代码签名 PFX 文件的 Base64 内容及其密码 |
| Variable | `DESKTOP_SIGNING` | 准备好两端身份后设为 `required` |

保留 `SPARKLE_PRIVATE_KEY` 和 `SPARKLE_PUBLIC_KEY`。只在可信的 master 上运行发布工作流。启用正式签名后，缺少身份、签名校验失败或 Apple 未接受公证都会中止发布。未设置 `DESKTOP_SIGNING` 时生成普通试用包，系统可能提示无法确认开发者。启用后请保留这个开关。

Mac 先签名 Sparkle 的各个组件、框架和本机运行程序，然后签名应用。Apple 接受公证后，附加公证票据，重新解包核对应用和团队。Windows 检查程序和安装包都有受信任、带时间戳且发布者一致的签名。最后核对上传内容，两个更新列表一起生效。

## 升级验收

Windows 在隔离的测试账户中，先下载 0.6.0 第 28 版并核对固定摘要，再安装、创建待办、编辑草稿和退出。使用新版安装器覆盖旧版后，从同一测试目录重新打开，核对日期、负责人和文本。Mac 使用相同版本对应提交的存储代码写入项目、草稿和已完成待办，用新版本读取并再次保存。Mac 的这一项只验证文件兼容性。

发布前还应在另一台设备上打开旧版，从「有更新」进入升级。确认只有点击后才开始安装，重启后显示新的构建号，草稿、待办及自动检查偏好均保留。首次正式签名时还要验证从临时签名版本升级以及从浏览器全新下载安装。不要为测试关闭系统安全设置。
