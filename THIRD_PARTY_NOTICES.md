# Third-party notices

Sayfall itself is licensed under [GPL-3.0-only](LICENSE). The parts below keep their own licenses.

## Included in the app

| Component | Revision | Used for | License |
| --- | --- | --- | --- |
| [whisper.cpp](https://github.com/ggml-org/whisper.cpp) | `96ec4d9823e9` | Speech recognition with Whisper | MIT |
| [llama.cpp](https://github.com/ggml-org/llama.cpp), with ggml | `171527522610` | Text polishing | MIT |
| [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp), with its own ggml | `fcdf11ce3937` | Speech recognition with Qwen3-ASR and with `.gguf` models you add | MIT |
| [miniz](https://github.com/richgel999/miniz) | Part of transcribe.cpp | Compression | MIT |
| [Silero VAD](https://github.com/snakers4/silero-vad) | Part of transcribe.cpp | Splitting audio | MIT |

The full license texts are inside the app, in `Sayfall.app/Contents/Resources`. The sources are not in this repository. [build-engines.sh](build-engines.sh) downloads the exact revisions and applies [metallib.patch](Engines/metallib.patch) to both copies of ggml, so that they load Metal code compiled at build time.

## Downloaded separately

The models are not part of the app or of this repository. They are downloaded from huggingface.co or modelscope.cn when you ask for them. Both have the same files. The sources below are the original ones. On ModelScope, the two speech models are unchanged copies uploaded by other users, and Qwen3.5-2B comes from [Unsloth](https://modelscope.cn/models/unsloth/Qwen3.5-2B-GGUF). Every download is checked against a fixed SHA-256.

Speech models you add yourself come from you. Sayfall cannot check their source, and their own licenses apply.

| Model file | Source | License |
| --- | --- | --- |
| Qwen3-ASR 0.6B, Q8_0 | [handy-computer/Qwen3-ASR-0.6B-gguf](https://huggingface.co/handy-computer/Qwen3-ASR-0.6B-gguf) | Apache 2.0 |
| Whisper Large v3 Turbo, q5_0 | [ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp) | MIT |
| Qwen3.5-2B, Q4_K_M | [unsloth/Qwen3.5-2B-GGUF](https://huggingface.co/unsloth/Qwen3.5-2B-GGUF) | Apache 2.0 |
