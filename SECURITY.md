# Security

[简体中文](#安全问题)

## Supported versions

Only the latest release gets security fixes. Please update before you report a problem.

## Report a vulnerability

Please do not open a public issue. Use [private vulnerability reporting](https://github.com/sayfall-app/sayfall/security/advisories/new) instead. Only the maintainers can read your report.

Please include:

- your Sayfall and macOS versions, and where you downloaded Sayfall
- the steps to reproduce the problem
- what could happen because of it

Remove private text, recordings and passwords first.

Sayfall is a small project, so an answer may take some time. We will tell you when the problem is fixed. Please keep the details private until then.

## What counts

For example:

- Sayfall records when it should not, or saves a recording, or sends one although you did not choose an online model.
- Text is pasted into the wrong app, or Sayfall presses Return.
- Dictation starts in a password field that macOS marks as one.
- A changed model file from the built-in downloads passes the check.
- A file or a text can make Sayfall run code.

## Known limits

These are described in the [user guide](https://sayfall.com/guide/) and are not vulnerabilities:

- Sayfall is not notarized by Apple.
- Clipboard managers may record text that passes through the clipboard.
- Settings, the dictionary, API keys, notes and transcripts are stored without encryption.
- With an online model, recordings or transcripts are sent to the service you chose.
- Sayfall cannot check the source of speech models you add yourself.

For everything else, such as wrong words or a crash, please open a normal issue.

---

# 安全问题

## 支持的版本

只有最新版会修复安全问题。报告前请先更新。

## 报告漏洞

请不要公开提交 Issue，改用[私密漏洞报告](https://github.com/sayfall-app/sayfall/security/advisories/new)。只有维护者能看到你的报告。

请写明：

- Sayfall 和 macOS 的版本，以及从哪里下载的 Sayfall
- 重现步骤
- 可能造成的后果

提交前请去掉私人文字、录音和密码。

Sayfall 是一个小项目，回复可能需要一些时间。问题修复后我们会告诉你，在那之前请不要公开细节。

## 哪些算安全问题

例如：

- Sayfall 在不该录音时录音，或者保存了录音，或者没有选第三方模型却上传了录音。
- 文字被粘贴到错误的应用，或者 Sayfall 自动按了回车。
- 在 macOS 已标明的密码框中开始了听写。
- 应用内下载的模型文件被改动过，却通过了校验。
- 某个文件或某段文字能让 Sayfall 执行代码。

## 已知限制

以下情况在[使用说明](https://sayfall.com/zh-hans/guide/)中有说明，不算漏洞：

- Sayfall 没有经过苹果公证。
- 剪贴板管理工具可能会记录经过剪贴板的文字。
- 设置、词库、API Key、笔记和转录保存时没有加密。
- 使用第三方模型时，录音或转录文字会发给你选的服务。
- Sayfall 无法确认你自己添加的识别模型来自哪里。

其他问题，例如识别错误或应用崩溃，请正常提交 Issue。
