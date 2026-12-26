<img src="Assets/icon.png" width="96" alt="Sayfall 图标">

# Sayfall

**在 Mac 上，用说话代替打字。**

Sayfall 是一款免费、开源的 Mac 菜单栏语音输入工具。语音识别在你的 Mac 上完成，不需要账号和 API Key，也不使用云端服务。下载模型后，断网也能用。

![macOS 14 或更高版本](https://img.shields.io/badge/macOS-14%2B-blue) ![需要 Apple 芯片](https://img.shields.io/badge/Apple%20silicon-required-blue) [![许可证：GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

**[下载 Mac 版](https://github.com/sayfall-app/sayfall/releases/latest)** · [English](README.md)

![录音、识别和粘贴时的浮窗](Assets/floating-window.png)

## 功能

- **在哪里都能说。** 在任意应用里按 ⌃⌥空格 开始说话，再按一次结束，文字会粘贴到开始时的输入框。
- **转写很快。** 约 8 秒的中文，说完后约 0.6 秒就能得到润色好的文字。这是用 Qwen3-ASR 测试合成语音的平均值，不含粘贴。首次使用会慢一些，不同 Mac 和模型用时也会不同。
- **按住说话。** 在快捷键设置中选择“智能模式”，就能按住说话、松开识别。快捷键也可以更换。
- **自定义词库。** 把常听错的人名和术语加进去，识别后自动替换。可以从表格批量导入，也可以导出备份。
- **智能纠错。** 用内置规则修正技术词、同音词和中文标点。
- **智能润色（可选）。** 用本地模型去掉部分口头语和重复内容。它为中文设计，说其他语言时建议关闭。
- **应用模式。** 聊天、编程、写作可以分别使用不同的文字模式。
- **七种界面语言。** 简体中文、繁體中文、English、日本語、Español、Français 和 Português (Brasil)。译文尚未经过母语者校对。

## 系统要求

Apple 芯片的 Mac，macOS 14 或更高版本，模型占用 0.6 至 2.7 GB。目前在 macOS 15 和 macOS 27 上测试过。

## 快速开始

### 首次打开

1. [下载](https://github.com/sayfall-app/sayfall/releases/latest)名称以 `Sayfall-` 开头的 zip 并解压，把里面的 Sayfall 应用移到“应用程序”文件夹并打开。文件夹里还有一份图文说明。
2. Sayfall 没有经过苹果公证，下载后第一次打开会被系统拦下。也可以选择[自己编译](#从源码编译)。
   - **macOS 15 及以上：** 在提示里点“**完成**”，不要点“移到废纸篓”（点了就重新解压一份）。再打开“**系统设置 → 隐私与安全性**”，点“**仍要打开**”。
   - **macOS 14：** 按住 Control 点击应用，选“**打开**”。
   - 提示“无法验证”是否包含恶意软件是正常的。如果提示“已损坏”，或明确说它“包含恶意软件”，请停止安装并告诉我们。
3. 选择语言，下载推荐的模型。
4. 允许使用麦克风。需要自动粘贴时，再允许“辅助功能”。不允许也能用，说完后自己按 ⌘V。

### 开始听写

1. 点一下输入框，按 ⌃⌥空格。
2. 开始说话。浮窗会显示音量和时长，按 Esc 可以取消。
3. 再按一次 ⌃⌥空格，文字出现前请停在原输入框。
4. 核对文字后再发送。

单次录音最长 2 分钟，可以在“**设置 → 录音与识别**”中改为最长 5 分钟。最后 30 秒会显示剩余时间。麦克风中途断开时，Sayfall 会识别已录下的部分并复制文字，按 ⌘V 粘贴。

不想让音乐干扰录音时，可以在同一页把“**录音时其他声音**”改为降低或静音，结束后自动恢复。它调整的是系统音量，通话也会受影响。默认不改变。

用蓝牙耳机的麦克风录音时，按下快捷键后稍等约半秒再说话。耳机切换模式时，音乐会短暂中断。如果选了降低或静音，音乐在开始和结束时可能会短暂响一下。

## 文字模式

所有应用一开始都使用默认模式“日常”，可以在“**设置 → 应用模式**”中逐个更改。

| 模式 | 适合 | 处理方式 |
| --- | --- | --- |
| 日常 | 微信、飞书和其他应用 | 轻度纠错，保留语气 |
| AI 指令 | ChatGPT、Codex、Claude | 整理开头的语气词、步骤和技术词 |
| 编程 | VS Code、Cursor、Xcode | 只修正技术词和词库用语 |
| 写作 | Word、备忘录、Obsidian | 去掉开头的语气词，补全中文标点 |
| 原文 | 终端 | 跳过词库和所有纠错 |

![为每个应用选择模式](Assets/settings.png)

同一段文字在三种模式下的结果：

```text
原文      呃，帮我帮我打开 vs code，然后运行 npm run dev，注意不要删除 .env 文件，也不要提交到 git hub
编程      呃，帮我帮我打开 VS Code，然后运行 npm run dev，注意不要删除 .env 文件，也不要提交到 GitHub
AI 指令   帮我打开 VS Code，然后运行 npm run dev，注意不要删除 .env 文件，也不要提交到 GitHub
```

这是用文字输入测试的结果，不包含语音识别，也不代表每次都能改对。

- 已知的终端应用始终输入单行原文，Sayfall 不会替你按回车。
- 编辑器内置的终端可能识别不到，在那里使用时建议先手动选择“原文”模式。
- 浏览器算一个应用，所有网页共用一种模式。
- 智能润色只用于日常、AI 指令和写作。结果没通过检查时，会保留润色前的文字，但检查不能发现所有错误。
- 文字被改动后，可以从菜单的“**复制其他版本**”取回原文。

## 模型

首次打开时，Sayfall 会推荐一个语音识别模型，下载一个就能用。

| 模型 | 用途 | 下载大小 | 许可证 |
| --- | --- | ---: | --- |
| [Qwen3-ASR 0.6B](https://huggingface.co/handy-computer/Qwen3-ASR-0.6B-gguf) | 识别中文和英语 | 850 MB | Apache 2.0 |
| [Whisper Large v3 Turbo](https://huggingface.co/ggerganov/whisper.cpp) | 识别日语、西班牙语、法语、葡萄牙语等 | 574 MB | MIT |
| [Qwen3.5-2B](https://huggingface.co/unsloth/Qwen3.5-2B-GGUF) | 智能润色，可选，为中文设计 | 1.28 GB | Apache 2.0 |

也可以在“模型”页添加自己的识别模型：Whisper 的 `.bin` 文件，或 [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) 支持的 `.gguf` 文件。Sayfall 会先用一句语音试用，再复制文件。它无法确认文件来源，请只添加你信任的模型。

下载中断后可以继续。中文识别结果为简体。第一次听写要加载模型，会慢一些。

## 文字没有出现怎么办

- **先按 ⌘V。** 有些应用不告诉系统输入框在哪里，Sayfall 可能仍会尝试粘贴，并把文字留在剪贴板。
- **中途换了输入框。** 为避免贴错地方，Sayfall 不会粘贴，只复制文字。点到正确的位置，按 ⌘V 即可。
- **还是没有？** 从菜单选“**复制上次结果**”。停止录音后又复制了别的内容，或者识别不完整时，也需要这样取回。

识别难免出错。发送消息或执行命令前，请核对人名、数字和技术词。

## 隐私

- **录音**只在内存中处理，不写入磁盘。
- **文字**不保存历史，只在内存中保留最近一次结果，退出后清除。
- **网络**只在下载模型时使用，文件来自 huggingface.co 或魔搭 modelscope.cn，一个下载不了会自动换另一个。Mac 的地区设为中国大陆时先用魔搭。下载后会核对固定的 SHA-256。应用不检查更新。
- **剪贴板**在粘贴到能识别的输入框后会还原，其他情况下新文字会留在剪贴板，并替换原有内容。停止录音后你又复制了别的内容时，Sayfall 不会覆盖它。剪贴板管理工具可能会记录这段文字。
- **密码框**被识别出来时，不会开始听写。
- **设置和词库**以明文保存在 `~/Library/Application Support/Sayfall/input.json`，请不要把密码放进词库。

## 从源码编译

需要 Xcode 命令行工具、git，以及 CMake 和 Ninja（或 [uv](https://docs.astral.sh/uv/)）。首次编译会从 GitHub 下载固定版本的引擎源码。装有完整的 Xcode 时，显卡代码会一起编译好。否则由系统在第一次听写时编译，可能要多等 15 秒以上。

第一次编译前先运行一次下面的命令。它会在登录钥匙串中创建一张签名证书，更新后系统会保留授权。没有证书也能编译，但每次更新后都要重新授权。

```sh
Tools/make-signing-identity.sh
```

然后测试、编译和安装：

```sh
./test.sh        # 不需要模型和麦克风
./build.sh       # 应用路径写入 .build/latest
swift install.swift
open /Applications/Sayfall.app
```

已经有模型文件时，可以放在 `~/Models`，或用 `defaults write com.sayfall.app sharedModels <文件夹>` 指定其他位置。Sayfall 只读取这个文件夹，文件位置如下：

```text
ASR/Qwen3-ASR/Qwen3-ASR-0.6B-Q8_0.gguf
ASR/Whisper/ggml-large-v3-turbo-q5_0.bin
LLM/Qwen3.5-2B/Qwen3.5-2B-Q4_K_M.gguf
```

## 问题反馈

遇到问题时，请在本仓库提交 Issue，写明 Sayfall 和 macOS 的版本、Mac 芯片、使用的模型和重现步骤。提交前请去掉私人文字和录音。

## 许可证

Copyright (C) 2026 The Sayfall authors

Sayfall 是自由软件，仅按 [GNU 通用公共许可证第 3 版](LICENSE)（`GPL-3.0-only`）授权。你可以使用、修改和分享，也可以用于商业用途。分发 Sayfall 或修改版时，必须沿用同一许可证，并提供对应的源代码。软件不提供任何担保。以上是简要说明，以许可证英文原文为准。

应用包含 whisper.cpp、llama.cpp、ggml 和 transcribe.cpp，它们都使用 MIT 许可证，详见[第三方声明](THIRD_PARTY_NOTICES.md)。模型需另行下载，适用各自的许可证。图标的早期草稿由 AI 图像工具生成。
