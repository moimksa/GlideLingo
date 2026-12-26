# 参与 GlideLingo 开发

GlideLingo 是一款用 Swift 编写的 macOS 翻译工具，界面使用 SwiftUI 和 AppKit。本文介绍如何在本机编译、测试和提交修改。安装与日常使用请参阅[项目首页](README.md)。

## 本地开发

开发环境需要搭载 Apple 芯片的 Mac，以及包含 macOS 26 或更新版本 SDK 的 Xcode 工具链。应用最低支持 macOS 15.2。在仓库根目录运行所需的命令，构建结果位于 `.build/`。

```sh
./build.sh debug
./build.sh test
./build.sh
```

第一条命令生成调试版，第二条运行测试，最后一条生成启用编译优化的本机版本。

测试需要已登录的 macOS 图形桌面。测试程序使用独立的应用标识和临时目录，通过 `URLProtocol` 模拟模型服务，无需填写真实密钥。如果系统已安装中英翻译语言包，测试还会调用 Apple 翻译。

截图翻译测试位于 `Tests/ScreenshotTests.swift`。模拟服务会分次返回译文，检查浮窗能否提前显示首段，以及中断后会不会误用不完整的结果。测试中人为设置的延迟只用于验证显示顺序，不能用来估算实际服务的速度。

### 界面预览

测试程序会创建示例窗口。已有录屏权限时，ScreenCaptureKit 只截取测试进程自己的窗口。没有录屏权限时，程序直接渲染窗口内容。

示例页面的插图和固定译文位于 `Tests/Sample.swift`。测试生成的预览保存在 `.build/previews/`。将预览加入文档前，请逐张检查内容和图片元数据。首页封面可通过 `./scripts/cover.sh` 重新生成。

## 签名与权限

默认构建使用临时签名。重新编译后，macOS 可能再次要求录屏授权。经常更新源码时，可以将环境变量 `SIGN_IDENTITY` 设为本机已有的签名身份。更新前先退出旧版，保持应用标识一致，并尽量沿用原安装位置。

在系统设置中，应为当前运行的 GlideLingo 授予截图权限。打开权限后，按系统提示退出并重新启动应用。如果仍然无法截图，可在应用的权限提示中点击「在访达中显示」，核对实际运行的版本。无需重置其他应用的权限。

构建脚本只负责本机签名，不包含 App Store 签名或公证流程。请勿提交证书或私钥。

## 代码结构

| 目录 | 主要内容 |
| --- | --- |
| `Sources/App` | 菜单栏、全局快捷键注册、窗口状态和本地设置 |
| `Sources/Capture` | 屏幕框选、Vision 文字识别、段落排版和截图浮窗 |
| `Sources/Translation` | Apple 翻译会话、模型服务配置、兼容接口和 DeepSeek 图片识别 |
| `Sources/UI` | 输入窗口、快捷键录制、外观设置和双语对照 |
| `Tests` | 模拟服务、原生控件测试和示例页面 |
| `Tools` | 使用 SwiftUI 绘制应用图标和首页封面 |

修改快捷键时，`Sources/App/Shortcuts.swift` 负责保存组合键并向系统注册，`Sources/UI/ShortcutSettings.swift` 负责录制。相关测试位于 `Tests/ShortcutTests.swift`，包括按键冲突、交换快捷键和注册失败后保留原设置的情况。

## 提交前检查

每次提交尽量集中解决一个问题。修复接口问题时，请添加模拟响应用例，检查请求地址和身份验证方式，并覆盖请求失败的情况。

```sh
xcrun swift-format format --in-place --recursive Sources Tools Tests
./build.sh test
```

将本次修改加入 Git 暂存区后，再运行以下检查。

```sh
git diff --cached --check
python3 scripts/check-public.py
```

检查脚本只读取已暂存的文件。增加新的文件类型或目录时，需要同步更新脚本中的允许列表。请同时人工检查待提交的差异和图片。复现步骤及截图应使用虚构内容，不得包含私人文档、真实密钥、个人服务地址或本机用户目录。
