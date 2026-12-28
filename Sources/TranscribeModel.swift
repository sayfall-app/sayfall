import Foundation

/// What the engine made of a piece. `stopped`: it had to give way, so the piece is still to be done.
enum Heard: Equatable { case text(String, partial: Bool), nothing, failed, stopped }

extension Transcript {
    /// Pieces that got no answer.
    var gaps: [TranscribeModel.Place] {
        blocks.enumerated().flatMap { block, one in one.pieces.indices.filter { one.pieces[$0].mark == .failed }.map { .init(id: id, block: block, piece: $0) } }
    }
}

/// The list of transcripts and the work on them, one piece of one file at a time. Lives on the main thread.
final class TranscribeModel: ObservableObject {
    /// What the app lends to it. Replaced in tests.
    struct Host {
        var recognize: (_ audio: [Float], _ model: SpeechModel, _ done: @escaping (Heard) -> Void) -> Void
        var cancel: () -> Void
        var model: () -> SpeechModel
        var rules: () -> Corrections
        /// False when the entry did not reach the file. Then nothing has changed.
        var add: (Phrase) -> Bool
        var available: (SpeechModel) -> Bool = { $0.available }
        var stamp: (SpeechModel) -> String = TranscribeModel.stamp
        /// The service new files go to. nil: they stay on this Mac.
        var online: () -> OnlineService? = { nil }
        var key: (OnlineService, @escaping (String?) -> Void) -> Void = { $1(nil) }
        /// One stretch of audio. Returns what cancels it.
        var send: ([Float], OnlineService, _ key: String, @escaping (Result<String, OnlineProblem>) -> Void) -> () -> Void = { $3(.failure(.noKey)); return {} }
        /// Counts changes of keys.
        var keys: () -> Int = { 0 }
    }
    var host: Host?
    /// Before the files of a transcript are deleted.
    var onRemove: ((UUID) -> Void)?
    let store: TranscriptStore
    var clock: () -> Date = { Date() }
    /// Only off when measuring.
    var secondPass = true

    @Published private(set) var items: [Transcript] = []
    /// Files of other versions or damaged ones. They are left alone.
    @Published private(set) var unreadable = 0
    /// nil shows the page for new files.
    @Published var selected: UUID? { didSet { if selected != oldValue { review = nil; notice = nil; fetch() } } }
    /// With their text: the one on the page, the one being worked on and those that could not be saved.
    @Published private(set) var texts: [UUID: Transcript] = [:]
    @Published private(set) var active: UUID? { didSet { if active != oldValue { rest() } } }
    /// Only marks are left to do for the active one.
    @Published private(set) var tidying = false
    @Published private(set) var unsaved = Set<UUID>()
    @Published private(set) var retrying: [Place] = []
    @Published var review: Review?
    @Published var notice: Notice?

    // MARK: Searching the names and the texts

