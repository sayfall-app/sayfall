<img src="Assets/icon.png" width="96" alt="Sayfall icon">

# Sayfall

**Type with your voice on your Mac.**

Sayfall is a free, open-source Mac menu bar app for voice typing. Speech recognition runs on your Mac, without an account, an API key or a cloud service. Once a model is downloaded, it works offline.

![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-blue) ![Apple silicon](https://img.shields.io/badge/Apple%20silicon-required-blue) [![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

**[Download for Mac](https://github.com/sayfall-app/sayfall/releases/latest)** · [简体中文](README.zh-CN.md)

![The floating window while recording, transcribing and pasting](Assets/floating-window.png)

## What it does

- **Types where you are.** Press ⌃⌥Space in any app, speak, press again. The text is pasted into the field you started in.
- **Quick to transcribe.** About 8 seconds of English becomes text about 0.3 seconds after you finish. This is the average with Qwen3-ASR and a synthetic voice, without polishing or pasting. The first use takes longer, and times vary with the Mac and the model.
- **Hold to talk.** Choose Smart in the shortcut settings to hold the key while you speak. You can also set another shortcut.
- **Learns your words.** Add names and technical terms that are often misheard to your own dictionary, one at a time or from a spreadsheet.
- **Fixes common slips.** Built-in rules correct technical terms, and Chinese homophones and punctuation.
- **Polishes text if you want.** An optional local model removes some filler words and repetitions. It is designed for Chinese. For other languages, we suggest leaving it off.
- **Adapts to each app.** Choose a different text mode for chat, code and writing.
- **Speaks your language.** The interface comes in English, 简体中文, 繁體中文, 日本語, Español, Français and Português (Brasil). The translations have not been reviewed by native speakers yet.

## Requirements

A Mac with Apple silicon, macOS 14 or later, and 0.6 to 2.7 GB for the models. So far it has been tested on macOS 15 and macOS 27.

## Quick start

### Open it for the first time

1. [Download](https://github.com/sayfall-app/sayfall/releases/latest) the zip whose name starts with `Sayfall-` and unzip it. Move the Sayfall app inside to Applications and open it. A guide with pictures is in the same folder.
2. Sayfall is not notarized by Apple, so macOS blocks a downloaded copy the first time. If you prefer, [build it yourself](#build-from-source).
   - **macOS 15 or later:** choose **Done** in the message, not Move to Trash. If you did, unzip the download again. Then open **System Settings → Privacy & Security** and choose **Open Anyway**.
   - **macOS 14:** Control-click the app and choose **Open**.
   - A message that Apple “could not verify” the app is free of malware is normal here. If macOS says the app “is damaged” or “contains malware”, stop and report it to us.
3. Choose your language and download the suggested model.
4. Allow the microphone. Allow Accessibility too if you want automatic paste. Without it, press ⌘V yourself.

### Dictate

1. Click a text field and press ⌃⌥Space.
2. Speak. The floating window shows the sound level and the time. Press Esc to cancel.
3. Press ⌃⌥Space again and stay in the text field until the text appears.
4. Read the text before you send it.

One recording can last up to two minutes. You can raise this to five in **Settings → Audio & Dictation**. The last 30 seconds show the time left. If the microphone is disconnected, Sayfall recognizes what it recorded until then and copies the text, so you can paste it with ⌘V.

To keep music out of the way, set **Other sound while recording** on the same page to Lower or Mute. It changes the system volume, so calls are affected too, and restores it when you finish. The default is No change.

With the microphone of a Bluetooth headset, wait about half a second after pressing the shortcut before you speak. Music pauses briefly while the headset changes its mode. If you chose Lower or Mute, it may also be heard for a moment at the start and end.

## Text modes

Every app starts with the default mode, Daily. You can change it for each app in **Settings → App Modes**.

| Mode | Good for | What it does |
| --- | --- | --- |
| Daily | Chat and everything else | Light corrections that keep your tone |
| AI Prompt | ChatGPT, Codex, Claude | Tidies opening fillers, steps and technical terms |
| Code | VS Code, Cursor, Xcode | Corrects only technical terms and your dictionary |
| Writing | Word, Notes, Obsidian | Removes opening fillers and completes Chinese punctuation |
| Raw | Terminals | Skips the dictionary and all corrections |

![Choosing a mode for each app](Assets/settings.png)

- Known terminal apps always get the raw text on one line. Sayfall never presses Return for you.
- A terminal built into an editor may not be recognized. Choose Raw there to be safe.
- A browser counts as one app, so all websites share one mode.
- Text polishing works only in Daily, AI Prompt and Writing. If the result fails a check, Sayfall keeps the text from before polishing. The check cannot catch every mistake.
- **Copy Other Version** in the menu brings back the original text if it was changed.

## Models

Sayfall suggests a speech model the first time you open it. You need only one.

| Model | Use | Download | License |
| --- | --- | ---: | --- |
| [Qwen3-ASR 0.6B](https://huggingface.co/handy-computer/Qwen3-ASR-0.6B-gguf) | Speech in Chinese and English | 850 MB | Apache 2.0 |
| [Whisper Large v3 Turbo](https://huggingface.co/ggerganov/whisper.cpp) | Speech in Japanese, Spanish, French, Portuguese and others | 574 MB | MIT |
| [Qwen3.5-2B](https://huggingface.co/unsloth/Qwen3.5-2B-GGUF) | Optional text polishing, designed for Chinese | 1.28 GB | Apache 2.0 |

You can also add your own speech model on the Models page: a Whisper `.bin` file or a `.gguf` file that [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) supports. Sayfall tries it with one spoken sentence first, then copies it. It cannot check where the file came from, so add only models you trust.

An interrupted download can be continued. Chinese speech is written in Simplified characters. The first dictation takes longer because the model has to load.

## If the text does not appear

- **Press ⌘V.** Some apps do not tell the system where their text field is. Sayfall may still try to paste there, and leaves the text on the clipboard.
- **You moved to another field.** Sayfall does not paste, so the text cannot land in the wrong place. It copies the text instead. Click the right field and press ⌘V.
- **Still nothing?** Choose **Copy Last Result** from the menu. You also need this if you copied something else after you stopped recording, or if recognition was incomplete.

Recognition makes mistakes. Check names, numbers and technical terms before you send a message or run a command.

## Privacy

- **Audio** stays in memory and is never written to disk.
- **Text** is not kept as a history. Only the last result stays in memory, until you quit.
- **Network.** Sayfall goes online only when you download a model, from huggingface.co or modelscope.cn. If one fails, it tries another. ModelScope comes first when the region of your Mac is mainland China. Each downloaded file is checked against a fixed SHA-256. It does not check for updates.
- **Clipboard.** After pasting into a text field it recognizes, Sayfall restores what was on the clipboard. Otherwise the new text stays there and replaces it. If you copy something else after you stop recording, Sayfall leaves that alone. Clipboard managers may record the text.
- **Password fields.** Dictation does not start when Sayfall recognizes one.
- **Settings and your dictionary** are stored as plain text in `~/Library/Application Support/Sayfall/input.json`. Do not put passwords in the dictionary.

## Build from source

You need Xcode's command line tools, git, and either CMake with Ninja or [uv](https://docs.astral.sh/uv/). The first build downloads pinned sources of the engines from GitHub. With the full Xcode, the GPU code is compiled during the build. Without it, macOS compiles that code the first time you dictate, which can take 15 seconds or more.

Run this once before the first build. It creates a signing certificate in your login keychain, so macOS keeps the permissions when you update. Without it, you have to allow them again after every build.

```sh
Tools/make-signing-identity.sh
```

Then test, build and install:

```sh
./test.sh        # no model or microphone needed
./build.sh       # the path of the app is written to .build/latest
swift install.swift
open /Applications/Sayfall.app
```

If you already have the models, put them in `~/Models`, or name another folder with `defaults write com.sayfall.app sharedModels <folder>`. Sayfall only reads that folder. It expects these paths:

```text
ASR/Qwen3-ASR/Qwen3-ASR-0.6B-Q8_0.gguf
ASR/Whisper/ggml-large-v3-turbo-q5_0.bin
LLM/Qwen3.5-2B/Qwen3.5-2B-Q4_K_M.gguf
```

## Feedback

Found a bug? Open an issue in this repository with your Sayfall and macOS versions, your Mac's chip, the model and the steps to reproduce it. Remove private text and recordings first.

## License

Copyright (C) 2026 The Sayfall authors

Sayfall is free software under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`). You may use, change and share it, also commercially. If you distribute Sayfall or a changed version, you must pass on the same license and offer the matching source code. There is no warranty.

It includes whisper.cpp, llama.cpp, ggml and transcribe.cpp, all under the MIT License. See [third-party notices](THIRD_PARTY_NOTICES.md). The models are downloaded separately under their own licenses. Early drafts of the icon were made with an AI image generator.
