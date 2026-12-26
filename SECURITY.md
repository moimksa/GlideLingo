# 数据与安全 · Privacy

[中文首页](README.md) · [English overview](README.en.md)

## 哪些数据会离开设备

| 操作 | 发送的内容 |
| --- | --- |
| 框选只取字 | 仅运行 Apple Vision。点击「翻译」前不会发送翻译请求。 |
| Apple 翻译 | 由系统在本机处理文字，语言包由系统管理。 |
| 其他翻译服务 | 向你选择的接口发送翻译指令、输入文字或识别文字、匹配的术语。配置了密钥时通过请求头鉴权。 |
| DeepSeek 云端重识别 | 单次确认后发送当前选区图片或整张导入图片，再发送识别出的文字翻译。 |
| 测试连接 | 向所选模型发送 Hello，不附带术语或草稿。 |

应用没有自建中转服务、统计 SDK 或后台剪贴板轮询。使用外部服务前，请确认自己有权处理材料并了解服务商的数据保留政策。模型运行在本机与否取决于所选服务。应用不会在服务失败时自动换到另一个服务。

窗口显示时会在需要时监听外部鼠标点击，以便收起浮窗。截图使用 ScreenCaptureKit 截取单个矩形，应用没有音频采集逻辑。关闭截图后不会保存截图历史。主动复制、导出、系统剪贴板同步和用户备份可能在其他位置留存内容。

## 本机存储

公开构建使用 `~/Library/Application Support/GlideLingo/`，配置目录权限为 0700，数据文件为 0600。使用相同账户且能访问文件的程序仍可读取。配置与草稿没有加密。

- `settings.json` 保存模型、地址、偏好、术语及可选的密钥。关闭「在本机保存所有服务的密钥」并保存会移除磁盘配置中的密钥，已输入的密钥可用到本次进程退出。可在对应服务点垃圾桶单独移除密钥。
- `last-translation.json` 只保留最近一份输入内容、译文和语言。⌘N 清空记录。关闭「记住上次翻译与草稿」并保存会清理磁盘记录。
- 窗口、外观和置顶偏好保存在应用的 UserDefaults 中。

需要提交问题时，只使用虚构内容，不要附上上述文件、真实模型配置、用户目录、截图原件或完整日志。如果已公开密钥，请立即到服务商控制台撤销并重新创建。不要在公开 Issue 中发布漏洞细节，可通过仓库维护者公开提供的私下联系方式报告。

## English

Cloud providers receive your text and matching glossary entries. Screenshots are processed by Vision on-device unless you confirm DeepSeek OCR for that image. The app does not record audio or keep screenshot history. Secrets, preferences and the latest text draft are local plaintext files by default. Disable key storage and draft persistence in the second settings tab. A user with access to your account may read those files. Never attach real credentials or private data to bug reports.
