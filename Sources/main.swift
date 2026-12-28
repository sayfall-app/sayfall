import AppKit
import AVFoundation

if CommandLine.arguments.count == 2 && CommandLine.arguments[1] == "--test-polish" {
    let queue = DispatchQueue(label: "polish.test")
    let engine = PolishEngine(queue: queue)
    let profiles = Profiles()
    while let line = readLine() {
        let pair = line.split(separator: "\t", maxSplits: 1)
        guard pair.count == 2, let mode = InputMode(rawValue: String(pair[0])) else { exit(2) }
        let source = profiles.corrections.process(String(pair[1]), mode: mode)
        let start = ProcessInfo.processInfo.systemUptime
        let result = queue.sync { engine.polish(source, mode: mode, settings: profiles) }
        print(mode.rawValue, String(format: "%.3fs", ProcessInfo.processInfo.systemUptime - start),
              result.status.rawValue, result.text)
        fflush(stdout)
        if [.failed, .unavailable].contains(result.status) { exit(1) }
    }
    engine.unload()
    exit(0)
}

// Started by the app itself, never by the user.
if CommandLine.arguments.count == 2 && CommandLine.arguments[1] == SoundGuard.argument {
    SoundGuard.serve(SystemSound(), save: SoundKeeper.store(.standard))
}
if CommandLine.arguments.count == 4 && CommandLine.arguments[1] == ModelTrial.argument {
    ModelTrial.serve(CommandLine.arguments[2], CommandLine.arguments[3])
}

if CommandLine.arguments.count >= 4 && CommandLine.arguments[1] == "--test" {
    precondition(singleLine("  echo\r\nhello\tworld\u{1B}\u{2028}") == "echo hello world")
    let recognizer = Recognizer()
    do {
        _ = try recognizer.transcribe(Array(repeating: 0, count: 48000), rate: 48000, language: "zh")
        fatalError("silence passed")
    } catch { precondition(error.localizedDescription.contains(L("没有听清，这次没有文字，请再说一次"))) }
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[2]))
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
    try file.read(into: buffer)
    let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    let engines = CommandLine.arguments.count == 4 ? ["whisper"] : Array(CommandLine.arguments.dropFirst(4))
    let queue = DispatchQueue(label: "pipeline.test")
    let engine = PolishEngine(queue: queue)
    for name in engines {
        guard let model = SpeechModel(rawValue: name) else { exit(2) }
        let start = ProcessInfo.processInfo.systemUptime
        do {
            let result = try recognizer.transcribe(samples, rate: file.processingFormat.sampleRate,
                                                    language: CommandLine.arguments[3], model: model)
            if let id = ProcessInfo.processInfo.environment["SAYFALL_TEST_BUNDLE"] {
                let settings = try Profiles.load(from: InputPreferences.location)
                let mode = settings.mode(for: id)
                let source = settings.corrections.process(result, mode: mode)
                let asr = ProcessInfo.processInfo.systemUptime - start
                let output = queue.sync { engine.polish(source, mode: mode, settings: settings) }
                print(model.title, mode.title, String(format: "ASR %.3fs, total %.3fs", asr,
                        ProcessInfo.processInfo.systemUptime - start), output.status.rawValue, output.text)
            } else if CommandLine.arguments.count > 4 {
                print(name, String(format: "%.3fs", ProcessInfo.processInfo.systemUptime - start), result)
            } else { print(result) }
        } catch {
            print(error.localizedDescription)
            recognizer.unload()
            exit(1)
        }
    }
    queue.sync { engine.unload() }
    recognizer.unload()
    exit(0)
}

// --test-transcribe <file> [model] [once]: the whole way of a file with the real engine, in a temporary folder.
if CommandLine.arguments.count >= 3 && CommandLine.arguments[1] == "--test-transcribe" {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-transcribe-\(getpid())")
    let recognizer = Recognizer(), queue = DispatchQueue(label: "transcribe.test")
    guard let speech = SpeechModel(rawValue: CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "qwen") else { exit(2) }
    let model = TranscribeModel(TranscriptStore(folder)), once = CommandLine.arguments.contains("once")
    var last = Date(), longest = 0.0, passes = 0
    model.host = .init(recognize: { audio, speech, done in
        let start = Date()
        TranscribeModel.recognize(audio, speech, recognizer, queue) { heard in
            longest = max(longest, Date().timeIntervalSince(start))
            passes += 1
            done(heard)
        }
    }, cancel: { recognizer.stopBackground() }, model: { speech }, rules: { Corrections() }, add: { _ in false })
    model.secondPass = !once
    last = Date()
    model.add([URL(fileURLWithPath: CommandLine.arguments[2])])
    // "dictate <file>": like a dictation of two seconds again and again while the file is being transcribed.
    var waits: [Double] = [], alone: [Double] = []
    if let at = CommandLine.arguments.firstIndex(of: "dictate"), let reader = try? AudioReader(URL(fileURLWithPath: CommandLine.arguments[at + 1])), let words = try? reader.read(6 * 16_000) {
        func dictate(_ done: @escaping (Double) -> Void) {
            let start = Date()
            queue.async { _ = try? recognizer.transcribe(words, rate: 16_000, language: "zh", model: speech); DispatchQueue.main.async { done(Date().timeIntervalSince(start)) } }
        }
        func again() {
            guard waits.count < 12, model.items.first?.status == .running else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3 + Double(waits.count % 5) * 0.17) {
                model.held = true
                DispatchQueue.main.asyncAfter(deadline: .now() + (waits.count % 2 == 0 ? 0 : 2)) {
                    if waits.count % 3 == 0 { recognizer.stopBackground() } // As when a piece takes too long.
                    dictate { waits.append($0); model.held = false; again() }
                }
            }
        }
        func calm() { dictate { alone.append($0); if alone.count < 11 { calm() } } }
        calm()
        while alone.count < 11 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: again)
    }
    while !(model.items.first.map { [.done, .failed, .stopped].contains($0.status) } ?? false) { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
    let seconds = Date().timeIntervalSince(last), text = model.current
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    FileHandle.standardError.write(Data(String(format: "%@ %.1f s for %.0f s of audio, %d requests, longest %.2f s, main process %ld MB, marks %d, blocks without second pass %d\n",
        text?.status.rawValue ?? "", seconds, Double(text?.length ?? 0) / 16_000, passes, longest, usage.ru_maxrss / 1_048_576,
        text?.blocks.flatMap(\.pieces).filter { $0.mark != nil }.count ?? 0, text?.blocks.filter { !$0.tidy }.count ?? 0).utf8))
    if !waits.isEmpty {
        func line(_ name: String, _ all: [Double]) -> String { String(format: "%@ median %.2f s, longest %.2f s of %d\n", name, all.sorted()[all.count / 2], all.max()!, all.count) }
        FileHandle.standardError.write(Data((line("dictation alone", Array(alone.dropFirst())) + line("while transcribing", waits)).utf8))
    }
    print(text?.written(markdown: false, times: false) ?? "", terminator: "")
    queue.sync { recognizer.unload() }
    try? FileManager.default.removeItem(at: folder)
    exit(text?.status == .done ? 0 : 1)
}

let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
application.run()
