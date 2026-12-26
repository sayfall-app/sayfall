import AudioToolbox
import AVFoundation
import Foundation

final class Microphone {
    private var engine = AVAudioEngine()
    private let lock = NSLock()
    private var buffer = CaptureBuffer()
    private var routeObserver: NSObjectProtocol?
    private var deviceUID = ""
    private var watchdog: Timer?
    private var meterOnly = false
    private var closed = false
    /// Closing it sends the headset back to its music mode.
    var bluetooth: Bool { retry.bluetooth }
    private var retry = InputRetry(device: 0, bluetooth: false, started: 0)
    private var reopening: Timer?
    /// Engines that a headset stopped. Letting go of one early could send the headset back to its music mode.
    private var stopped = [AVAudioEngine]()
    private var disconnected: () -> Void = {}
    private var live: (() -> Void)?

    func readPeak() -> Float {
        lock.lock()
        defer { lock.unlock() }
        return buffer.readPeak()
    }

    /// `live`: a Bluetooth headset has finished changing to its microphone mode. Called once, on the main thread.
    func start(uid: String, meterOnly: Bool = false, live: (() -> Void)? = nil, disconnected: @escaping () -> Void) throws {
        guard let preferred = AudioInput.current(uid) else { throw DictationError(L("未找到麦克风，请在“录音与识别”中重选")) }
        deviceUID = uid
        self.meterOnly = meterOnly
        self.disconnected = disconnected
        retry = InputRetry(device: preferred, bluetooth: AudioInput.bluetooth(preferred), started: ProcessInfo.processInfo.systemUptime)
        self.live = retry.bluetooth ? live : nil
        do { try open() }
        catch {
            guard mayReopen else { _ = stop(); throw error }
            reopen()
        }
        let monitor = Timer(timeInterval: 0.6, repeats: true) { [weak self] timer in
            guard let self, self.watchdog === timer else { timer.invalidate(); return }
            self.check()
            // A headset that sends pure silence until someone speaks.
            if self.live != nil, ProcessInfo.processInfo.systemUptime - self.retry.started > 1.5, self.reopening == nil { self.nowLive() }
        }
        watchdog = monitor
        RunLoop.main.add(monitor, forMode: .common)
    }

    private func open() throws {
        let input = engine.inputNode
        if !deviceUID.isEmpty {
            var selected = retry.device
            guard let unit = input.audioUnit,
                  AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                       &selected, UInt32(MemoryLayout.size(ofValue: selected))) == noErr else {
                throw DictationError(L("无法使用所选麦克风，请重选"))
            }
        }
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0, format.commonFormat == .pcmFormatFloat32 else {
            throw DictationError(L("请检查系统声音设置中的输入设备"))
        }
        lock.lock()
        buffer.start(device: retry.device, rate: format.sampleRate, meterOnly: meterOnly,
                     now: ProcessInfo.processInfo.systemUptime)
        lock.unlock()
        // No format here: a headset may change its rate right now, and a rate that no longer fits would end the app.
        input.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self, weak engine] frame, _ in
            guard let self, let data = frame.floatChannelData?[0] else { return }
            let chunk = UnsafeBufferPointer(start: data, count: Int(frame.frameLength))
            self.lock.lock()
            let before = self.buffer.live
            self.buffer.append(chunk, rate: frame.format.sampleRate, now: ProcessInfo.processInfo.systemUptime)
            let first = !before && self.buffer.live
            self.lock.unlock()
            if first {
                DispatchQueue.main.async { [weak self, weak engine] in
                    guard let self, self.engine === engine else { return }
                    self.nowLive()
                }
            }
        }
        do { try engine.start() }
        catch { throw DictationError(L("麦克风启动失败，请检查输入设备")) }
        lock.lock()
        buffer.engineStarted(now: ProcessInfo.processInfo.systemUptime)
        lock.unlock()
        guard connected else { throw DictationError(L("输入设备已变化，请重新选择麦克风")) }
        routeObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
            object: engine, queue: nil) { [weak self] _ in
            // Leave the audio engine's notification thread before touching the engine.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.routeObserver != nil else { return }
                self.check()
            }
        }
    }

    private func check() {
        guard reopening == nil, !connected else { return }
        if mayReopen { reopen() } else { disconnected() }
    }

    private var mayReopen: Bool {
        lock.lock()
        let recorded = buffer.recorded
        lock.unlock()
        return retry.allows(now: ProcessInfo.processInfo.systemUptime, device: AudioInput.current(deviceUID), recorded: recorded)
    }

    /// A new engine, since the old one may keep the format of the music mode.
    private func reopen() {
        close()
        stopped.append(engine)
        engine = AVAudioEngine()
        let next = Timer(timeInterval: InputRetry.wait, repeats: false) { [weak self] timer in
            guard let self, self.reopening === timer else { return }
            self.reopening = nil
            do { try self.open() }
            catch { if self.mayReopen { self.reopen() } else { self.disconnected() } }
        }
        reopening = next
        RunLoop.main.add(next, forMode: .common)
    }

    /// May be called twice.
    func closeAll() {
        guard !closed else { return }
        closed = true
        close()
        stopped = []
    }

    private func close() {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        routeObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func nowLive() {
        let done = live
        live = nil
        done?()
    }

    var connected: Bool {
        guard engine.isRunning else { return false }
        let selected = AudioInput.current(deviceUID)
        let actual = AudioInput.routedInput(engine.inputNode.audioUnit, selected: selected)
        let running = engine.isRunning
        lock.lock()
        defer { lock.unlock() }
        return buffer.healthy(now: ProcessInfo.processInfo.systemUptime, running: running,
                              selected: selected, actual: actual)
    }

    /// `salvage`: the input failed, so return what came before.
    /// `closes`: false leaves the input open without recording. Call `closeAll` soon.
    func stop(salvage: Bool = false, closes: Bool = true) -> ([Float], Double) {
        watchdog?.invalidate()
        watchdog = nil
        reopening?.invalidate()
        reopening = nil
        live = nil
        // From here on nothing may open it again.
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        routeObserver = nil
        if closes { closeAll() }
        lock.lock()
        defer { lock.unlock() }
        return salvage ? buffer.salvage() : buffer.stop()
    }
}

