# Contributing to GlideLingo

欢迎提交小而明确的改动。截图和复现步骤请使用虚构内容，尤其避免把私人文档、接口地址、密钥或自己的工作目录放进截图。

## 开发

```sh
./build.sh debug
./build.sh test
./build.sh
```

使用 Apple 芯片 Mac 和带 macOS 26 或更新 SDK 的工具链。最低运行系统为 macOS 15.2。构建产物在 `.build/`。测试需要已登录的图形桌面，使用单独的 Bundle ID 和临时目录。网络请求由 URLProtocol 模拟，不需要用户密钥。系统已安装中英语言包时，测试还会尝试本机翻译。

测试会生成示例窗口。如果有录屏权限，ScreenCaptureKit 的过滤器仅纳入测试进程自己的窗口。没有权限时只渲染窗口内容。页面插图和样例译文在 `Tests/Sample.swift` 中，预览在 `.build/previews/`，需人工检查后再选入文档。运行 `./scripts/cover.sh` 可重新生成封面。

## 签名与权限

默认构建使用临时签名。需要在源码升级时保持同一签名身份，可让 `SIGN_IDENTITY` 环境变量指向已配置的本机签名身份。确保应用标识一致，升级前退出旧版，尽量保持安装位置固定。此选项只用于本机构建，不包含商店签名或公证。请勿提交证书或私钥。

截图权限应在系统设置中授予正在运行的 GlideLingo。打开开关后按提示退出并重新打开。若重新签名后权限失效，可在权限提示中选择「在访达中显示」核实正在运行的版本。不要重置其他应用的权限。

## 代码地图

| 目录 | 职责 |
| --- | --- |
| `Sources/App` | 菜单栏、快捷键、窗口状态和本地设置 |
| `Sources/Capture` | 屏幕框选、Vision 识别、文字分组、排版、浮窗 |
| `Sources/Translation` | 服务配置、Apple 翻译会话、兼容接口及 DeepSeek OCR |
| `Sources/UI` | 输入、设置、外观、双语对照与浮动工具栏 |
| `Tests` | 模拟服务、原生控件测试、月球示例和排版检查 |
| `Tools` | 用 SwiftUI 绘制图标和 README 封面 |

## 提交前

```sh
xcrun swift-format format --in-place --recursive Sources Tools Tests
./build.sh test
git diff --cached --check
python3 scripts/check-public.py
```

检查脚本只读 Git 暂存区。新增文件类型或目录需要更新允许列表。请同时人工检查暂存差异和所有图片。修复接口问题时应新增模拟响应用例，涵盖请求目的地、鉴权和失败行为。
