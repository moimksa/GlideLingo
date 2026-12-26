<img src="docs/images/cover.png" width="100%" alt="GlideLingo · Translate right where you read.">

<p align="center">
  <strong>Read a translation in place, then hold Space to check the original.</strong><br>
  <a href="README.md">简体中文</a> · <a href="#build">Build</a> · <a href="docs/providers.md">Providers</a> · <a href="SECURITY.md">Privacy</a> · <a href="CONTRIBUTING.md">Contribute</a>
</p>

![A translated lunar field note with its layout intact](docs/images/overlay.jpg)

GlideLingo is a native macOS menu bar app for translating text, images and screen regions. The interface is currently in Simplified Chinese. The open-source build starts with Apple Translation. No account or API key is required for that mode.

## Build

Use an Apple silicon Mac running macOS 15.2 or later and an Apple toolchain with the macOS 26 SDK or newer. No third-party packages are needed.

```sh
git clone https://github.com/moimksa/GlideLingo.git
cd GlideLingo
./build.sh
open .build/GlideLingo.app
```

The build script uses ad hoc signing by default. After a rebuild macOS may ask for screen recording permission again. See [signing and tests](CONTRIBUTING.md). No prebuilt notarized application is included.

## Read, compare, copy

| Shortcut | What happens |
| --- | --- |
| Control + Shift + S | Draw a rectangle. The translation appears over the original paragraphs. |
| Hold Option when releasing the mouse | Extract text with Vision. Translation waits until you click 翻译. |
| Space / Esc | Hold to see the source image. Press Esc to dismiss. |
| Command + C / Shift + Command + C | Copy the visible text or both languages in paragraph order from the overlay. |
| Control + Shift + A | Open the text window. Return translates and Shift + Return adds a line. |
| Shift + Command + P | Pin the text window across Spaces. |
| Command + N / Command + , | Clear the latest draft or open Settings. |

<p align="center">
  <img src="docs/images/answer.jpg" width="49%" alt="Light text window">
  <img src="docs/images/answer-dark.jpg" width="49%" alt="Dark text window">
</p>

To capture screen regions, allow GlideLingo in **System Settings → Privacy & Security → Screen & System Audio Recording**. The app captures one image and does not record audio. You can also drop a file onto the editor or paste a screenshot without granting screen access.

## Providers and privacy

Use the menu beside **+** for Apple Translation, DeepSeek, OpenAI, Gemini, Qwen, local Ollama or a custom OpenAI-compatible Chat Completions endpoint. For Apple Translation, macOS may ask you to download a language pair. The app does not switch to another provider on failure.

Vision reads screenshots on your Mac. For remote translation the selected provider receives the text and matching glossary entries. The optional DeepSeek OCR action asks before uploading an image. A local Ollama endpoint can itself route requests to the cloud, so select an installed model for local inference.

Keys, preferences and the last draft are stored in plaintext under `~/Library/Application Support/GlideLingo/`. Disable key and draft persistence separately under **偏好与术语**. See the [privacy notes](SECURITY.md) before submitting issues.

The lunar page and translations shown here are fixtures created for the project. Complex layouts and textured backgrounds may produce imperfect overlays. Click a paragraph to read the full text.

[MIT License](LICENSE) · [Issues](https://github.com/moimksa/GlideLingo/issues)