func mono16k(_ samples: [Float], rate: Double) throws -> [Float] {
    guard rate > 0, Double(samples.count) > rate * 0.25 else { throw DictationError(L("录音太短，请重试")) }
    if rate == 16000 { return samples }
    guard let src = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
          let dst = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
          let converter = AVAudioConverter(from: src, to: dst),
          let input = AVAudioPCMBuffer(pcmFormat: src, frameCapacity: UInt32(samples.count)),
          let output = AVAudioPCMBuffer(pcmFormat: dst, frameCapacity: UInt32(Double(samples.count) * 16000 / rate) + 512)
    else { throw DictationError(L("无法转换录音格式")) }
    input.frameLength = input.frameCapacity
    input.floatChannelData![0].update(from: samples, count: samples.count)
    var supplied = false
    var error: NSError?
    let result = converter.convert(to: output, error: &error) { _, status in
        if supplied { status.pointee = .endOfStream; return nil }
        supplied = true
        status.pointee = .haveData
        return input
    }
    guard result != .error, output.frameLength > 0 else { throw DictationError(L("录音转换失败")) }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
}

struct NoWords: LocalizedError {
    var errorDescription: String? { L("没有听清，这次没有文字，请再说一次") }
}

// Keep the model warm. All access to this instance runs on one serial queue.
final class Recognizer {
    private var context: OpaquePointer?
    private var qwen: QwenSession?
    private var loaded: URL?
    // The engine stopped early on the last call. Its text must not be pasted automatically.
    private(set) var incomplete = false
    func unload() {
        if let context { whisper_free(context) }
        context = nil
        qwen = nil
        loaded = nil
    }
    deinit { unload() }

    func transcribe(_ raw: [Float], rate: Double, language: String, model: SpeechModel = .whisper) throws -> String {
        incomplete = false
        let audio = try Self.prepare(raw, rate)
        guard model.available else { throw DictationError(L("未找到 %@，请在“模型”页下载", model.title)) }
        return try run(audio, language, model.url, whisper: model.usesWhisper,
                       message: model == .qwen ? L("Qwen 识别失败，请检查模型或切换至 Whisper") : L("识别失败，请换一个模型"), retries: true)
    }
    /// A file that is not part of the app yet.
    func transcribe(_ raw: [Float], rate: Double, language: String, file: URL, whisper: Bool) throws -> String {
        incomplete = false
        return try run(Self.prepare(raw, rate), language, file, whisper: whisper, message: "", retries: false)
    }
    private static func prepare(_ raw: [Float], _ rate: Double) throws -> [Float] {
        let audio = try mono16k(raw, rate: rate)
        guard audible(audio) else { throw NoWords() }
        return audio
    }

    private func run(_ audio: [Float], _ language: String, _ file: URL, whisper: Bool, message: String, retries: Bool) throws -> String {
        if loaded != file { unload() }
        loaded = file
        if !whisper {
            let session = qwen ?? QwenSession(file, message: message, retries: retries)
            qwen = session
            let reply = try session.run(audio)
            let text = singleLine(reply.text)
            guard hasWords(text) else { throw NoWords() }
            incomplete = reply.incomplete
            return simplified(text)
        }
        do { return try whisperText(audio, language, file) }
        catch let error as DictationError {
            guard retries else { throw error }
            // Load the model again and try once more. Speech without words is not an error of the engine.
            if let context { whisper_free(context) }
            context = nil
            return try whisperText(audio, language, file)
        }
    }

    private func whisperText(_ audio: [Float], _ language: String, _ file: URL) throws -> String {
        if context == nil {
            context = whisper_init_from_file_with_params(file.path, whisper_context_default_params())
        }
        guard let context else { throw DictationError(L("无法载入本地模型")) }
        var options = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        options.print_progress = false
        options.print_realtime = false
        options.print_timestamps = false
        options.no_context = true
        options.suppress_nst = true
        options.temperature_inc = 0
        options.greedy.best_of = 1
        options.n_threads = 4
        let status = language.withCString { lang in
            "以下是简体中文的普通话，也包含 English 技术词汇。".withCString { prompt in
                options.language = lang
                options.initial_prompt = language == "zh" ? prompt : nil
                return whisper_full(context, options, audio, Int32(audio.count))
            }
        }
        guard status == 0 else { throw DictationError(L("本地识别失败，请重试")) }
        var text = ""
        for index in 0..<whisper_full_n_segments(context) {
            if whisper_full_get_segment_no_speech_prob(context, index) > 0.85 { continue }
            text += String(cString: whisper_full_get_segment_text(context, index))
        }
        text = singleLine(text)
        guard hasWords(text) else { throw NoWords() }
        if language == "zh" {
            return simplified(text)
        }
        return text
    }
}

