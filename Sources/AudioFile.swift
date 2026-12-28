import AVFoundation
import Accelerate

/// Reads a file the system can play as 16 kHz mono, a stretch at a time, so its length does not matter.
/// Positions count samples at 16 kHz from the start of the file.
final class AudioReader {
    static let rate = 16_000
    struct Damaged: Error {}
    /// As the file says. The real end is only known after reading.
    let length: Int
    private let file: AVAudioFile
    private let mono: AVAudioFormat
    private let output: AVAudioFormat
    private let converter: AVAudioConverter
    private var rest: [Float] = []
    private var skip = 0
    private var ended = false

    init(_ url: URL, at start: Int = 0) throws {
        file = try AVAudioFile(forReading: url)
        let from = file.processingFormat
        guard from.sampleRate > 0, from.channelCount > 0, file.length > 0,
              let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: from.sampleRate, channels: 1, interleaved: false),
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(Self.rate), channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: mono, to: output) else { throw Damaged() }
        self.mono = mono; self.output = output; self.converter = converter
        length = Int(Double(file.length) / from.sampleRate * Double(Self.rate))
        // Begins a little earlier for the filter of the converter, at a place that is a whole frame at any usual rate.
        let early = max(0, start - 1_600) / 640 * 640
        skip = start - early
        file.framePosition = min(file.length, AVAudioFramePosition(Double(early) * from.sampleRate / Double(Self.rate)))
    }

    /// Fewer samples than asked for only at the end of the file.
    func read(_ count: Int) throws -> [Float] {
        while rest.count < count + skip, !ended { try convert() }
        let from = min(skip, rest.count), to = min(rest.count, from + count)
        let result = Array(rest[from..<to])
        rest.removeFirst(to)
        skip = 0
        return result
    }

    private func convert() throws {
        let target = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 16_000)!
        var failed = false, problem: NSError?
        let status = converter.convert(to: target, error: &problem) { [self] _, state in
            guard file.framePosition < file.length, let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32_768) else { state.pointee = .endOfStream; return nil }
            // Some files say they are a little longer than they are.
            do { try file.read(into: source) } catch {
                failed = Double(file.length - file.framePosition) > file.processingFormat.sampleRate * 2
                state.pointee = .endOfStream
                return nil
            }
            guard source.frameLength > 0, let channels = source.floatChannelData, let mixed = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: source.frameLength) else { state.pointee = .endOfStream; return nil }
            mixed.frameLength = source.frameLength
            let count = Int(source.format.channelCount), frames = vDSP_Length(source.frameLength), sum = mixed.floatChannelData![0]
            var share = 1 / Float(count)
            vDSP_vsmul(channels[0], 1, &share, sum, 1, frames)
            for channel in 1..<max(1, count) where channel < count { vDSP_vsma(channels[channel], 1, &share, sum, 1, sum, 1, frames) }
            state.pointee = .haveData
            return mixed
        }
        if failed || problem != nil || status == .error { throw Damaged() }
        rest.append(contentsOf: UnsafeBufferPointer(start: target.floatChannelData![0], count: Int(target.frameLength)))
        if status == .endOfStream { ended = true }
    }
}

/// Cuts at pauses, because the engine leaves out whole sentences where Chinese and English follow each other in one stretch.
struct Cutter {
    struct Piece: Equatable {
        let from: Int, to: Int
        /// False for silence, which needs no recognition and no mark.
        let sound: Bool
    }
    /// The most that is read at once, and what must be left over to be a stretch of its own.
    static let block = 29 * AudioReader.rate + AudioReader.rate / 2, tail = AudioReader.rate / 4
    private static let frame = 320, limit = 25 * AudioReader.rate, shortest = AudioReader.rate * 8 / 10
    /// The loudness of what came before, to judge a short rest of the file by.
    private var past: [Float] = []

    /// Pieces without gaps from the start of `audio`. Unless it is the `last`, they end at the last pause.
    mutating func cut(_ audio: [Float], last: Bool) -> [Piece] {
        let frame = Self.frame, end = last ? audio.count : min(audio.count, Self.block)
        guard end > 0 else { return [] }
        let peaks: [Float] = audio.withUnsafeBufferPointer { all in
            stride(from: 0, to: end, by: frame).map { at in
                var peak: Float = 0
                vDSP_maxmgv(all.baseAddress! + at, 1, &peak, vDSP_Length(min(frame, end - at)))
                return peak
            }
        }
        // Quiet compared with the noise around, but never louder than a quarter of the speech.
        let near = (past + peaks).suffix(max(1_500, peaks.count)).sorted()
        past = Array((past + peaks).suffix(1_500))
        let floor = near[near.count / 10], loud = near[near.count * 9 / 10]
        let level = max(0.001, min(max(0.006, floor * 2), max(loud * 0.25, 0.001)))
        let quiet = peaks.map { $0 < level }

        var points: [Int] = [], at = 0
        while at < quiet.count {
            guard quiet[at] else { at += 1; continue }
            var next = at
            while next < quiet.count, quiet[next] { next += 1 }
            if next - at >= 14 { points.append(min(end, (at + next) / 2 * frame)) }
            at = next
        }
        if last || points.allSatisfy({ $0 < Self.shortest }) { points.append(end) }
        var pieces: [Piece] = [], from = 0
        func add(_ to: Int) {
            guard to > from else { return }
            let frames = (from / frame)..<min(peaks.count, (to + frame - 1) / frame)
            pieces.append(Piece(from: from, to: to, sound: frames.reduce(0) { $0 + (quiet[$1] ? 0 : 1) } >= 5))
            from = to
        }
        for point in points {
            if point - from < Self.shortest, point != end { continue }
            while point - from > Self.limit {
                // No pause: the quietest 0.2 s in the later part.
                let low = (from + Self.limit * 6 / 10) / frame, high = (from + Self.limit) / frame - 10
                var best = low, least = Float.greatestFiniteMagnitude
                for start in low..<high {
                    let sum = peaks[start..<(start + 10)].reduce(0, +)
                    if sum < least { least = sum; best = start }
                }
                add((best + 5) * frame)
                // What follows starts the next stretch.
                if !last { return pieces }
            }
            add(point)
        }
        // A scrap at the end of the file belongs to the piece before it.
        if last, pieces.count > 1, let scrap = pieces.last, scrap.to - scrap.from < Self.tail {
            pieces.removeLast()
            let before = pieces.removeLast()
            pieces.append(Piece(from: before.from, to: scrap.to, sound: before.sound || scrap.sound))
        }
        return pieces
    }
}
