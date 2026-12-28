import Foundation

/// Louder than the faint noise of an idle input.
func audible(_ samples: [Float]) -> Bool { samples.contains { abs($0) > 0.004 } }
/// Nothing was said, or nothing that can be written down. Another model would not change that.
struct NoWords: LocalizedError {
    var errorDescription: String? { L("没有听清，这次没有文字，请再说一次") }
}

/// A Bluetooth headset changes to its microphone mode when recording starts, and that often stops the audio engine.
/// Opening it again at once keeps the headset in that mode. Other inputs do not get a second try.
struct InputRetry {
    static let wait = 0.1
    let device: UInt32
    let bluetooth: Bool
    let started: TimeInterval

    /// `recorded`: seconds of sound so far. More than a moment must be kept, not started over.
    func allows(now: TimeInterval, device: UInt32?, recorded: Double) -> Bool {
        bluetooth && device == self.device && now - started < 3 && recorded < 0.5
    }
}

/// One buffer per microphone session. Callers serialize access with the audio lock.
struct CaptureBuffer {
    private var recording = false
    private var meterOnly = false
    private var samples = [Float]()
    private var peak: Float = 0
    private var lastFrame: TimeInterval = 0
    private var rate = 0.0
    private var device: UInt32 = 0
    private var invalid = false
    private var received = false
    /// Real sound has arrived. Until a Bluetooth headset is connected for speech, it delivers nothing or pure zeros.
    private(set) var live = false
    var recorded: Double { rate > 0 ? Double(samples.count) / rate : 0 }

    mutating func start(device: UInt32, rate: Double, meterOnly: Bool, now: TimeInterval) {
        self = CaptureBuffer()
        recording = true
        self.device = device
        self.rate = rate
        self.meterOnly = meterOnly
        lastFrame = now
    }

    // A cold Bluetooth engine can block in start(). Allow it a full first-frame timeout.
    mutating func engineStarted(now: TimeInterval) {
        if !received { lastFrame = now }
    }

    mutating func append(_ chunk: UnsafeBufferPointer<Float>, rate: Double, now: TimeInterval) {
        guard recording, !invalid, !chunk.isEmpty else { return }
        guard rate == self.rate, !received || now - lastFrame < 2.5 else { invalid = true; return }
        received = true
        lastFrame = now
        for value in chunk {
            guard value.isFinite else { invalid = true; return }
            peak = max(peak, abs(value))
            if value != 0 { live = true }
        }
        if !meterOnly { samples.append(contentsOf: chunk) }
    }

    mutating func readPeak() -> Float {
        defer { peak = 0 }
        return peak
    }

    func healthy(now: TimeInterval, running: Bool, selected: UInt32?, actual: UInt32?) -> Bool {
        recording && !invalid && running && device != 0 && device == selected &&
            device == actual && now - lastFrame < 2.5
    }

    /// What was recorded before the input failed. A chunk is checked before it is added, so all of this is sound.
    mutating func salvage() -> ([Float], Double) {
        defer { self = CaptureBuffer() }
        return recording ? (samples, rate) : ([], 0)
    }

    mutating func stop() -> ([Float], Double) {
        defer { self = CaptureBuffer() }
        guard recording && !invalid else { return ([], 0) }
        return (samples, rate)
    }
}
