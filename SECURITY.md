# 数据与安全 · Privacy

GlideLingo 默认在 Mac 上识别截图中的文字。识别完成后，原文是否离开设备取决于所选的翻译服务。使用云端模型处理未公开的材料前，请确认材料允许外发，并查阅服务商的数据保留政策。

[中文首页](README.md) · [English overview](README.en.md)

## 哪些数据会离开设备

| 操作 | 数据处理方式 |
| --- | --- |
| 截图取字 | Apple Vision 在本机识别文字。点击「翻译」前，应用不会发起翻译请求。 |
| Apple 翻译 | macOS 在本机翻译文字，所需的语言包由系统管理。 |
| 其他翻译服务 | 应用将翻译指令、原文和匹配的术语发给所选服务。原文可能来自输入框，也可能来自图片。需要密钥时，应用通过请求头进行身份验证。 |
| DeepSeek 云端重识别 | 每次确认后才会上传图片。截图只上传选区，导入的图片则整张上传。识别完成后，应用再将识别出的文字提交给 DeepSeek 翻译。 |
| 截图备用 | 启用后，主服务超时、断线或繁忙时，应用会把失败批次的文字和匹配术语交给指定的备用模型。备用服务不会收到图片。Apple 翻译只在本机处理文字。 |
| 测试连接或测试备用 | 发送示例单词 `Hello`，不附带草稿或术语表。 |

备用翻译默认关闭。每批最多切换一次，两次请求可能分别计费。同一服务的不同模型共用该服务的密钥。不同服务分别保存密钥。即使接口地址指向本机，也需要确认服务本身是否会将请求转发到云端。

在截图浮窗中选择「本次用 Apple 翻译」会停止当前云端翻译，并将现有原文交给系统翻译。已经发出的请求无法撤回，服务商仍可能计费。应用只有在你选择「查看 DeepSeek 服务状态」时才会在浏览器打开官方状态页，链接不含截图内容或密钥。

主服务和备用服务可以分别选择「跟随系统代理」或「直连」。直连只跳过该项请求的系统代理，服务商可能看到当前网络的出口地址。VPN 仍可能接管流量。测试时沿用对应服务的设置，DeepSeek 云端重识别沿用主服务的设置。GlideLingo 不会更改 macOS 的网络设置。

## 屏幕与键盘

应用通过 ScreenCaptureKit 截取选定的矩形区域，不采集音频，也不保存截图历史。各步骤的耗时只在当前浮窗中显示，关闭后即丢弃。主动复制或导出的内容可能通过系统剪贴板同步或备份保存在其他位置。

应用使用 macOS 的全局快捷键注册机制。只有在设置页录制快捷键时，应用才会临时接收该窗口中的按键组合。录制结束或窗口失去焦点后，监听随即停止。保存的快捷键只包含键码和修饰键。

浮窗显示时，应用会按需接收窗口外的鼠标点击，以便在用户点击空白处时收起浮窗。应用不在后台轮询剪贴板，也没有集成使用统计服务。

## 本机存储

从公开源码构建的应用将配置和最近一次翻译保存在 `~/Library/Application Support/GlideLingo/`。目录权限为 `0700`，文件权限为 `0600`。这些文件未经加密，使用同一账户且有文件访问权限的程序仍可读取。

| 文件 | 保存内容 | 清除方法 |
| --- | --- | --- |
| `settings.json` | 模型、服务地址、偏好设置、术语表和可选的 API Key | 在「偏好与术语」中关闭「在本机保存所有服务的密钥」并保存。已输入的密钥可继续使用，直到退出应用。若只需移除一项，在对应服务的密钥栏点击垃圾桶并保存。 |
| `last-translation.json` | 最近一次输入的原文、译文和目标语言 | 按 ⌘N 清空当前记录。若不再保留后续草稿，在「偏好与术语」中关闭「记住上次翻译与草稿」并保存。 |

快捷键、窗口位置、外观和置顶状态由 macOS 的 `UserDefaults` 保存。

## 报告问题

请用虚构内容复现问题。公开 Issue 中请勿附上密钥、配置文件、用户目录、私人截图或完整日志。密钥一旦公开，请立即在服务商控制台撤销并重新生成。

涉及安全漏洞时，请通过维护者公布的私下联系方式报告，避免在公开 Issue 中披露漏洞细节。

## English

GlideLingo recognizes text on your Mac using Apple Vision. Cloud translation sends the text and matching glossary entries directly to the selected provider. Only DeepSeek’s optional OCR command uploads an image, and each upload requires confirmation. The app does not capture audio or keep screenshot history.

Screenshot backup is off by default. A timeout, interrupted connection or temporary service error can send the failed batch of recognized text and matching glossary entries to your chosen backup. The image stays out of the backup request. Models from the same provider share its API key. Each batch gets at most one backup request. Both requests may incur charges. Typed translations and OCR never trigger this fallback.

Primary and backup connections have independent proxy settings. Choosing **直连** bypasses your system proxy for that connection and may expose your network’s public IP address to the provider. A VPN may still route the traffic. Tests use the corresponding connection settings. Approved DeepSeek cloud OCR uses the primary connection.

Global shortcuts use macOS hotkey registration. The shortcut recorder listens in the settings window only while you assign a shortcut. It stores the key code and modifiers.

By default, the app stores API keys and the latest draft in plaintext. Other programs with access to those files can read them. You can disable key storage and draft history separately under **偏好与术语**. Use fictional examples in bug reports. If you publish a key by accident, revoke it with the provider and generate a replacement.
