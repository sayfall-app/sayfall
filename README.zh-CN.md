<img src="Assets/icon.png" width="96" alt="Sayfall 图标">

# Sayfall

**在 Mac 上，用说话代替打字。**

Sayfall 是一款免费、开源的 Mac 应用，可以语音输入、说话记笔记，也能把录音转成文字。语音识别默认在你的 Mac 上完成，不需要账号，下载模型后断网也能用。

![macOS 14 或更高版本](https://img.shields.io/badge/macOS-14%2B-blue) ![需要 Apple 芯片](https://img.shields.io/badge/Apple%20silicon-required-blue) [![许可证：GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

**[下载 Mac 版](https://github.com/sayfall-app/sayfall/releases/latest)** · [使用说明](https://sayfall.com/zh-hans/guide/) · [English](README.md)

![录音、识别和粘贴时的浮窗](Assets/floating-window.png)

## 功能

- **在哪里都能说。** 按 ⌃⌥空格 开始说话，再按一次结束，文字粘贴到开始时的输入框。
- **转录录音。** 拖入音频或视频，得到带时间的文字。
- **说话记笔记。** 按 ⌃⌥N 说一句，存进当天的 Markdown 文件。
- **记住你的用词。** 把常听错的人名和术语加入词库，以后自动写对。
- **适应不同应用。** 聊天、编程、写作可以用不同的文字模式。
- **可选第三方模型。** 填自己的 API Key，用 OpenAI 或 DeepSeek 识别，也可以给转录生成 AI 总结。

![带时间的转录文字](Assets/transcripts-zh.png)

## 安装

需要 Apple 芯片的 Mac，macOS 14 或更高版本。

1. [下载](https://github.com/sayfall-app/sayfall/releases/latest)名称以 `Sayfall-` 开头的 zip，解压后把 Sayfall 移到“应用程序”文件夹。
2. 打开它。Sayfall 没有经过苹果公证，第一次会被系统拦下。点“**完成**”，再到“**系统设置 → 隐私与安全性**”点“**仍要打开**”。macOS 14 请按住 Control 点击应用，选“**打开**”。[遇到问题](https://sayfall.com/zh-hans/guide/#安装和首次打开)
3. 下载推荐的模型，允许使用麦克风。需要自动粘贴时，再允许“辅助功能”。

然后点一下输入框，按 ⌃⌥空格 开始说话。文字没有出现时先按 ⌘V，或查看[使用说明](https://sayfall.com/zh-hans/guide/#文字没有出现怎么办)。

## 隐私

- 默认在你的 Mac 上识别，听写的录音不写入磁盘。
- 只在下载模型，或你设置了第三方模型时联网。使用第三方模型时，录音或转录文字会发给该服务，并由它向你的账号收费。
- 笔记、转录、API Key 和词库保存在你的 Mac 上，没有加密。

[隐私细节](https://sayfall.com/zh-hans/guide/#隐私细节)

## 其他

- [从源码编译](BUILDING.zh-CN.md)
- 遇到问题请提交 Issue，写明 Sayfall 和 macOS 的版本、Mac 芯片和重现步骤。提交前请去掉私人文字和录音。
- 发现安全问题，请看[安全说明](SECURITY.md#安全问题)。

## 许可证

Copyright (C) 2026 The Sayfall authors。仅按 [GNU 通用公共许可证第 3 版](LICENSE)（`GPL-3.0-only`）授权，不提供任何担保。

应用包含 whisper.cpp、llama.cpp、ggml 和 transcribe.cpp，它们都使用 MIT 许可证，详见[第三方声明](THIRD_PARTY_NOTICES.md)。模型需另行下载，适用各自的许可证。图标的早期草稿由 AI 图像工具生成。
