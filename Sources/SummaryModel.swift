import Foundation

/// Summaries of transcripts. One request at a time, each after the user agreed to exactly what is sent. Lives on the main thread.
final class SummaryModel: ObservableObject {
    /// What the user sees before sending. Anything that differs afterwards ends the agreement.
    struct Request: Equatable {
        let id: UUID
        let model: OnlineModel
        let input: SummaryInput
        let changes: Int
        var system: String { Summary.system }
    }
    struct Trouble: Equatable { let problem: OnlineProblem; let service: OnlineService }
    enum State: Equatable { case ready, empty, unfinished, tooLong }

    let online: OnlineSettings
    let transcripts: TranscribeModel
    private var store: TranscriptStore { transcripts.store }
    var clock: () -> Date = { Date() }

    /// Of the transcripts shown since the start. A nil value: there is none.
    @Published private(set) var found: [UUID: Summary?] = [:]
    /// Written by the service but not yet in a file. Never asked for again.
    @Published private(set) var unsaved: [UUID: Summary] = [:]
    @Published private(set) var problems: [UUID: Trouble] = [:]
    @Published private(set) var undeleted = Set<UUID>()
    /// The user wants a new one. The old one stays until the new one is saved.
    @Published var renewing = Set<UUID>()
    /// A time in a summary was clicked.
    @Published var jump: SummaryInput.Place?

    struct Job: Equatable { let token: UUID; let request: Request }
    @Published private(set) var job: Job?
    private var task: URLSessionTask?
    /// The last text that was looked at, so drawing the page costs nothing.
    private var last: (one: Transcript, input: SummaryInput)?

    init(_ online: OnlineSettings, _ transcripts: TranscribeModel) {
        self.online = online
        self.transcripts = transcripts
        transcripts.onRemove = { [weak self] in self?.forget($0) }
    }

    func open(_ id: UUID) {
        guard found[id] == nil else { return }
        store.loadSummary(id) { [self] summary in
            guard found[id] == nil, transcripts.item(id) != nil else { return }
            found[id] = .some(summary)
        }
    }
    /// Reads the file again.
    func reload(_ id: UUID) { found[id] = nil; open(id) }
    func summary(_ id: UUID) -> Summary? { unsaved[id] ?? found[id] ?? nil }
    func input(_ one: Transcript) -> SummaryInput {
        if let last, last.one.id == one.id, last.one.complete == one.complete, last.one.terms == one.terms, last.one.blocks == one.blocks { return last.input }
        let input = SummaryInput(one)
        last = (one, input)
        return input
    }
    func stale(_ one: Transcript) -> Bool { summary(one.id).map { $0.source != input(one).source } ?? false }

    /// Only a whole transcript that is in its file.
    func state(_ one: Transcript) -> State {
        guard one.status == .done, one.complete, !transcripts.unsaved.contains(one.id), !transcripts.retrying.contains(where: { $0.id == one.id }),
              transcripts.review?.id != one.id, transcripts.active != one.id else { return .unfinished }
        let input = input(one)
        if input.places.isEmpty { return .empty }
        return input.characters > SummaryInput.limit ? .tooLong : .ready
    }
    func request(_ one: Transcript) -> Request? {
        guard let model = online.writer, state(one) == .ready else { return nil }
        return Request(id: one.id, model: model, input: input(one), changes: online.changes)
    }

    /// Once for each click. Does nothing if something is on its way or no longer as it was shown.
    func send(_ request: Request) {
        guard job == nil, unsaved[request.id] == nil, let one = transcripts.texts[request.id], self.request(one) == request else { return }
        let now = Job(token: UUID(), request: request)
        job = now
        problems[request.id] = nil
        online.withKey(request.model.service) { [weak self] key in
            guard let self, self.job == now else { return }
            guard let key else { self.fail(now, .noKey); return }
            // The key or the text may have been changed while the system was asking.
            guard self.online.changes == request.changes, self.online.ready.contains(request.model.service) else { self.fail(now, .noKey); return }
            guard self.transcripts.texts[request.id].map({ self.input($0).source == request.input.source }) ?? true else { self.fail(now, .changed); return }
            self.task = self.online.client.ask(request.model, key: key, body: OnlineClient.body(request.model, system: request.system, user: request.input.text)) { [weak self] result in
                guard let self, self.job == now else { return }
                self.task = nil
                switch result {
                case .failure(let problem): self.fail(now, problem)
                case .success(let answer): self.take(answer, now)
                }
            }
        }
    }
    private func fail(_ now: Job, _ problem: OnlineProblem) {
        job = nil
        problems[now.request.id] = Trouble(problem: problem, service: now.request.model.service)
    }
    private func take(_ answer: String, _ now: Job) {
        let request = now.request
        // What was sent must still be what is there.
        transcripts.whole(request.id) { [self] one in
            guard job == now else { return }
            guard let one else { job = nil; return }
            guard SummaryInput(one).source == request.input.source else { fail(now, .changed); return }
            guard let (overview, sections) = Summary.read(answer, request.input) else { fail(now, .unverified); return }
            job = nil
            unsaved[request.id] = Summary(transcript: request.id, model: request.model, made: clock(), source: request.input.source, gaps: request.input.gaps, overview: overview, sections: sections)
            // On the page at once, also if it cannot be saved.
            renewing.remove(request.id)
            save(request.id)
        }
    }
    /// Also after the disk was full. Never asks the service again.
    func save(_ id: UUID) {
        guard let summary = unsaved[id] else { return }
        saving.insert(id)
        store.save(summary) { [self] ok in
            saving.remove(id)
            guard ok, unsaved[id] == summary else { return }
            found[id] = .some(summary)
            unsaved[id] = nil
        }
    }
    @Published private(set) var saving = Set<UUID>()

    /// Something has gone out for the one under way.
    var sent: Bool { task != nil }
    /// Before the answer. What was sent cannot be taken back.
    func cancel() {
        job = nil
        task?.cancel()
        task = nil
    }
    func dismiss(_ id: UUID) { problems[id] = nil }
    func remove(_ id: UUID) {
        if job?.request.id == id { cancel() }
        store.deleteSummary(id) { [self] gone in
            if gone { found[id] = .some(nil); unsaved[id] = nil; renewing.remove(id); undeleted.remove(id) } else { undeleted.insert(id) }
        }
    }
    func settle(_ id: UUID) { undeleted.remove(id) }
    private func forget(_ id: UUID) {
        if job?.request.id == id { cancel() }
        found[id] = nil
        unsaved[id] = nil
        problems[id] = nil
        renewing.remove(id)
    }
}
