import Foundation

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

    mutating func stop() -> ([Float], Double) {
        defer { self = CaptureBuffer() }
        guard recording && !invalid else { return ([], 0) }
        return (samples, rate)
    }
}