    static var delay = 0.2
    @Published var query = "" { didSet { if query != oldValue { look() } } }
    @Published private(set) var searching = false
    /// Those with the words in their text. Names are compared at once.
    @Published private var hits = Set<UUID>()
    private var search: TranscriptStore.Search?
    private var words: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var shown: [Transcript] {
        let words = words
        return words.isEmpty ? items : items.filter { hits.contains($0.id) || $0.name.range(of: words, options: TranscriptStore.same) != nil }
    }
    private func look() {
        search?.end()
        search = nil
        let words = words
        guard !words.isEmpty else { hits = []; searching = false; return }
        let next = TranscriptStore.Search()
        search = next
        searching = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay) { [weak self] in
            guard let self, !next.over else { return }
            self.store.search(words, next) { [weak self] found in
                guard let self else { return }
                // What is on the page may be newer than its file.
                self.hits = found.subtracting(self.texts.keys).union(self.texts.values.filter { TranscriptStore.has(words, $0) }.map(\.id))
                self.searching = false
            }
        }
    }

    struct Place: Hashable { let id: UUID; let block: Int; let piece: Int }
    enum Notice: Equatable { case off, text(String), saved(Int), kept(String), delete }
    struct Review: Equatable {
        enum Kind { case add, reapply, resume }
        let id: UUID
        let kind: Kind
        var phrase = Phrase(heard: "", written: "")
        var changes: [Transcript.Change] = []
        var problem: String?
        /// Something changed meanwhile, so the user has to look again.
        var moved = false
    }

    private final class Job {
        let id: UUID, url: URL
        /// nil when a service does the work.
        let model: SpeechModel?
        let service: OnlineService?
        var rules: Corrections
        /// The user wants the old model although another one is selected now.
        let keeps: Bool
        /// Only pieces that are tried again, the state of the transcript stays.
        let only: Bool
        var reader: AudioReader?
        var cutter = Cutter()
        var rest: [Float] = []
        var pending: [(from: Int, to: Int, audio: [Float])] = []
        var block: Int?
        var audio: [Float] = []
        var misses = 0
        var tried = Set<Int>()
        // Only with a service. `at`: read up to here, which is ahead of what is written.
        var sender: AudioSender?
        var asking = false, ended = false, broken = false, at = 0
        var sent = Set<Place>()
        init(id: UUID, model: SpeechModel?, service: OnlineService?, url: URL, rules: Corrections, keeps: Bool, only: Bool) {
            self.id = id; self.model = model; self.service = service; self.url = url; self.rules = rules; self.keeps = keeps; self.only = only
        }
    }
    private var job: Job?
    private var beginning = false
    /// A piece, a read or a write is under way. The next step waits for it even if its result is no longer wanted.
    private var flying = false
    private var opened = false, closed = false, full = false
    private let files = DispatchQueue(label: "com.sayfall.audiofile", qos: .userInitiated)
    private var activity: NSObjectProtocol?
    private var reached: [UUID: Int] = [:]
    /// The keys at the time a service stopped. With another one the user can go on.
    @Published private(set) var keyed: [UUID: Int] = [:]
    private var waitingTerms: [UUID: [Phrase]] = [:]

    init(_ store: TranscriptStore = TranscriptStore()) { self.store = store }

    /// A dictation or a note is under way, so nothing new is started.
    var held = false { didSet { if held != oldValue, !held { step() } } }
    var working: Bool { flying }

    // MARK: The list

    func open(_ done: @escaping () -> Void = {}) {
        guard !opened else { done(); return }
        opened = true
        store.list { [self] found, lost in
            unreadable = lost
            let known = Set(items.map(\.id))
            items = (items + found.filter { !known.contains($0.id) }.map { var one = $0; one.restore(); return one }).sorted(by: Transcript.listed)
            if selected == nil { selected = items.first?.id }
            done()
        }
    }
    var current: Transcript? { selected.flatMap { id in texts[id] ?? items.first { $0.id == id } } }
    func item(_ id: UUID) -> Transcript? { items.first { $0.id == id } }
    var running: Transcript? { active.flatMap(item) }
    var progress: Double? {
        guard let one = running, one.status == .running, one.length > 0 else { return nil }
        return min(1, Double(one.position) / Double(one.length))
    }
    private func line(_ status: Transcript.Status) -> [Transcript] { items.filter { $0.status == status }.sorted(by: Transcript.before) }
    var queued: [Transcript] { line(.queued) }
    var waiting: [Transcript] { line(.waiting) }
    func ahead(_ id: UUID) -> Int { (active == nil ? 0 : 1) + (queued.firstIndex { $0.id == id } ?? 0) }
    /// From where on nothing is in the file yet.
    func lost(_ id: UUID) -> Int { reached[id] ?? 0 }

    private func fetch() {
        let keep = Set([selected, active].compactMap { $0 }).union(unsaved).union(retrying.map(\.id))
        texts = texts.filter { keep.contains($0.key) }
        guard let id = selected, texts[id] == nil else { return }
        load(id) { _ in }
    }
    private func load(_ id: UUID, _ done: @escaping (Transcript?) -> Void) {
        if let text = texts[id] { done(text); return }
        store.load(id) { [self] found in
            // The state in the list is newer than the one in the file.
            guard texts[id] == nil, var one = found, let known = item(id) else { done(texts[id]); return }
            one.status = known.status
            one.reason = known.reason
            texts[id] = one
            if reached[id] == nil { reached[id] = one.position }
            done(one)
        }
    }
    /// With its text, also when it is not on the page. nil if it was deleted or cannot be read.
    func whole(_ id: UUID, _ done: @escaping (Transcript?) -> Void) {
        guard item(id) != nil else { done(nil); return }
        load(id) { [self] found in
            done(item(id) == nil ? nil : found)
            fetch()
        }
    }
    private func change(_ id: UUID, _ edit: (inout Transcript) -> Void) {
        if var one = texts[id] {
            edit(&one)
            texts[id] = one
            if let at = items.firstIndex(where: { $0.id == id }) { items[at] = one.summary }
        } else if let at = items.firstIndex(where: { $0.id == id }) { edit(&items[at]) }
    }
    private func save(_ id: UUID, done: @escaping (Bool) -> Void = { _ in }) {
        guard let one = texts[id] else {
            // Only its state changed while its text was not loaded.
            load(id) { [self] found in if found != nil { save(id, done: done) } else { done(true) } }
            return
        }
        store.save(one) { [self] ok in
            if ok { unsaved.remove(id); reached[id] = one.position } else if item(id) != nil { unsaved.insert(id) }
            done(ok)
        }
    }

    // MARK: Files

    static func stamp(_ model: SpeechModel) -> String {
        if let file = model.file { return file.sha256 }
        guard let facts = try? FileManager.default.attributesOfItem(atPath: model.url.path) else { return "" }
        return "\((facts[.size] as? NSNumber)?.int64Value ?? 0)-\((facts[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }
    static func source(_ url: URL) -> Transcript.Source? {
        guard let facts = try? FileManager.default.attributesOfItem(atPath: url.path), facts[.type] as? FileAttributeType == .typeRegular,
              let number = (facts[.systemFileNumber] as? NSNumber)?.uint64Value, let size = (facts[.size] as? NSNumber)?.int64Value, let changed = facts[.modificationDate] as? Date else { return nil }
        return .init(path: url.path, bookmark: try? url.bookmarkData(), file: number, size: size, changed: changed)
    }
    /// The bookmark follows a file that was renamed or moved. A different file in its place is not used.
    static func find(_ source: Transcript.Source) -> (url: URL?, reason: Transcript.Reason?) {
        var stale = false
        let marked = source.bookmark.flatMap { try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale) }
        let places = [marked, URL(fileURLWithPath: source.path)].compactMap { $0?.resolvingSymlinksInPath() }.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !places.isEmpty else { return (nil, .audioMissing) }
        let same = places.first { Self.source($0).map { $0.file == source.file && $0.size == source.size && $0.changed == source.changed } ?? false }
        return same.map { ($0, nil) } ?? (nil, .audioChanged)
    }

    /// Starts by itself. The first one is shown.
    func add(_ urls: [URL]) {
        open()
        // Decided here, so a later choice never sends a file that was added for this Mac.
        let now = clock(), service = host?.online()
        files.async { [self] in
            let new = urls.enumerated().compactMap { index, url -> Transcript? in
                let file = url.resolvingSymlinksInPath()
                guard let source = Self.source(file) else { return nil }
                var one = Transcript(name: url.lastPathComponent, added: now, index: index, source: source)
                if let service { one.model = Transcript.online + service.rawValue; one.stamp = service.speechModel }
                if let reader = try? AudioReader(file) { one.length = reader.length } else { one.status = .failed }
                return one
            }
            DispatchQueue.main.async { [self] in
                guard !closed else { return }
                guard !new.isEmpty else { if !urls.isEmpty { notice = .text(L("这里只能放音频或视频文件。")) }; return }
                query = ""
                for one in new { texts[one.id] = one }
                items = (items + new.map(\.summary)).sorted(by: Transcript.listed)
                selected = new[0].id
                for one in new {
                    store.save(one) { [self] ok in
                        guard !ok, item(one.id) != nil else { return }
                        unsaved.insert(one.id)
                        if item(one.id)?.status == .queued { change(one.id) { $0.status = .stopped; $0.reason = .disk } }
                    }
                }
                next()
            }
        }
    }
    /// The same audio with the settings of today. The old text stays.
    func again(_ id: UUID) {
        guard let source = item(id)?.source else { return }
        files.async { [self] in
            var stale = false
            let marked = source.bookmark.flatMap { try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale) }
            let url = [marked, URL(fileURLWithPath: source.path)].compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
            DispatchQueue.main.async { [self] in
                if let url { add([url]) } else { change(id) { $0.reason = .audioMissing } }
            }
        }
    }

    // MARK: What the user decides

    /// Those that were waiting when the app quit. New files never bring them along.
    func start(_ ids: [UUID]) {
        for id in ids where item(id)?.status == .waiting { change(id) { $0.status = .queued; $0.reason = nil } }
        next()
    }
    /// Goes on where it stopped. Asks first if the dictionary would now change what is already there.
    func resume(_ id: UUID) {
        guard item(id)?.status == .stopped, let host else { return }
        load(id) { [self] found in
            guard let found, item(id)?.status == .stopped else { return }
            let terms = found.used(host.rules()), changes = found.changes(to: terms)
            guard changes.isEmpty else { review = Review(id: id, kind: .resume, changes: changes); return }
            change(id) { $0.terms = terms }
            queue(id)
        }
    }
    /// Leaves it as it is after the model was changed.
    func leave(_ id: UUID) {
        if item(id)?.status == .stopped, item(id)?.service != nil {
            // What is there counts as the whole, so it can be summarized.
            load(id) { [self] found in
                guard found?.blocks.isEmpty == false, item(id)?.status == .stopped, !unsaved.contains(id) else { return }
                review = nil
                change(id) { $0.status = .done; $0.reason = nil; $0.problem = nil; $0.complete = true; $0.length = $0.position }
                save(id)
            }
            return
        }
        guard item(id)?.reason == .model else { return }
        change(id) { $0.reason = .user }
        save(id)
    }
    private func queue(_ id: UUID) {
        change(id) { $0.status = .queued; $0.reason = nil; $0.problem = nil }
        next()
    }
    func stop(_ id: UUID) {
        if job?.id == id { pause(.user) }
        else if active == id, beginning { change(id) { $0.status = .stopped; $0.reason = .user }; active = nil; beginning = false; save(id); next() }
        else if item(id)?.status == .queued {
            // Without any text there is nothing to keep.
            if item(id)?.position == 0 { remove(id) } else { change(id) { $0.status = .stopped; $0.reason = .user } }
        }
    }
    func remove(_ id: UUID) {
        if job?.id == id || active == id {
            if job?.model?.usesWhisper == true { host?.cancel() }
            _ = job?.sender?.stop()
            job = nil
            beginning = false
            active = nil
        }
        retrying.removeAll { $0.id == id }
        onRemove?(id)
        store.delete(id) { [self] gone in
            guard gone else {
                change(id) { if $0.status == .running || $0.status == .queued { $0.status = .stopped; $0.reason = .user } }
                if selected == id { notice = .delete }
                next()
                return
            }
            let list = items
            items.removeAll { $0.id == id }
            texts[id] = nil
            unsaved.remove(id)
            if selected == id {
                let at = list.firstIndex { $0.id == id } ?? 0
                selected = items.isEmpty ? nil : items[min(at, items.count - 1)].id
            }
            next()
        }
    }
    /// After the disk was full.
    func saveAgain(_ id: UUID) {
        save(id) { [self] ok in
            guard ok else { return }
            full = false
            if item(id)?.reason == .disk { if item(id)?.complete == true { change(id) { $0.status = .done; $0.reason = nil }; save(id); next() } else { resume(id) } }
            else { next() }
        }
    }
    func retry(_ place: Place) {
        guard !retrying.contains(place), texts[place.id]?.blocks.indices.contains(place.block) == true else { return }
        retrying.append(place)
        if job?.id == place.id { step() } else { next() }
    }

    // MARK: Work

    private func rest() {
        if active != nil, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Transcribing")
        } else if active == nil, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        if active == nil { tidying = false }
    }

    private func next() {
        guard !closed, !full, job == nil, !beginning, let host else { return }
        if let place = retrying.first { begin(place.id, only: true, host); return }
        if let one = queued.first { begin(one.id, only: false, host) }
    }

    private func begin(_ id: UUID, only: Bool, _ host: Host) {
        beginning = true
        active = id
        func fail(_ reason: Transcript.Reason) {
            beginning = false
            active = nil
            if only {
                retrying.removeAll { $0.id == id }
                if selected == id { notice = .text(reason == .modelGone || reason == .modelMissing ? L("原来的识别模型不在了，不能重试。") : L("找不到原来的音频，不能重试。")) }
            } else { change(id) { $0.status = .stopped; $0.reason = reason }; save(id) }
            next()
        }
        load(id) { [self] found in
            guard beginning, active == id, !closed else { return }
            guard var found else { fail(.damaged); return }
            if found.service != nil, !only, found.blocks.isEmpty, found.position == 0, host.online() == nil {
                // Nothing was sent yet, and the user wants files to stay on this Mac now.
                change(id) { $0.model = ""; $0.stamp = "" }
                found.model = ""
            }
            if let service = found.service { open(found, nil, service, only: only, keeps: true, host, fail); return }
            let fresh = found.model.isEmpty, model = fresh ? host.model() : SpeechModel(rawValue: found.model)
            guard let model, host.available(model), fresh || host.stamp(model) == found.stamp else { fail(fresh ? .modelMissing : .modelGone); return }
            let stamp = fresh ? host.stamp(model) : found.stamp
            if !only { change(id) { $0.status = .running; $0.reason = nil; $0.model = model.rawValue; $0.stamp = stamp } }
            open(found, model, nil, only: only, keeps: !fresh, host, fail)
        }
    }
    private func open(_ found: Transcript, _ model: SpeechModel?, _ service: OnlineService?, only: Bool, keeps: Bool, _ host: Host, _ fail: @escaping (Transcript.Reason) -> Void) {
        let id = found.id
        if service != nil, !only { change(id) { $0.status = .running; $0.reason = nil } }
        files.async { [self] in
            let place = Self.find(found.source)
            let reader = only ? nil : place.url.flatMap { try? AudioReader($0, at: found.position) }
            DispatchQueue.main.async { [self] in
                guard beginning, active == id, !closed else { return }
                guard let url = place.url else { fail(place.reason ?? .audioMissing); return }
                guard only || reader != nil else { fail(.damaged); return }
                beginning = false
                let next = Job(id: id, model: model, service: service, url: url, rules: host.rules(), keeps: keeps, only: only)
                next.reader = reader
                next.at = found.position
                job = next
                // Going on with a service also fills the gaps it left.
                if service != nil, !only { retrying += found.gaps.filter { !retrying.contains($0) } }
                step()
            }
        }
    }

    private func pause(_ reason: Transcript.Reason, _ problem: OnlineProblem? = nil) {
        guard let job else { return }
        if job.model?.usesWhisper == true { host?.cancel() }
        if let sender = job.sender { collect(sender.stop(), job) }
        self.job = nil
        active = nil
        if job.only || job.service != nil { retrying.removeAll { $0.id == job.id } }
        if !job.only {
            // Every word is there. Marks that were not improved are no reason to say something is missing.
            let whole = texts[job.id]?.complete == true && reason != .disk
            change(job.id) { $0.status = whole ? .done : .stopped; $0.reason = whole ? nil : reason; $0.problem = whole ? nil : problem?.rawValue }
        }
        if reason == .disk { full = true; unsaved.insert(job.id); return }
        save(job.id)
        fetch()
        next()
    }
    private func finish(_ job: Job) {
        self.job = nil
        active = nil
        if !job.only { change(job.id) { $0.status = .done; $0.reason = nil } }
        save(job.id) { [self] ok in if !ok { full = true } }
        fetch()
        next()
    }

    /// Runs something elsewhere and comes back. A result for work that ended meanwhile is dropped.
    private func fly(_ job: Job, _ work: (@escaping (@escaping () -> Void) -> Void) -> Void) {
        flying = true
        work { [weak self] apply in
            guard let self else { return }
            self.flying = false
            if self.job === job { apply() }
            self.step()
        }
    }
    private func keep(_ job: Job) {
        fly(job) { back in save(job.id) { ok in back { [self] in if !ok { pause(.disk) } } } }
    }
    private func audio(_ job: Job, _ from: Int, _ to: Int, _ done: @escaping ([Float]?) -> Void) {
        files.async { let found = try? AudioReader(job.url, at: from).read(to - from); DispatchQueue.main.async { done(found) } }
    }

    private func step() {
        guard let job, !flying, !closed, let host, let one = texts[job.id] else { return }
        // A service works beside a dictation. The engine does not.
        if let service = job.service { stream(job, service, one, host); return }
        guard !held, let model = job.model else { return }
        guard host.available(model), host.stamp(model) == one.stamp else { pause(.modelGone); return }
        if !job.keeps, !job.only, host.model() != model { pause(.model); return }
        if let place = retrying.first(where: { $0.id == job.id }) { again(place, job, model, one, host); return }
        if let piece = job.pending.first {
            guard !piece.audio.isEmpty else {
                job.pending.removeFirst()
                change(job.id) { $0.position = piece.to }
                step()
                return
            }
            fly(job) { back in host.recognize(piece.audio, model) { heard in back { [self] in put(heard, piece.from, piece.to, job) } } }
            return
        }
        if tidy(job, model, one, host) { return }
        if job.only { finish(job); return }
        if one.complete { finish(job); return }
        read(job)
    }

    private func put(_ heard: Heard, _ from: Int, _ to: Int, _ job: Job) {
        var piece = Transcript.Piece(from: from, to: to, text: "", mark: nil)
        switch heard {
        case .stopped: return
        case .text(let text, let partial): piece.text = singleLine(text); piece.mark = partial ? .partial : nil
        case .nothing: piece.mark = .empty
        case .failed: piece.mark = .failed
        }
        job.misses = heard == .failed ? job.misses + 1 : 0
        if job.misses >= 3 {
            // The engine does not work at all, so these are still to be done.
            change(job.id) { one in
                for _ in 0..<2 {
                    guard let last = one.blocks.last?.pieces.last, last.mark == .failed else { break }
                    one.position = last.from
                    one.blocks[one.blocks.count - 1].pieces.removeLast()
                    if one.blocks.last?.pieces.isEmpty == true { one.blocks.removeLast() }
                }
            }
            pause(.engine)
            return
        }
        job.pending.removeFirst()
        change(job.id) { one in
            if job.block == nil { one.blocks.append(.init(pieces: [])); job.block = one.blocks.count - 1 }
            one.blocks[job.block!].pieces.append(piece)
            one.position = to
        }
        refresh(job.block!, job)
        keep(job)
    }
    /// Adds the entries that match in this block. The ones already there keep matching the same.
    private func refresh(_ block: Int, _ job: Job) {
        guard job.rules.useDictionary, let one = texts[job.id] else { return }
        var words = job.rules
        words.smart = false
        let known = Set(one.terms.map(\.id)), found = Set(one.blocks[block].rows(block, words).flatMap(\.cuts).compactMap(\.term)).subtracting(known)
        guard !found.isEmpty else { return }
        change(job.id) { $0.terms = job.rules.phrases.filter { found.contains($0.id) || known.contains($0.id) } + one.terms.filter { term in !job.rules.phrases.contains { $0.id == term.id } } }
    }

    /// The second pass over a whole block. Its failure is not worth a word: the text of the first one stays.
    private func tidy(_ job: Job, _ model: SpeechModel, _ one: Transcript, _ host: Host) -> Bool {
        guard let index = one.blocks.indices.first(where: { !one.blocks[$0].tidy && !job.tried.contains($0) }) else { return false }
        let block = one.blocks[index], fresh = index == job.block
        guard block.needsPass, secondPass else {
            change(job.id) { $0.blocks[index].tidy = true }
            step()
            return true
        }
        tidying = one.complete
        fly(job) { back in
            func pass(_ audio: [Float]?) {
                guard let audio, !audio.isEmpty else { back { job.tried.insert(index) }; return }
                host.recognize(audio, model) { heard in
                    back { [self] in
                        if heard == .stopped { return }
                        // Not for a block that was changed meanwhile.
                        guard case .text(let text, false) = heard, texts[job.id]?.blocks[index] == block else { job.tried.insert(index); return }
                        change(job.id) { $0.blocks[index].punctuate(text) }
                        keep(job)
                    }
                }
            }
            if fresh { pass(job.audio) } else { audio(job, block.from, block.to, pass) }
        }
        return true
    }

    private func read(_ job: Job) {
        guard let reader = job.reader, let start = texts[job.id]?.position else { return }
        fly(job) { back in
            files.async {
                let wanted = Cutter.block + Cutter.tail
                let more = Result { try job.rest.count < wanted ? reader.read(wanted - job.rest.count) : [] }
                DispatchQueue.main.async {
                    back { [self] in
                        guard case .success(let more) = more else { pause(.damaged); return }
                        job.rest += more
                        let last = job.rest.count < wanted
                        guard !job.rest.isEmpty else {
                            change(job.id) { $0.complete = true; $0.length = start }
                            keep(job)
                            return
                        }
                        let pieces = job.cutter.cut(job.rest, last: last), end = pieces.last?.to ?? job.rest.count
                        job.pending = pieces.map { (start + $0.from, start + $0.to, $0.sound ? Array(job.rest[$0.from..<$0.to]) : []) }
                        // The second pass covers the same stretch as the pieces that will be kept.
                        let sound = pieces.filter(\.sound)
                        job.audio = sound.isEmpty ? [] : Array(job.rest[sound[0].from..<sound.last!.to])
                        job.block = nil
                        job.rest.removeFirst(end)
                    }
                }
            }
        }
    }

    private func again(_ place: Place, _ job: Job, _ model: SpeechModel, _ one: Transcript, _ host: Host) {
        guard one.blocks.indices.contains(place.block), one.blocks[place.block].pieces.indices.contains(place.piece) else {
            retrying.removeAll { $0 == place }
            step()
            return
        }
        let old = one.blocks[place.block].pieces[place.piece]
        fly(job) { back in
            audio(job, old.from, old.to) { found in
                guard let found, !found.isEmpty else { back { [self] in retrying.removeAll { $0 == place }; if selected == job.id { notice = .text(L("找不到原来的音频，不能重试。")) } }; return }
                host.recognize(found, model) { heard in
                    back { [self] in
                        if heard == .stopped { return }
                        retrying.removeAll { $0 == place }
                        guard texts[job.id]?.blocks[place.block].pieces[place.piece] == old, case .text(let text, let partial) = heard, !partial || old.mark != .partial else {
                            if selected == job.id { notice = .text(L("还是没有转出来。")) }
                            return
                        }
                        change(job.id) {
                            $0.blocks[place.block].pieces[place.piece].text = singleLine(text)
                            $0.blocks[place.block].pieces[place.piece].mark = partial ? .partial : nil
                            $0.blocks[place.block].stops = [:]
                            $0.blocks[place.block].tidy = false
                        }
                        job.tried.remove(place.block)
                        refresh(place.block, job)
                        keep(job)
                    }
                }
            }
        }
    }

    // MARK: With a service

    /// Reads ahead, keeps a few stretches on their way and writes the answers in their order.
    private func stream(_ job: Job, _ service: OnlineService, _ one: Transcript, _ host: Host) {
        guard let sender = job.sender else {
            guard !job.asking else { return }
            job.asking = true
            // Once for each file, because the system may ask the user.
            host.key(service) { [weak self] key in
                guard let self, self.job === job else { return }
                guard let key else { self.halt(job, .noKey); return }
                job.sender = AudioSender(send: { host.send($0, service, key, $1) }, changed: { [weak self] in if self?.job === job { self?.step() } })
                self.step()
            }
            return
        }
        for place in retrying where place.id == job.id && !job.sent.contains(place) {
            guard one.blocks.indices.contains(place.block), one.blocks[place.block].pieces.indices.contains(place.piece) else { retrying.removeAll { $0 == place }; continue }
            let piece = one.blocks[place.block].pieces[place.piece]
            job.sent.insert(place)
            sender.add(.init(place, piece) { [weak self] done in self?.audio(job, piece.from, piece.to, done) })
        }
        let ready = sender.take()
        if !ready.isEmpty {
            for part in ready { put(part, job) }
            keep(job)
            return
        }
        if let problem = sender.problem {
            // Those on their way are paid for, so they are waited for.
            if sender.idle { halt(job, problem) }
            return
        }
        sender.go()
        if !job.only, !job.ended, sender.room { ahead(job, sender); return }
        guard sender.parts.isEmpty else { return }
        if job.broken { pause(.damaged); return }
        guard !job.only, !one.complete else { finish(job); return }
        change(job.id) { $0.complete = true; $0.length = job.at }
        keep(job)
    }

    /// The next stretch up to a pause, sent as one. The local engine needs shorter ones, a service would only take longer.
    private func ahead(_ job: Job, _ sender: AudioSender) {
        guard let reader = job.reader else { return }
        fly(job) { back in
            files.async {
                let wanted = Cutter.block + Cutter.tail
                let more = Result { try job.rest.count < wanted ? reader.read(wanted - job.rest.count) : [] }
                DispatchQueue.main.async {
                    back { [self] in
                        guard case .success(let more) = more else { job.ended = true; job.broken = true; return }
                        job.rest += more
                        guard !job.rest.isEmpty else { job.ended = true; return }
                        let pieces = job.cutter.cut(job.rest, last: job.rest.count < wanted), end = pieces.last?.to ?? job.rest.count, sound = pieces.filter(\.sound)
                        let from = sound.first?.from ?? 0, to = sound.last?.to ?? end
                        sender.add(.init(from: job.at + from, to: job.at + to, end: job.at + end, audio: sound.isEmpty ? [] : Array(job.rest[from..<to])))
                        job.at += end
                        job.rest.removeFirst(end)
                    }
                }
            }
        }
    }

    private func put(_ part: AudioSender.Part, _ job: Job) {
        var piece = Transcript.Piece(from: part.from, to: part.to, text: "", mark: .failed)
        if case .text(let text)? = part.answer {
            let text = singleLine(text), words = hasWords(text)
            piece.text = words ? simplified(text) : ""
            piece.mark = words ? nil : .empty
        }
        guard let place = part.place else {
            change(job.id) { one in
                if part.answer != .silent { one.blocks.append(.init(pieces: [piece], tidy: true)) }
                one.position = part.end
            }
            if part.answer != .silent { refresh(texts[job.id]!.blocks.count - 1, job) }
            return
        }
        retrying.removeAll { $0 == place }
        job.sent.remove(place)
        guard piece.mark != .failed else {
            if job.only, selected == job.id { notice = .text(part.answer == .lost ? L("找不到原来的音频，不能重试。") : L("还是没有转出来。")) }
            return
        }
        change(job.id) { $0.blocks[place.block].pieces[place.piece] = piece }
        refresh(place.block, job)
    }

    /// What arrived behind a missing stretch is kept, and the missing one is marked. At the end nothing is marked: it is simply still to come.
    private func collect(_ parts: [AudioSender.Part], _ job: Job) {
        for part in parts where part.place != nil && part.answer != nil { put(part, job) }
        let new = parts.filter { $0.place == nil }
        if let last = new.lastIndex(where: { if case .text? = $0.answer { return true } else { return false } }) { new[...last].forEach { put($0, job) } }
        guard !job.only, texts[job.id]?.complete == false else { return }
        change(job.id) { one in
            while let last = one.blocks.last?.pieces.first, last.mark == .failed {
                one.position = last.from
                one.blocks.removeLast()
            }
        }
    }
    private func halt(_ job: Job, _ problem: OnlineProblem) {
        keyed[job.id] = host?.keys()
        let whole = texts[job.id]?.complete == true
        if selected == job.id, job.only || whole, let service = job.service { notice = .text(problem.stops(service)) }
        pause(.engine, problem)
    }

    // MARK: The dictionary

    /// The user selected a word that was heard wrongly.
    func offer(_ id: UUID, _ row: TranscriptRow, _ selection: NSRange) {
        guard let host, let one = texts[id] else { return }
        review = nil
        notice = nil
        let rules = host.rules()
        guard rules.useDictionary else { notice = .off; return }
        guard let range = row.recognized(selection) else { notice = .text(L("这里已经被词条改过。请在设置的“词库”里改原来的词条。")); return }
        let heard = singleLine((row.raw as NSString).substring(with: range))
        guard heard.count > 1 else { notice = .text(L("只选了一个字，容易误改。请多选一两个字。")); return }
        guard !heard.contains(where: { "，。？！,?!；;：:、".contains($0) }) else { notice = .text(L("请只选写错的词，不要带标点。")); return }
        if let known = rules.phrases.first(where: { $0.heard.lowercased() == heard.lowercased() }) {
            notice = .text(known.enabled ? L("词库里已有这个词条。可以点右键“重新套用词库”。") : L("词库里已有这个词条，但没有启用。"))
            return
        }
        let phrase = Phrase(heard: heard, written: "…")
        guard Transcript.rules([phrase] + one.terms).entries(in: row.raw).contains(where: { $0.term == phrase.id && NSIntersectionRange($0.range, range).length > 0 }) else {
            notice = .text(L("网址、路径和长词的一部分不能替换。"))
            return
        }
        review = Review(id: id, kind: .add, phrase: Phrase(id: phrase.id, heard: heard, written: ""))
        reconsider()
    }
    func reapply(_ id: UUID) {
        guard let host, let one = texts[id] else { return }
        notice = nil
        review = nil
        guard host.rules().useDictionary else { notice = .off; return }
        let changes = one.changes(to: one.used(host.rules()))
        if changes.isEmpty { notice = .text(L("和现在的词库一致，没有要改的。")) } else { review = Review(id: id, kind: .reapply, changes: changes) }
    }
    /// What would be written, from the dictionary and the text of this moment.
    private func outcome(_ review: Review) -> (terms: [Phrase], changes: [Transcript.Change])? {
        guard let host, let one = texts[review.id] else { return nil }
        var terms = review.kind == .add ? one.terms : one.used(host.rules())
        if review.kind == .add {
            var phrase = review.phrase
            phrase.written = singleLine(phrase.written)
            if phrase.written.isEmpty { phrase.written = "…" }
            terms.insert(phrase, at: 0)
        }
        return (terms, one.changes(to: terms))
    }
    func write(_ text: String) { review?.phrase.written = text; reconsider() }
    private func reconsider() {
        guard let now = review, let next = outcome(now) else { return }
        review?.changes = next.changes
        review?.moved = false
        review?.problem = nil
    }
    func confirm() {
        guard let now = review, let host, let next = outcome(now) else { return }
        guard next.changes == now.changes else { review?.changes = next.changes; review?.moved = true; return }
        if now.kind == .add {
            var phrase = now.phrase
            phrase.written = singleLine(phrase.written)
            let rules = host.rules()
            guard rules.useDictionary else { review = nil; notice = .off; return }
            if let problem = rules.problem(phrase) { review?.problem = problem; return }
            guard rules.phrases.count < Self.limit else { review?.problem = L("词库最多 %@ 条，请先删除一些词条。", String(Self.limit)); return }
            guard host.add(phrase) else { review?.problem = L("词库没有存上，这份也没有改动。"); return }
            if job?.id == now.id { job?.rules.phrases.insert(phrase, at: 0) }
        }
        review = nil
        put(next.terms, now, count: next.changes.count)
    }
    static let limit = 5000
    private func put(_ terms: [Phrase], _ review: Review, count: Int) {
        let old = texts[review.id]?.terms ?? []
        change(review.id) { $0.terms = terms }
        save(review.id) { [self] ok in
            if ok {
                if review.kind == .resume { queue(review.id) } else if selected == review.id { notice = .saved(count) }
            } else {
                // The entry is in the dictionary, the text on the page is as it is in the file.
                change(review.id) { $0.terms = old }
                unsaved.remove(review.id)
                if review.kind == .resume { notice = .text(L("没有存上，请检查磁盘空间。")); return }
                waitingTerms[review.id] = terms
                if selected == review.id { notice = .kept(review.kind == .add ? review.phrase.written : "") }
            }
        }
    }
    /// Only this text. The entry is already in the dictionary.
    func applyAgain(_ id: UUID) {
        guard let terms = waitingTerms.removeValue(forKey: id), let one = texts[id] else { return }
        put(terms, Review(id: id, kind: .reapply), count: one.changes(to: terms).count)
    }

    // MARK: Quitting

    /// Everything finished is in its file afterwards, except what is in `unsaved`.
    func shutdown(_ done: @escaping () -> Void) {
        closed = true
        host?.cancel()
        store.flush(done)
    }
    /// The user stays.
    func reopen() {
        guard closed else { return }
        closed = false
        if beginning, let id = active {
            beginning = false
            active = nil
            if item(id)?.status == .running { change(id) { $0.status = .queued } }
        }
        if job != nil { step() } else { next() }
    }
}
