import AVFoundation
import Foundation

extension ModelTrial {
    /// Entry of the second process. Exit codes above 100 are the problems.
    static func serve(_ path: String, _ language: String) -> Never {
        func leave(_ problem: TrialProblem) -> Never { exit(100 + problem.rawValue) }
        let url = URL(fileURLWithPath: path)
        guard let format = format(url) else { leave(.format) }
        let (said, voice) = sentence(language)
        guard let (samples, rate) = speech(said, voice) else { leave(.voice) }
        let recognizer = Recognizer()
        do {
            // The first call also loads the model. The second shows the time of normal use.
            _ = try recognizer.transcribe(samples, rate: rate, language: language, file: url, whisper: format == .ggml)
            let start = ProcessInfo.processInfo.systemUptime
            let heard = try recognizer.transcribe(samples, rate: rate, language: language, file: url, whisper: format == .ggml)
            let result = TrialResult(said: said, heard: heard, seconds: ProcessInfo.processInfo.systemUptime - start)
            recognizer.unload()
            FileHandle.standardOutput.write(try JSONEncoder().encode(result))
            exit(0)
        } catch is NoWords { leave(.silent) } catch { leave(.engine) }
    }
    /// One everyday sentence in the language the user speaks.
    static func sentence(_ language: String) -> (String, String) {
        switch language == "auto" ? Locale.current.language.languageCode?.identifier ?? "en" : language {
        case "zh": return ("今天天气很好，我们下午三点开会。", "zh-CN")
        case "ja": return ("今日は天気がいいので、午後は公園に行きます。", "ja-JP")
        case "es": return ("Hoy hace buen tiempo y vamos a caminar por el parque.", "es-ES")
        case "fr": return ("Il fait beau aujourd’hui et nous allons marcher dans le parc.", "fr-FR")
        case "pt": return ("Hoje o tempo está bom e vamos caminhar no parque.", "pt-BR")
        default: return ("The weather is nice today and we are going for a walk in the park.", "en-US")
        }
    }
    /// Spoken by the system's own voice, in memory. Nothing is played or saved.
    private static func speech(_ text: String, _ voice: String) -> ([Float], Double)? {
        guard let voice = AVSpeechSynthesisVoice(language: voice) else { return nil }
        let speaker = AVSpeechSynthesizer(), spoken = AVSpeechUtterance(string: text), lock = NSLock()
        spoken.voice = voice
        var samples = [Float](), rate = 0.0, finished = false
        speaker.write(spoken) { buffer in
            guard let buffer = buffer as? AVAudioPCMBuffer else { return }
            lock.lock()
            defer { lock.unlock() }
            let count = Int(buffer.frameLength)
            if count == 0 { finished = true; return }
            rate = buffer.format.sampleRate
            if let data = buffer.floatChannelData { samples += UnsafeBufferPointer(start: data[0], count: count) }
            else if let data = buffer.int16ChannelData { samples += UnsafeBufferPointer(start: data[0], count: count).map { Float($0) / 32768 } }
        }
        let limit = Date(timeIntervalSinceNow: 20)
        func ended() -> Bool { lock.lock(); defer { lock.unlock() }; return finished }
        while !ended(), Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        guard ended(), !samples.isEmpty else { return nil }
        return (samples, rate)
    }
}
