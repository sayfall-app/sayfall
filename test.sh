#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
# The installer runs as a script, so nothing else would notice a broken one.
swiftc -module-cache-path "$PWD/.build/modules" -typecheck install.swift
swiftc -module-cache-path "$PWD/.build/modules" Sources/Localization.swift Sources/Corrections.swift Sources/Profiles.swift Sources/InstalledApps.swift Sources/Polish.swift Sources/Vocabulary.swift Tests/main.swift -o .build/test-text
.build/test-text
swiftc -module-cache-path "$PWD/.build/modules" Sources/Localization.swift Sources/RecordingGesture.swift Sources/HotKeys.swift Tests/Gestures/main.swift -o .build/test-gestures
.build/test-gestures
swiftc -module-cache-path "$PWD/.build/modules" Sources/Localization.swift Sources/Corrections.swift Sources/Capsule.swift Sources/Insertion.swift Sources/HUD.swift Tests/Capsule/main.swift -o .build/test-capsule
.build/test-capsule
swiftc -module-cache-path "$PWD/.build/modules" Sources/Localization.swift Sources/RecordingGesture.swift Sources/CaptureBuffer.swift Sources/AudioInput.swift Sources/Insertion.swift Sources/OtherSound.swift Tests/Reliability/main.swift -o .build/test-reliability
.build/test-reliability "$@"
# Production pipe and worker loop with a stub engine. No model or network needed.
mkdir -p .build/pipeline
clang++ -std=c++17 -ITests/Pipeline/stub Sources/QwenWorker.cpp -o .build/pipeline/StubWorker
swiftc -module-cache-path "$PWD/.build/modules" Sources/Localization.swift Sources/Models.swift Tests/Pipeline/main.swift -o .build/pipeline/test-pipeline
.build/pipeline/test-pipeline
swiftc -module-cache-path "$PWD/.build/modules" Sources/Localization.swift Sources/Models.swift Sources/ModelStore.swift Sources/ModelTrial.swift Tests/Models/main.swift -o .build/test-models
.build/test-models
# The focus probe is an internal tool and not part of the public copy.
if [[ -d Tests/Probe ]]; then
    swiftc -module-cache-path "$PWD/.build/modules" Sources/Localization.swift Sources/Insertion.swift Tools/FocusProbe/Probe.swift Tests/Probe/main.swift -o .build/test-probe
    .build/test-probe
fi
