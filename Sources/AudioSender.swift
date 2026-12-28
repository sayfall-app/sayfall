import Foundation

/// Sends stretches of a file to a service, a few at a time, and gives the answers back in their order.
/// Nothing is sent outside of `go()`. Lives on the main thread.
final class AudioSender {
    enum Answer: Equatable { case text(String), failed(OnlineProblem), silent, lost }
    final class Part {
        let from: Int, to: Int
        /// Where the next stretch begins.
        let end: Int
        /// Set for a piece that is tried again.
        let place: TranscribeModel.Place?
        fileprivate(set) var answer: Answer?
        fileprivate var audio: [Float]?
        fileprivate let load: ((@escaping ([Float]?) -> Void) -> Void)?
        fileprivate var busy = false, tries = 0
        fileprivate var cancel: (() -> Void)?
        /// New audio. Empty if nobody speaks there.
        init(from: Int, to: Int, end: Int, audio: [Float]) {
            self.from = from; self.to = to; self.end = end; self.audio = audio
            place = nil; load = nil
            if audio.isEmpty { answer = .silent }
        }
        init(_ place: TranscribeModel.Place, _ piece: Transcript.Piece, load: @escaping (@escaping ([Float]?) -> Void) -> Void) {
            from = piece.from; to = piece.to; end = piece.to
            self.place = place; self.load = load
        }
    }

    static let lanes = 4
    /// Before a service that is busy is asked again.
    static var rest = 2.0
    /// With these, more requests would only fail too.
    private static let ends: Set<OnlineProblem> = [.noKey, .key, .balance, .region, .model, .offline]
    /// So many in a row without a result, each after its second try.
    private static let patience = 3

    private(set) var parts: [Part] = []
    /// Why nothing more is sent.
    private(set) var problem: OnlineProblem?
    private var misses = 0, over = false
    private let send: ([Float], @escaping (Result<String, OnlineProblem>) -> Void) -> () -> Void
    private let changed: () -> Void

    /// `send` returns what cancels the request.
    init(send: @escaping ([Float], @escaping (Result<String, OnlineProblem>) -> Void) -> () -> Void, changed: @escaping () -> Void) {
        self.send = send; self.changed = changed
    }

    var idle: Bool { !parts.contains(where: \.busy) }
    /// One slow answer must not let the audio behind it pile up.
    var room: Bool { problem == nil && parts.count < Self.lanes * 2 && parts.filter { $0.answer == nil && !$0.busy }.count < Self.lanes }
    func add(_ part: Part) { parts.append(part) }

    func go() {
        guard !over, problem == nil else { return }
        let free = Self.lanes - parts.filter(\.busy).count
        guard free > 0 else { return }
        let waiting = parts.filter { $0.answer == nil && !$0.busy }
        // The gaps in what is already there first.
        for part in (waiting.filter { $0.place != nil } + waiting.filter { $0.place == nil }).prefix(free) {
            part.busy = true
            if let audio = part.audio { ask(part, audio) } else {
                part.load? { [weak self] audio in
                    guard let self, !self.over else { return }
                    guard let audio, !audio.isEmpty else { self.end(part, .lost); return }
                    part.audio = audio
                    // Something may have ended the work while the audio was read.
                    if self.problem != nil { part.busy = false; self.changed() } else { self.ask(part, audio) }
                }
            }
        }
    }
    private func ask(_ part: Part, _ audio: [Float]) {
        part.tries += 1
        part.cancel = send(audio) { [weak self] result in
            guard let self, !self.over, part.answer == nil else { return }
            part.cancel = nil
            switch result {
            case .success(let text):
                self.misses = 0
                self.end(part, .text(text))
            case .failure(let problem) where Self.ends.contains(problem):
                // Still to be done, so it gets no answer.
                part.busy = false
                self.problem = self.problem ?? problem
                self.changed()
            case .failure(let problem) where part.tries < 2 && self.problem == nil && (problem == .busy || problem == .unclear):
                // Keeps its place among those that are on their way.
                DispatchQueue.main.asyncAfter(deadline: .now() + (problem == .busy ? Self.rest : 0)) { [weak self] in
                    guard let self, !self.over else { return }
                    part.busy = false
                    self.changed()
                }
            case .failure(let problem):
                self.misses += 1
                if self.misses >= Self.patience { self.problem = self.problem ?? problem }
                self.end(part, .failed(problem))
            }
        }
    }
    private func end(_ part: Part, _ answer: Answer) {
        part.answer = answer
        part.busy = false
        part.audio = nil
        changed()
    }

    /// What can be written now: pieces that were tried again, and new ones up to the first that is still missing.
    func take() -> [Part] {
        let new = parts.filter { $0.place == nil }.prefix { $0.answer != nil }
        let ready = parts.filter { $0.place != nil && $0.answer != nil } + new
        parts.removeAll { part in ready.contains { $0 === part } }
        return ready
    }
    /// Ends everything and hands over what is left. What is on its way may still cost something.
    func stop() -> [Part] {
        over = true
        for part in parts { part.cancel?(); part.cancel = nil; part.busy = false }
        defer { parts = [] }
        return parts
    }
}
