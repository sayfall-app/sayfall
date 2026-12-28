#!/bin/bash
# Checks the production menu and settings and renders every page to .build/settings-*.png, .build/models-*.png .build/notes-*.png and .build/transcribe-*.png.
# Needs a desktop session. Uses the engines of the last build.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -f .build/engines/swift-flags.txt ]] || ./build-engines.sh
[[ "${1:-}" == --run ]] || swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$PWD/.build/modules" \
  @.build/engines/swift-flags.txt \
  $(ls Sources/*.swift | grep -v '/main.swift$') Tests/Settings/main.swift Tests/Settings/NotesPictures.swift Tests/Settings/TranscribePictures.swift -o .build/test-settings
# Settings pages, then first launch and downloads. Each in two halves of the languages, side by side.
jobs=()
for part in "" "--second" "--models" "--models --second" "--notes" "--notes --second" "--transcribe" "--transcribe --second"; do
  .build/test-settings $part & jobs+=($!)
done
status=0
for job in "${jobs[@]}"; do wait "$job" || status=1; done
exit $status
