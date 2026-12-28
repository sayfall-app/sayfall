# 从源码编译

[README](README.zh-CN.md) · [English](BUILDING.md)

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
