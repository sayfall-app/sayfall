#!/bin/bash
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
./build-engines.sh
dir=$(mktemp -d .build/stage.XXXXXX)
app="$dir/Sayfall.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$PWD/.build/modules" -file-prefix-map "$PWD=." \
  @.build/engines/swift-flags.txt \
  Sources/*.swift -o "$app/Contents/MacOS/Sayfall"
cp Info.plist "$app/Contents/"
cp Assets/AppIcon.icns "$app/Contents/Resources/"
# The system asks for the microphone in its own language.
cp -R Assets/Localization/*.lproj "$app/Contents/Resources/"
cp .build/worker/QwenWorker .build/engines/PolishWorker "$app/Contents/MacOS/"
# Missing without the full Xcode, the system then compiles the Metal code at the first use.
for name in Qwen Engines; do
  library=".build/metal/$name/$name.metallib"
  [[ ! -f "$library" ]] || cp "$library" "$app/Contents/Resources/"
done
# The public copy has its license at the top, the private one keeps it in Public/.
license=LICENSE; [[ -f "$license" ]] || license=Public/LICENSE
cp "$license" "$app/Contents/Resources/LICENSE.txt"
cp .build/transcribe-src/LICENSE "$app/Contents/Resources/transcribe-LICENSE.txt"
cp .build/transcribe-src/ggml/LICENSE "$app/Contents/Resources/ggml-LICENSE.txt"
cp .build/whisper-src/LICENSE "$app/Contents/Resources/whisper-LICENSE.txt"
cp .build/llama-src/LICENSE "$app/Contents/Resources/llama-LICENSE.txt"
cp .build/transcribe-src/THIRD-PARTY-LICENSES.md "$app/Contents/Resources/"
# A fixed identity keeps the microphone and Accessibility permissions across updates.
# Without it (Tools/make-signing-identity.sh) every build looks like a new app to macOS.
# SAYFALL_SIGNING_NAME or an untracked .signing-name file selects another certificate.
name="${SAYFALL_SIGNING_NAME:-$(cat .signing-name 2>/dev/null || echo "Sayfall Local Signing")}"
identity=$(security find-identity -p codesigning | awk -v name="\"$name\"" 'index($0, name) { print $2; exit }')
for item in "$app/Contents/MacOS/QwenWorker" "$app/Contents/MacOS/PolishWorker" "$app"; do
  codesign --force --timestamp=none --sign "${identity:--}" "$item"
done
codesign --verify --deep --strict "$app"
if [[ -n "$identity" ]]; then
  codesign --verify -R="identifier \"com.sayfall.app\" and certificate leaf = H\"$identity\"" "$app"
  echo "Signed with the local identity"
else
  echo "Signed ad hoc, macOS will ask for the permissions again after an update"
fi
# The app must start on a Mac that has nothing but macOS 14 or later.
for binary in "$app"/Contents/MacOS/*; do
  if otool -L "$binary" | tail -n +2 | grep -vE '^[[:space:]]+(/usr/lib/|/System/Library/)'; then echo "Unexpected library in $binary"; exit 1; fi
  if grep -aq /opt/homebrew "$binary"; then echo "Homebrew path in $binary"; exit 1; fi
  # Paths of the Mac that built the app do not belong in a release.
  if grep -aqF "$HOME" "$binary"; then echo "Home folder path in $binary"; exit 1; fi
  [[ "$(vtool -show-build "$binary" | awk '$1 == "minos" { print $2 }')" == 14.0 ]] || { echo "Wrong system version in $binary"; exit 1; }
done
for library in "$app"/Contents/Resources/*.metallib; do
  [[ -e "$library" ]] || continue
  targets="$(strings -a "$library" | grep -oE 'apple-macosx[0-9.]+' | sort -u)"
  [[ "$targets" == apple-macosx14.0.0 ]] || { echo "Wrong system version in $library: $targets"; exit 1; }
  if grep -aqF "$HOME" "$library"; then echo "Home folder path in $library"; exit 1; fi
done
echo "$app" > .build/latest
echo "Built $app"
