<p align="center">
  <img src="docs/images/cover.png" width="100%" alt="GlideLingo，适用于 macOS 的开源截图与文本翻译工具">
</p>

**GlideLingo 是一款开源的 macOS 翻译工具，支持截图翻译和文本翻译。** 遇到扫描文档或图片中无法选中的文字，可以直接框选屏幕上的相应区域。撰写邮件或查阅短句时，也可以在独立窗口中输入或粘贴原文。

GlideLingo 会识别截图中每段文字的位置，把译文放回原处。下图是一篇关于月球的英文科普文章。翻译后，标题和正文变成了中文，读者仍然可以对照左侧的插图阅读。

![截图翻译示例，译文保留了标题、段落和插图的相对位置](docs/images/overlay.jpg)

<details>
<summary>对照英文原图</summary>

![月球科普文章的英文原图](docs/images/original.jpg)

示例页面由项目代码绘制，使用固定译文展示排版效果。

</details>

<p align="center">
  <a href="README.en.md">English</a>　·　<a href="#开始使用">开始使用</a>　·　<a href="#自定义快捷键">自定义快捷键</a>　·　<a href="docs/providers.md">翻译服务</a>　·　<a href="SECURITY.md">隐私与安全</a>　·　<a href="CONTRIBUTING.md">参与开发</a>
</p>

## 开始使用

目前提供源码，需要在搭载 Apple 芯片的 Mac 上编译。系统版本须为 macOS 15.2 或更高，Xcode 工具链需包含 macOS 26 或更新版本的 SDK。项目只使用 Apple 提供的框架，无需安装第三方依赖。

在终端中依次执行以下命令。

```sh
git clone https://github.com/moimksa/GlideLingo.git
cd GlideLingo
./build.sh
open .build/GlideLingo.app
```

应用界面为简体中文。首次启动默认使用 **Apple 翻译**，无需填写 API Key。系统可能会提示下载语言包。关闭输入窗口后，GlideLingo 仍在菜单栏运行。

首次使用截图功能时，请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中允许 GlideLingo 截取屏幕，并按提示重新打开应用。输入文字、拖入图片或粘贴已有截图均无需录屏权限。

> 构建脚本默认使用临时签名，重新编译后 macOS 可能要求重新授权。经常从源码更新时，建议使用[固定签名身份](CONTRIBUTING.md#签名与权限)。

## 截图翻译

按 <kbd>Control</kbd> + <kbd>Shift</kbd> + <kbd>S</kbd>，拖动鼠标选取需要翻译的区域，松开后即可在原处阅读译文。按住空格键可以查看原图，松开后恢复译文。单击某一段可查看完整的双语内容，分别复制原文或译文。

使用 DeepSeek 翻译截图时，译文会陆续出现在原文的位置。等全部段落返回并核对编号后，即可复制译文或保存译图。若等待时间较长，可以在浮窗的「更多操作 → 本次耗时」中[查看各步骤用时](docs/providers.md#截图翻译耗时)。

**如果只需要提取文字**，在松开鼠标前按住 <kbd>Option</kbd>。例如，从扫描版 PDF 中摘录一段引文时，可以直接复制识别结果。只有点击「翻译」后，应用才会将这段文字交给所选服务。

<p align="center">
  <img src="docs/images/selection.jpg" width="49%" alt="截图翻译时，选区上方显示尺寸">
  <img src="docs/images/extract-selection.jpg" width="49%" alt="按住 Option 后，选区上方显示「只取字」">
</p>

截图默认不显示边框，选区外的画面会略微变暗。「设置 → 外观」提供黑、白、蓝、紫、绿、橙六种边框颜色，也可以在此调节窗口透明度。

<details>
<summary>复制、保存与排版限制</summary>

翻译完成后，按 ⌘C 复制当前显示的文字，按 ⇧⌘C 逐段复制原文和译文。要保留插图和排版，可在「更多操作」菜单中选择「复制译图」或「保存译图」。单击空白处或按 Esc 收起浮窗。

译文的排版取决于文字识别结果。复杂表格、竖排文字或模糊的图片容易出现漏字，带纹理的背景也可能被部分遮盖。译文较长时，应用会缩小字号，单击段落即可查看全文。

</details>

## 文本翻译

按 <kbd>Control</kbd> + <kbd>Shift</kbd> + <kbd>A</kbd> 打开输入窗口，输入或粘贴原文后按回车，译文会显示在下方。按 Shift + 回车可以换行。每次最多翻译 8,000 字。

<p align="center">
  <img src="docs/images/answer.jpg" width="49%" alt="浅色模式下的输入窗口，原文和译文上下排列">
  <img src="docs/images/answer-dark.jpg" width="49%" alt="深色模式下的输入窗口">
</p>

撰写邮件时，可以点击图钉将输入窗口置顶，切换到邮件应用后仍能看到译文。截图时，置顶窗口会暂时隐藏，结束后自动恢复。默认情况下，重新打开输入窗口会保留上一次的原文和译文。

## 自定义快捷键

在「设置 → 快捷键」中，单击操作名称右侧的按键，按下新的组合键，再点「保存」。**截图取字**默认没有独立快捷键，经常摘录图片文字时可以为它单独设置一个。

录制时按 Esc 可取消本次修改。点击按键旁的 × 可以停用该快捷键，对应操作仍可从菜单栏启动。如果新组合已被占用，原有设置会保留。要恢复初始设置，请点「恢复默认」并保存。

<details>
<summary>快捷键设置与窗口内操作</summary>

<p align="center">
  <img src="docs/images/shortcuts.jpg" width="460" alt="快捷键设置页，上方可录制三个全局快捷键，下方列出窗口内的常用操作">
</p>

⌃ 表示 Control，⌥ 表示 Option，⇧ 表示 Shift，⌘ 表示 Command。

| 操作 | 窗口内快捷键 |
| --- | --- |
| 翻译 / 换行 | ↩ / ⇧↩ |
| 开始或停止翻译 | ⌘↩ |
| 输入窗口置顶 | ⇧⌘P |
| 新翻译 / 关闭窗口 | ⌘N / ⌘W |
| 导入 / 粘贴图片 | ⌘O / ⌘V |
| 对照原图 / 收起浮窗 | 按住空格 / Esc |
| 复制当前文字 / 复制双语 | ⌘C / ⇧⌘C |
| 打开设置 / 退出应用 | ⌘, / ⌘Q |

</details>

## 翻译服务与隐私

在输入框左下角切换翻译服务。若希望文字留在本机，可以使用 Apple 翻译，或通过 Ollama 运行已下载的本地模型。应用也支持 DeepSeek、OpenAI、Gemini、通义千问，以及兼容 OpenAI 接口的其他模型服务。

例如，翻译机器学习论文时，可以在「偏好与术语」中选择「学术」，并在术语表中添加 `attention = 注意力`。应用只会将原文中出现的术语附在模型请求中。Apple 翻译不使用术语表或风格提示。[查看服务配置与模型选择](docs/providers.md)

截图默认由 Apple Vision 在本机识别，应用不采集音频。使用云端翻译时，所选服务会收到原文和匹配的术语。**默认情况下，应用不会上传图片。** 只有选择 DeepSeek 的「云端重识别」并确认后，应用才会上传截图选区或整张导入的图片。

API Key 和最近一次翻译默认以明文保存在本机。两项保存设置可在「偏好与术语」中分别关闭。[查看存储位置和清除方法](SECURITY.md)

---

[MIT 许可](LICENSE) · [开发与测试](CONTRIBUTING.md) · [反馈问题](https://github.com/moimksa/GlideLingo/issues/new/choose)
