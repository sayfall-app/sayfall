<img src="Assets/icon.png" width="96" alt="Sayfall icon">

# Sayfall

**Type with your voice on your Mac.**

Sayfall is a free, open-source Mac app for voice typing, spoken notes and transcribing recordings. Speech recognition runs on your Mac by default, without an account, and works offline once a model is downloaded.

![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-blue) ![Apple silicon](https://img.shields.io/badge/Apple%20silicon-required-blue) [![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

**[Download for Mac](https://github.com/sayfall-app/sayfall/releases/latest)** · [User guide](https://sayfall.com/guide/) · [简体中文](README.zh-CN.md)

![The floating window while recording, transcribing and pasting](Assets/floating-window.png)

## What it does

- **Voice typing in any app.** Press ⌃⌥Space, speak, press again. The text is pasted where you started.
- **Transcribes recordings.** Drop in audio or video files and get text with times.
- **Spoken notes.** Press ⌃⌥N to save a note in a Markdown file for the day.
- **Learns your words.** Add names and terms that are often misheard to your dictionary.
- **Adapts to each app.** Choose a text mode for chat, code or writing.
- **Online models if you want.** Use OpenAI or DeepSeek with your own API key, also for AI summaries of transcripts (in Simplified Chinese for now).

![A transcript with times](Assets/transcripts.png)

## Install

You need a Mac with Apple silicon and macOS 14 or later.

1. [Download](https://github.com/sayfall-app/sayfall/releases/latest) the zip whose name starts with `Sayfall-`, unzip it, and move Sayfall to Applications.
2. Open it. Sayfall is not notarized by Apple, so macOS blocks it the first time. Choose **Done**, then **System Settings → Privacy & Security → Open Anyway**. On macOS 14, Control-click the app and choose **Open**. [More help](https://sayfall.com/guide/#install-and-first-start)
3. Download the suggested model and allow the microphone. Allow Accessibility too if you want automatic paste.

Then click a text field, press ⌃⌥Space and speak. If no text appears, press ⌘V, or see [the guide](https://sayfall.com/guide/#if-the-text-does-not-appear).

## Privacy

- By default, recognition runs on your Mac. What you dictate is never recorded to disk.
- Sayfall goes online only to download models, or if you set up an online model. Your recordings or transcripts are then sent to that service, which charges your account.
- Notes, transcripts, API keys and your dictionary are stored on your Mac without encryption.

[Privacy in detail](https://sayfall.com/guide/#privacy-in-detail)

## More

- [Build from source](BUILDING.md)
- Found a bug? Open an issue with your Sayfall and macOS versions, your Mac’s chip and the steps to reproduce it. Remove private text and recordings first.
- Found a security problem? See [Security](SECURITY.md).

## License

Copyright (C) 2026 The Sayfall authors. [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`), without any warranty.

Sayfall includes whisper.cpp, llama.cpp, ggml and transcribe.cpp under the MIT License. See [third-party notices](THIRD_PARTY_NOTICES.md). Models are downloaded separately under their own licenses. Early drafts of the icon were made with an AI image generator.
