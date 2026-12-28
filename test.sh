#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/pipeline .build/tests
modules="$PWD/.build/modules"
sources() { for name in "$@"; do printf 'Sources/%s.swift ' "$name"; done; }
build() { local out=$1; shift; swiftc -module-cache-path "$modules" "$@" -o "$out"; }

# The installer runs as a script, so nothing else would notice a broken one.
installer() { swiftc -module-cache-path "$modules" -typecheck install.swift; }
text() { build .build/test-text $(sources Localization Corrections Profiles InstalledApps Polish Vocabulary) Tests/main.swift; .build/test-text; }
learning() { build .build/test-learning $(sources Localization Corrections Vocabulary Insertion Learning EditWatcher) Tests/Learning/main.swift; .build/test-learning; }
gestures() { build .build/test-gestures $(sources Localization RecordingGesture HotKeys) Tests/Gestures/main.swift; .build/test-gestures; }
capsule() { build .build/test-capsule $(sources Localization Corrections Capsule Insertion HUD) Tests/Capsule/main.swift; .build/test-capsule; }
reliability() { build .build/test-reliability $(sources Localization RecordingGesture CaptureBuffer AudioInput Insertion OtherSound) Tests/Reliability/main.swift; .build/test-reliability "$@"; }
# Production pipe and worker loop with a stub engine. No model or network needed.
pipeline() {
    clang++ -std=c++17 -ITests/Pipeline/stub Sources/QwenWorker.cpp -o .build/pipeline/StubWorker
    build .build/pipeline/test-pipeline $(sources Localization Models) Tests/Pipeline/main.swift
    .build/pipeline/test-pipeline
}
models() { build .build/test-models $(sources Localization Models ModelStore ModelTrial) Tests/Models/main.swift; .build/test-models; }
notes() { build .build/test-notes $(sources Localization Notes NotesModel) Tests/Notes/main.swift; .build/test-notes; }
transcribe() { build .build/test-transcribe $(sources Localization Corrections Punctuation Transcript TranscriptStore AudioFile Models TranscribeModel AudioSender Online Summary) Tests/Transcribe/main.swift; .build/test-transcribe; }
# Keys, requests and summaries, with a stand-in service on this Mac and keys in memory.
online() { build .build/test-online $(sources Localization Corrections Punctuation Transcript TranscriptStore AudioFile Models TranscribeModel AudioSender Online OnlineDictation CaptureBuffer Summary SummaryModel) Tests/Online/main.swift; .build/test-online; }
# The focus probe is an internal tool and not part of the public copy.
probe() {
    [[ -d Tests/Probe ]] || return 0
    build .build/test-probe $(sources Localization Insertion) Tools/FocusProbe/Probe.swift Tests/Probe/main.swift
    .build/test-probe
}

# The groups do not depend on each other, so a few run at the same time. Some check times, so not all at once.
status=0
run() {
    local jobs=() name
    for name in "$@"; do (set -e; "$name" "${arguments[@]+"${arguments[@]}"}") > ".build/tests/$name.log" 2>&1 & jobs+=($!); done
    for name in "$@"; do
        wait "${jobs[0]}" || { status=1; echo "FAILED: $name"; }
        jobs=("${jobs[@]:1}")
        cat ".build/tests/$name.log"
    done
}
arguments=()
run installer text learning gestures
arguments=("$@")
run reliability
arguments=()
run capsule pipeline probe
run models notes transcribe online
exit $status
