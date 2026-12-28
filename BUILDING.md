# Build from source

[README](README.md) · [简体中文](BUILDING.zh-CN.md)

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
