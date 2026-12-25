#!/bin/bash
# Builds the recognition and polishing engines from pinned sources. Nothing links to Homebrew.
# The first run needs the network for the sources. Later runs work offline.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
fetch() {
    local dir=".build/$1" url="$2" rev="$3"
    if [[ ! -d "$dir" ]]; then
        git init -q "$dir"
        git -C "$dir" fetch -q --depth=1 "$url" "$rev"
        git -C "$dir" checkout -q --detach FETCH_HEAD
    fi
    test "$(git -C "$dir" rev-parse HEAD)" = "$rev"
}
fetch transcribe-src https://github.com/handy-computer/transcribe.cpp.git fcdf11ce393741db1bf7a84c9d3b6d74c6684866 & jobs=($!)
fetch whisper-src https://github.com/ggml-org/whisper.cpp.git 96ec4d9823e9d0211944172da35f9f29134af990 & jobs+=($!) # v1.9.6
fetch llama-src https://github.com/ggml-org/llama.cpp.git 171527522610996f5f0acf12334e185156ca8f44 & jobs+=($!) # v1.1.0
for job in "${jobs[@]}"; do wait "$job"; done
# Both copies of ggml load a library that is compiled here. An outdated patch is replaced.
patch="$PWD/Engines/metallib.patch"
for source in transcribe-src llama-src; do
    git -C ".build/$source" apply --reverse --check "$patch" 2>/dev/null && continue
    git -C ".build/$source" checkout -q -- ggml/src/ggml-metal/ggml-metal-device.m
    git -C ".build/$source" apply "$patch"
done

export PATH="$PWD/.build/build-tools/bin:$PATH"
if ! command -v cmake >/dev/null || ! command -v ninja >/dev/null; then
    uv venv --python /usr/bin/python3 .build/build-tools
    uv pip install --python .build/build-tools/bin/python cmake==3.31.10 ninja==1.13.2
fi
flags=(-G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_OSX_ARCHITECTURES=arm64)
# Assertions print source paths. Keep them relative to this folder.
for language in C CXX OBJC OBJCXX ASM; do flags+=("-DCMAKE_${language}_FLAGS=-ffile-prefix-map=$PWD=."); done
cmake -S . -B .build/worker "${flags[@]}"
cmake --build .build/worker --target QwenWorker -j 5
cmake -S Engines -B .build/engines "${flags[@]}"
cmake --build .build/engines --target PolishWorker whisper -j 5

# Compiling the Metal code takes the system 15 seconds or more per process at the first use, so do it here.
# The compiler comes with Xcode, not with the command line tools. Without it the app still works.
metallib() { # name, source folder
    local source="$PWD/.build/$2/ggml/src" out="$PWD/.build/metal/$1" key
    key="$(git -C ".build/$2" rev-parse HEAD) $(xcrun metal --version | head -1) $(shasum < build-engines.sh)"
    [[ -f "$out/$1.metallib" && "$(cat "$out/key" 2>/dev/null)" == "$key" ]] && return
    rm -rf "$out"; mkdir -p "$out"
    # fa_common and fa_vec_common are only included by the others. Every Mac with Apple silicon has BF16.
    find "$source/ggml-metal/kernels" -name '*.metal' ! -name fa_common.metal ! -name fa_vec_common.metal -print0 |
        (cd "$out" && xargs -0 -n 1 -P 5 xcrun metal -O3 -DGGML_METAL_HAS_BF16 -mmacosx-version-min=14.0 \
            -I "$source" -I "$source/ggml-metal" -I "$source/ggml-metal/kernels" -c)
    xcrun metallib "$out"/*.air -o "$out/$1.metallib"
    echo "$key" > "$out/key"
}
if xcrun metal --version >/dev/null 2>&1; then
    metallib Qwen transcribe-src
    metallib Engines llama-src
else
    rm -rf .build/metal
    echo "No Metal compiler (it needs the full Xcode). The first dictation will take longer."
fi

# Compiler arguments for every target that contains Sources/Speech.swift.
{
    echo "-import-objc-header .build/whisper-src/include/whisper.h -I .build/llama-src/ggml/include"
    find .build/engines -name '*.a' ! -name 'libllama*' | sort
    echo "-lc++ -framework Accelerate -framework Foundation -framework Metal -framework MetalKit"
} > .build/engines/swift-flags.txt
