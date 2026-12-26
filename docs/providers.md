# 翻译服务

GlideLingo 可以使用 macOS 自带的翻译功能，也可以将文字交给指定的模型翻译。选择服务时，首先需要考虑原文能否发送到外部服务器。如果材料需要留在本机，可以使用 Apple 翻译，或通过 Ollama 运行已安装的本地模型。

[返回首页](../README.md) · [数据与隐私](../SECURITY.md)

## 选择与配置

在输入窗口左下角选择服务。切换服务后，上一次的原文不会自动发送。按回车才会使用新服务重新翻译。

需要配置模型时，按 ⌘, 打开「设置 → 翻译服务」。以 DeepSeek 为例，选择 DeepSeek，填写自己的 API Key，保留默认模型即可。点击「测试连接」会向服务商发送示例单词 `Hello`，可能产生少量费用。确认后点击「保存」。密钥只需在应用内填写，无需写入源码或终端命令。

| 服务 | 默认模型 | 配置说明 |
| --- | --- | --- |
| [Apple 翻译](https://developer.apple.com/documentation/translation/) | 系统语言包 | 首次使用可能需要下载语言包。可用的语言组合由 macOS 决定。 |
| [DeepSeek](https://api-docs.deepseek.com/zh-cn/) | `deepseek-flash` | 应用默认关闭思考模式。仅此服务提供[云端重识别](https://api-docs.deepseek.com/zh-cn/guides/ocr/)。 |
| [OpenAI](https://developers.openai.com/api/docs/models/gpt-4.1-mini) | `gpt-4.1-mini` | 使用 Chat Completions 接口，账户需有相应的 API 访问权限。 |
| [Gemini](https://ai.google.dev/gemini-api/docs/openai) | `gemini-3.5-flash-lite` | 使用 Google 提供的 OpenAI 兼容接口。 |
| [通义千问](https://help.aliyun.com/zh/model-studio/compatibility-of-openai-with-dashscope) | `qwen-plus` | 默认连接百炼北京地域。其他地域需在「自定义」中填写相应的地址和密钥。 |
| [Ollama](https://docs.ollama.com/api/openai-chat-completions) | `qwen2.5:7b` | 先启动 Ollama，再填写本机已有的模型名。应用连接 `http://127.0.0.1:11434/v1`。 |
| 自定义 | 自行填写 | 适用于兼容 OpenAI Chat Completions 的服务。 |

默认模型可以更换。可用模型、调用额度和费用由服务商决定。如果使用 Ollama 处理不能外发的材料，还需确认所选模型实际在本机运行。

## 截图翻译耗时

完成截图翻译后，在浮窗中打开「更多操作 → 本次耗时」。如果「文字识别」用时较长，可以缩小选区，避开与正文无关的区域。默认的文字识别在本机完成。

使用 DeepSeek 时，「翻译总耗时」从发出翻译请求算起，直到收到并核对全部段落。「其中等待首次响应」是这段时间的一部分，包含网络传输和服务端处理的时间。单凭这一项无法判断网络是否有问题。如果首个片段很快返回，后续等待较长，通常与需要生成的译文长度有关。

GlideLingo 通过 DeepSeek 的[流式接口](https://api-docs.deepseek.com/zh-cn/api/create-chat-completion/)接收截图译文。文字较多、需要分批翻译时，最多同时处理两批。超过 800 万像素的图片会在翻译完成后一次显示，以减少内存占用。重新翻译时，浮窗会保留上一次完整的译图，直到新译文通过检查。

## 自定义接口

选择「自定义」，填写服务的基础地址和模型 ID。如果服务需要身份验证，请将 API Key 填入「密钥」栏。各服务的密钥独立保存。更改自定义地址时，应用会清空密钥输入框，避免将原有密钥发给其他服务。

基础地址应包含服务要求的版本路径。例如，填写 `https://example.org/v1` 后，应用会自动补上 `/chat/completions`。也可以直接填写包含该路径的完整地址。

仅本机地址 `localhost`、`127.0.0.1` 和 `::1` 可以使用 HTTP。其他地址须使用 HTTPS。请填写可信服务的最终地址，应用不会跟随重定向，也不接受带有用户名、密码或查询参数的地址。请勿将密钥填入地址、模型名或术语表。

服务需接受 OpenAI 格式的 `messages` 数组，并以非流式响应返回 `choices` 列表。截图翻译还要求模型在返回的 JSON 对象中保留原有段落编号。编号缺失或不一致时，应用会停止排版并提示重试，以免将译文放在错误的位置。

## 专业术语

在「设置 → 偏好与术语」中选择译文风格。术语表每行填写一组词，等号左侧为原文，右侧为建议译法。

```text
attention = 注意力
context window = 上下文窗口
light curve = 光变曲线
```

应用会在原文中查找等号左侧的字符串，匹配时忽略大小写。每次请求最多附带 40 条匹配结果，两侧各限 100 个字符。模型可以根据上下文调整译法。

Apple 翻译、截图取字和连接测试均不使用术语表。
