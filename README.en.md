<img src="docs/images/cover.png" width="100%" alt="GlideLingo, an open-source macOS app for screenshot and text translation">

**GlideLingo is an open-source macOS app that translates text in screenshots or in a separate text window.** It can read text you can’t select, including passages in scanned documents.

When you’re reading an illustrated article, it helps to see each caption next to the figure it describes. GlideLingo places each translation over the corresponding part of the screenshot. In the example below, the title and paragraphs appear in Chinese, and the illustration stays in place.

![A translated article about the Moon with the original illustration on the left](docs/images/overlay.jpg)

<details>
<summary>Compare the English original</summary>

![The same article in English](docs/images/original.jpg)

The project draws this sample page and uses a fixed translation to demonstrate the layout.

</details>

<p align="center">
  <a href="README.md">简体中文</a> · <a href="#build">Build</a> · <a href="#custom-shortcuts">Custom shortcuts</a> · <a href="docs/providers.md">Providers</a> · <a href="SECURITY.md">Privacy</a> · <a href="CONTRIBUTING.md">Contribute</a>
</p>

## Build

GlideLingo is available as source code. You’ll need an Apple silicon Mac running macOS 15.2 or later and an Xcode toolchain that includes the macOS 26 SDK or newer. The app uses Apple frameworks and has no third-party dependencies.

```sh
git clone https://github.com/moimksa/GlideLingo.git
cd GlideLingo
./build.sh
open .build/GlideLingo.app
```

The interface is in Simplified Chinese. A fresh installation uses Apple Translation. It needs no account or API key, though macOS may prompt you to download a language pair. Closing the window leaves the app running in the menu bar.

To translate a region of your screen, allow GlideLingo under **System Settings → Privacy & Security → Screen & System Audio Recording**. Restart the app if prompted. Typing text, pasting a screenshot or dropping an image into the editor requires no screen recording permission.

The build script signs the app locally with an ad hoc signature. If macOS asks for permission again after you rebuild, see the [signing instructions](CONTRIBUTING.md#签名与权限). The repository does not include a notarized app.

## Screenshot translation

Press **Control + Shift + S** and drag over the passage. Release the mouse to translate. Hold Space to see the original and release it to return to the translation. Click a paragraph to read both versions or copy either one.

Each new screenshot starts in automatic mode, regardless of the language selected in the text editor. English passages are translated into Simplified Chinese and Chinese passages into English. A language you choose in the overlay applies only to that image. If an English passage appears untranslated, click **补译** to retry only the flagged passages. Your provider may charge for this request.

The overlay shows **本机识别中** while your Mac reads the image. If multilingual recognition stalls, GlideLingo switches to a faster local mode best suited to English. Once the overlay shows **等待 DeepSeek 响应**, you can copy the original while the translation arrives. Open **⋯ → 本次耗时** to check the timing of each step.

Under **设置 → 翻译服务**, choose a primary provider and an optional screenshot backup (**截图备用**). For example, DeepSeek can connect directly while Qwen uses your Mac’s proxy settings. You can also choose two models from the same provider. Each primary provider remembers its own backup and switch time.

Backup is off by default. Once enabled, the default wait is 3 seconds, adjustable from 1 to 60 seconds. DeepSeek streaming waits for the first translation. Other modes wait for the full batch. Only the failed batch goes to the backup, and both requests may incur charges. Open **⋯ → 本次耗时** to see when and why GlideLingo switched.

If DeepSeek is slow, choose **⋯ → 本次用 Apple 翻译** to use Apple Translation for this request. Your Mac may prompt you to download a language pack. Your default provider stays the same.

You can also click the stop button to keep the recognized text. **完整重试** sends that text again and waits for a complete response per batch. This can incur another charge. To use this mode for every DeepSeek screenshot, select **完整返回** under **设置 → 翻译服务 → 截图译文**.

To copy text from an image without translating it, hold **Option** as you release the mouse. Apple Vision reads the text on your Mac. The app only requests a translation if you click **翻译**.

In the overlay, press Command + C to copy the visible text or Shift + Command + C to copy both languages in paragraph order. Press Esc or click outside to dismiss the overlay.

Tables, vertical text and textured backgrounds can be difficult to reproduce. If a long translation appears too small, click the paragraph to read it in full.

## Text translation

Press **Control + Shift + A** to open the editor. Type or paste up to 8,000 characters and press Return. The translation appears below the original. Shift + Return inserts a line break.

<p align="center">
  <img src="docs/images/answer.jpg" width="49%" alt="Original text above its translation in light mode">
  <img src="docs/images/answer-dark.jpg" width="49%" alt="The same text in dark mode">
</p>

Shift + Command + P pins the window across Spaces. By default, GlideLingo remembers your last draft and translation. Command + N clears them and starts a new translation.

## Custom shortcuts

Open Settings with **Command + ,** and select **快捷键**. Click the key combination next to an action, press the new keys and click **保存** to save.

| Action | Label in Settings | Default |
| --- | --- | --- |
| Open the text window | 输入翻译 | Control + Shift + A |
| Translate a screen region | 截图翻译 | Control + Shift + S |
| Extract text only | 截图取字 | Unassigned |

Press Esc to cancel recording. Click × to remove a shortcut or **恢复默认** to restore the defaults, then save. If the new keys are unavailable, the previous bindings remain in effect. All three actions are also available from the menu bar.

## Providers and privacy

Use the menu beside **+** to switch providers. For on-device translation, choose Apple Translation or an installed local model in Ollama. An Ollama server can also route requests to the cloud. Other options include DeepSeek, OpenAI, Gemini, Qwen and custom services that support OpenAI’s Chat Completions format. If a request fails, GlideLingo leaves the selected provider unchanged.

Vision recognizes screenshots locally. A remote translation service receives the text and matching glossary entries. Only the optional DeepSeek OCR command uploads an image, and it asks for confirmation each time. GlideLingo records no audio.

The source build stores settings, API keys and the latest draft in plaintext under `~/Library/Application Support/GlideLingo/`. You can disable key storage and draft history separately under **偏好与术语**. Read the [privacy notes](SECURITY.md#english) before submitting an issue.

[MIT License](LICENSE) · [Issues](https://github.com/moimksa/GlideLingo/issues)
