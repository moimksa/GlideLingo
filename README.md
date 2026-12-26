<p align="center">
  <img src="docs/images/cover.png" width="100%" alt="GlideLingo · Translate right where you read.">
</p>

<p align="center">
  <strong>框住一段外文，在原来的位置读译文。</strong><br>
  在 Mac 上读论文、看文档、查一句话。按住空格，就能和原文对照。
</p>

<p align="center">
  <a href="README.en.md">English</a>　·　<a href="#开始使用">开始使用</a>　·　<a href="docs/providers.md">服务配置</a>　·　<a href="SECURITY.md">隐私与安全</a>　·　<a href="CONTRIBUTING.md">参与开发</a>
</p>

<p align="center"><kbd>macOS 15.2+</kbd>　<kbd>Apple Silicon</kbd>　<kbd>SwiftUI + AppKit</kbd>　<kbd>MIT</kbd></p>

![月球科普页的译图。插画保留在左侧，标题和译文回到右侧原有段落位置，工具栏悬浮在选区上方。](docs/images/overlay.jpg)

<details>
<summary>展开对照这张图的英文原文</summary>

![同一张月球科普页的原图](docs/images/original.jpg)

</details>

## 三种用法

| 想做什么 | 快捷键 | 操作 |
| :--- | :--- | :--- |
| 翻译屏幕上的一段话 | <kbd>⌃</kbd> <kbd>⇧</kbd> <kbd>S</kbd> | 拖动框选，松开后在原位置看译文。点击段落查看双语，按住空格看原图。 |
| 只提取图片文字 | 框选时按住 <kbd>⌥</kbd> 再松开鼠标 | 使用本机 Vision，可复制原文。点「翻译」才会使用所选服务。 |
| 翻译一句话 | <kbd>⌃</kbd> <kbd>⇧</kbd> <kbd>A</kbd> | 输入后按回车，译文从下方展开。Shift + 回车换行，图钉可置顶。 |

<p align="center">
  <img src="docs/images/answer.jpg" width="49%" alt="浅色输入窗与译文">
  <img src="docs/images/answer-dark.jpg" width="49%" alt="深色输入窗与译文">
</p>

## 开始使用

需要 Apple 芯片 Mac、macOS 15.2 或更新版本，以及带 macOS 26 或更新 SDK 的 Xcode 工具链。界面为简体中文。构建只使用 Apple 框架，无需安装第三方软件包。

```sh
git clone https://github.com/moimksa/GlideLingo.git
cd GlideLingo
./build.sh
open .build/GlideLingo.app
```

首次运行默认使用 **Apple 翻译**，无需 API Key。语言包未安装时，按系统提示下载。若语言组合不可用，可以在输入框左下角选择其他服务。关闭窗口后，应用会留在菜单栏。

首次截图时，在「系统设置 → 隐私与安全性 → 录屏与系统录音」允许 GlideLingo，按提示退出并重新打开。只用输入翻译、拖入图片或粘贴截图时，不需要录屏权限。

> 本仓库提供源码构建。默认是本机临时签名，重新编译后 macOS 可能要求重新授权。频繁更新时，可用本机已有的固定签名身份构建，见[开发说明](CONTRIBUTING.md)。

## 截图，或只取字

<p align="center">
  <img src="docs/images/selection.jpg" width="49%" alt="无边框框选，白色胶囊显示尺寸">
  <img src="docs/images/extract-selection.jpg" width="49%" alt="按住 Option 切换到只取字">
</p>

默认无边框，用轻微的明暗变化标出范围。设置里可预览黑、白、蓝、紫、绿、橙六种细边框，也可以调节窗口透明度。录屏权限只用于截取选区，应用不采集音频。

- **看原文**　按住空格临时切回原图，松开后继续阅读。点任一文字块可分别复制原文与译文。
- **带走结果**　在浮窗里按 ⌘C 复制当前视图的文字，⇧⌘C 按段落复制双语。更多菜单可复制或保存译图。
- **继续阅读**　点空白或按 Esc 收起。置顶的输入框会在截图时暂时隐藏，结束后恢复。

## 选择翻译方式

| 服务 | 适用场景 | 配置 |
| :--- | :--- | :--- |
| Apple 翻译 | 在设备上翻译常用语言 | 下载系统语言包 |
| Ollama | 在本机运行自己的语言模型 | 启动本地服务，选择已安装的模型 |
| DeepSeek | 长段文字、学术术语、可选云端 OCR | 使用自己的 API Key |
| OpenAI · Gemini · 通义千问 | 使用已有模型账号 | 为各服务分别配置密钥和模型 |
| 自定义 | 接入其他兼容服务 | 填写 Chat Completions 基础地址和模型 ID |

在「偏好与术语」里选择自然、学术或口语风格，按行添加 `attention = 注意力` 这样的术语。大模型翻译只附带命中的条目。系统翻译不使用提示词。详见[服务及模型配置](docs/providers.md)。

## 数据去哪了

**本机识别与联网翻译是两个独立步骤。** 常规截图先由 Vision 在本机识别。使用外部模型时，输入文字、识别出的文字和匹配的术语会发给你选定的服务。只有在 DeepSeek 下主动选择「云端重识别」并确认，才会上传选区图片或导入的整张图。

密钥和最近一条输入记录默认以明文保存在本机。可分别关闭「在本机保存所有服务的密钥」和「记住上次翻译与草稿」。请勿把配置文件贴到 Issue 里。[查看数据流和清除方法](SECURITY.md)

<details>
<summary><strong>快捷键速查</strong></summary>

| 操作 | 快捷键 |
| --- | --- |
| 打开输入框 / 截图翻译 | ⌃⇧A / ⌃⇧S |
| 翻译 / 换行 | ↩ / ⇧↩ |
| 开始或停止翻译 | ⌘↩ |
| 输入窗口置顶 | ⇧⌘P |
| 新翻译 / 关闭窗口 | ⌘N / ⌘W |
| 导入 / 粘贴图片 | ⌘O / ⌘V |
| 截图只取字 | 按住 ⌥ 松开鼠标 |
| 对照原图 / 收起浮窗 | 按住空格 / Esc |
| 浮窗复制文字 / 复制双语 | ⌘C / ⇧⌘C |
| 设置 / 退出 | ⌘, / ⌘Q |

</details>

<details>
<summary><strong>识别和排版的限制</strong></summary>

识别位置来自系统 OCR，译文按文字块排回原图。复杂表格、竖排文字、低清晰度图片和有纹理的背景可能出现漏字或遮盖。译文过长时字号会变小，可点段落读完整内容。每次输入最多 8,000 字。示例使用项目内绘制的月球页面与固定译文，用于演示界面和排版。

</details>

---

[MIT](LICENSE) · [开发与测试](CONTRIBUTING.md) · [反馈问题](https://github.com/moimksa/GlideLingo/issues/new/choose)
