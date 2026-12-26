# 翻译服务

[返回首页](../README.md) · [数据与隐私](../SECURITY.md)

在输入框左下角选择服务，按 ⌘, 进入「翻译服务」修改模型。切换服务不会自动重新发送上一条内容。点「测试连接」只会发送示例单词 Hello，可能产生少量费用。无需把密钥写进代码、终端或配置示例。

| 服务 | 默认模型或引擎 | 使用说明 |
| --- | --- | --- |
| [Apple 翻译](https://developer.apple.com/documentation/translation/) | 系统语言包 | 首次使用可能需要下载。语种与语言组合取决于 macOS。 |
| [DeepSeek](https://api-docs.deepseek.com/zh-cn/) | `deepseek-flash` | 关闭思考模式。只有这个预设提供[云端重识别](https://api-docs.deepseek.com/zh-cn/guides/ocr/)。 |
| [OpenAI](https://developers.openai.com/api/docs/models/gpt-4.1-mini) | `gpt-4.1-mini` | 使用 Chat Completions。需要有 API 访问权限。 |
| [Gemini](https://ai.google.dev/gemini-api/docs/openai) | `gemini-3.5-flash-lite` | 使用 Google 提供的 OpenAI 兼容接口。 |
| [通义千问](https://help.aliyun.com/zh/model-studio/compatibility-of-openai-with-dashscope) | `qwen-plus` | 预设使用百炼北京地域。其他地域请用自定义地址和对应地域的密钥。 |
| [Ollama](https://docs.ollama.com/api/openai-chat-completions) | `qwen2.5:7b` | 服务地址为 `http://127.0.0.1:11434/v1`。先启动服务，填入本机已有的模型名。 |
| 自定义 | 自行填写 | 提供 Base URL、模型 ID 和可选的 API Key。 |

预设模型可以修改。第三方服务的模型可用性、配额和价格以服务商为准。使用 Ollama 时，如果希望内容始终留在设备上，请确认服务实际使用本机模型。

## 自定义接口

输入包含版本号的基础地址，例如 `https://example.org/v1`，应用会补全 `/chat/completions`。已含该路径的地址可直接使用。自定义服务需接受 OpenAI 风格的 messages 数组，返回非流式的 choices 列表。截图翻译需要模型保持 JSON 段落编号。无法匹配时会停止排版并提示重试。

- 只接受 HTTPS。回环地址 localhost、127.0.0.1 和 ::1 可使用 HTTP。
- 不支持需要重定向的接口，也不接受在 URL 内嵌用户名、密码或查询参数。
- 自定义地址变更会清空该地址的待保存密钥。不同服务不复用同一个密钥。
- 不要把密钥填入地址、模型名或术语表。自定义地址请只用你信任的服务。

## 专业术语

在「偏好与术语」里选择风格，每行写一个等号分隔的词对。原文应放在等号左侧。

```text
attention = 注意力
context window = 上下文窗口
light curve = 光变曲线
```

大模型翻译按原文子串匹配，不区分大小写。每次请求最多附加 40 条匹配项，每侧上限 100 个字符。术语是翻译提示，模型可能根据上下文调整。Apple 翻译、纯取字和测试连接不会发送术语表。
