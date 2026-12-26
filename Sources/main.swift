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

let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
application.run()
