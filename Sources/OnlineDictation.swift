import Foundation

/// One recording sent to the service the user chose. Tries nothing twice: this Mac takes over when it fails.
/// Lives on the main thread and in memory only.
final class OnlineDictation {
    static let rate = 16_000
    /// DeepSeek takes at most 120 seconds at once.
    static let longest = 100 * rate
    /// The user is waiting, so this is short. For so many seconds of audio in one request.
    static var patience: (Double) -> TimeInterval = { 6 + $0 / 8 }

    /// Long recordings are divided where it is quietest. Parts without any sound are not sent.
    static func split(_ audio: [Float]) -> [[Float]] {
        let frame = rate / 50, pause = 15
        var parts: [[Float]] = [], from = 0
        while audio.count - from > longest {
            // Leaves enough for the rest to be understood by itself.
            let to = min(from + longest, audio.count - 10 * rate), start = to - 30 * rate
            let peaks = stride(from: start, to: to, by: frame).map { at in audio[at..<min(at + frame, to)].reduce(Float(0)) { max($0, abs($1)) } }
            var sum = peaks.prefix(pause).reduce(0, +), least = sum, best = 0
            for at in 1...(peaks.count - pause) {
                sum += peaks[at + pause - 1] - peaks[at - 1]
                if sum < least - 0.0001 { least = sum; best = at }
            }
            let cut = start + (best + pause / 2) * frame
            parts.append(Array(audio[from..<cut]))
            from = cut
        }
        parts.append(Array(audio[from...]))
        return parts.filter(audible)
    }
    /// The answers in their order as one line, or nil without any words.
    static func join(_ answers: [String]) -> String? {
        let text = answers.map(singleLine).filter(hasWords).reduce("") { $0.isEmpty ? $1 : Punctuation.join($0, $1) }
        return text.isEmpty ? nil : simplified(text)
    }

    typealias Send = ([Float], String, @escaping (Result<String, OnlineProblem>) -> Void) -> () -> Void
    private let done: (Result<String, Error>) -> Void
    private var cancels: [() -> Void] = [], answers: [String?] = []
    private var over = false

    /// `prepare` runs in the background and may fail for the recording itself, which no other model could change.
    /// Any `OnlineProblem` means that the service gave no text. Answers once, on the main thread.
    @discardableResult
    init(seconds: Double, prepare: @escaping () throws -> [Float], key: @escaping (@escaping (String?) -> Void) -> Void,
         send: @escaping Send, done: @escaping (Result<String, Error>) -> Void) {
        self.done = done
        let limit = Self.patience(min(seconds, Double(Self.longest / Self.rate)))
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { self.end(.failure(OnlineProblem.unclear)) }
        DispatchQueue.global(qos: .userInitiated).async {
            let parts = Result { Self.split(try prepare()) }
            DispatchQueue.main.async {
                switch parts {
                case .failure(let error): self.end(.failure(error))
                case .success(let parts):
                    guard !parts.isEmpty else { self.end(.failure(NoWords())); return }
                    key { key in
                        guard !self.over else { return }
                        guard let key else { self.end(.failure(OnlineProblem.noKey)); return }
                        self.ask(parts, key, send)
                    }
                }
            }
        }
    }

    private func ask(_ parts: [[Float]], _ key: String, _ send: Send) {
        answers = parts.map { _ in nil }
        for (index, part) in parts.enumerated() {
            cancels.append(send(part, key) { result in
                guard !self.over else { return }
                switch result {
                case .failure(let problem): self.end(.failure(problem))
                case .success(let text):
                    self.answers[index] = text
                    let all = self.answers.compactMap { $0 }
                    guard all.count == parts.count else { return }
                    self.end(Self.join(all).map(Result.success) ?? .failure(NoWords()))
                }
            })
        }
    }
    private func end(_ result: Result<String, Error>) {
        guard !over else { return }
        over = true
        cancels.forEach { $0() }
        cancels = []
        done(result)
    }
}
