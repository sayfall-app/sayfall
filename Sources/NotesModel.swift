import Combine
import Foundation

/// A note that is not in a file yet, or whose text could not go back there. In memory only.
struct NoteDraft: Identifiable, Equatable {
    enum State: Equatable { case saving, failed(NoteFailure) }
    /// Where the text comes from: a recording, an edit that could not be saved, a deletion that could not be undone.
    enum Origin { case spoken, edited, deleted }
    let id = UUID()
    var origin = Origin.spoken
    var folder: URL
    var date: String
    var note: NoteText
    var state = State.saving
    var attempt: NoteFiles.Attempt?
    /// Only the user can tell whether the text belongs at the end of the file.
    var asks: Bool { origin != .spoken || state == .failed(.unsure) }
}

/// Everything the notes window shows. Main thread only, files are read and written on the queue of `NoteFiles`.
final class NotesModel: ObservableObject {
    struct Day: Equatable, Identifiable {
        var date: String
        /// nil when the file cannot be read as text.
        var count: Int?
        var id: String { date }
    }
    private let defaults: UserDefaults
    private let files: NoteFiles
    /// Replaced in tests.
    var clock: () -> Date = { Date() }

    @Published private(set) var enabled: Bool
    @Published private(set) var folder: URL?
    /// Newest first, today always included.
    @Published private(set) var days = [Day]()
    @Published private(set) var missing = false
    @Published private(set) var selected = ""
    @Published private(set) var day: NoteDay?
    @Published private(set) var unreadable = false
    @Published private(set) var drafts = [NoteDraft]()
    @Published private(set) var removed = [RemovedNote]()

    @Published private(set) var editing: Int?
    @Published var text = ""
    @Published private(set) var problem: NoteFailure?
    private var original = ""
    private var saving = false
    private var waiting = [(asks: Bool, done: (Bool) -> Void)]()
    /// The user emptied the text and pressed Return. Only then is there a question.
    @Published private(set) var emptied = false
    /// The line that keeps the text from being saved.
    @Published private(set) var flaw: Int?
    /// Where the click was that opened the edit, from the top left of the window. The field takes it once.
    var clicked: CGPoint?
    /// Text still being composed goes into `text` first. Set by the field.
    var compose: (() -> Void)?

    @Published var query = "" { didSet { if query != oldValue { search() } } }
    @Published private(set) var hits = [NoteHit]()
    @Published private(set) var searching = false
    @Published private(set) var skipped = 0
    /// The note to scroll to and mark after a search.
    @Published private(set) var target: NoteHit?
    private var searches = 0
    private var loads = 0
    /// Counts the notes that arrived on the shown day, so the window can scroll to them.
    @Published private(set) var arrived = 0
    private var pause: DispatchWorkItem?
    static var delay = 0.25

    /// The window follows what is recorded, the menu and capsule are the app's.
    var onEnabled: ((Bool) -> Void)?

    init(_ defaults: UserDefaults, files: NoteFiles = .shared) {
        self.defaults = defaults
        self.files = files
        folder = defaults.string(forKey: "notesFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
        enabled = defaults.bool(forKey: "notesEnabled") && defaults.string(forKey: "notesFolder") != nil
        selected = today
    }

    var today: String { NoteDate.day(clock()) }
    static var suggested: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(L("Sayfall 笔记"), isDirectory: true) }
    /// The path as people read it, with a name for the home folder.
    static func shown(_ folder: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.pathComponents, all = folder.pathComponents
        guard all.starts(with: home) else { return folder.path }
        return ([L("个人文件夹")] + all.dropFirst(home.count)).joined(separator: " / ")
    }
    /// The note the keyboard is on, for ⌘C.
    var focused: Int?
    var unsaved: Bool { !drafts.isEmpty || dirty }
    var dirty: Bool { editing != nil && text != original }

    // MARK: On, off and where

    /// Creates the folder the user has just agreed to.
    func enable(_ url: URL) -> Bool {
        do {
            if !NoteFiles.isFolder(url) {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
        } catch { return false }
        use(url)
        guard !enabled else { return true }
        enabled = true
        defaults.set(true, forKey: "notesEnabled")
        onEnabled?(true)
        return true
    }
    func disable() {
        guard enabled else { return }
        finish { [self] done in
            guard done else { return }
            enabled = false
            defaults.set(false, forKey: "notesEnabled")
            onEnabled?(false)
        }
    }
    /// Old files stay where they are and are no longer shown.
    func move(to url: URL, done: @escaping (Bool) -> Void = { _ in }) {
        finish { [self] saved in
            if saved { use(url) }
            done(saved)
        }
    }
    private func use(_ url: URL) {
        guard url != folder else { return refresh() }
        folder = url
        defaults.set(url.path, forKey: "notesFolder")
        query = ""
        removed = []
        days = []
        day = nil
        selected = today
        refresh()
    }

    // MARK: Reading

    /// Reads the folder again. An open edit keeps the text it started from.
    func refresh() {
        guard enabled || folder != nil, let folder else { return }
        if selected.isEmpty { selected = today }
        loads += 1
        let load = loads, selected = selected, today = today
        files.queue.async { [weak self, files] in
            let names = try? NoteFiles.days(folder)
            let open = Result { try NoteFiles.read(folder, selected) }
            let shown = (try? open.get()).flatMap { $0 }.flatMap { NoteDay($0, date: selected) }
            var bad = false
            switch open {
            case .success(let data): bad = data != nil && shown == nil
            case .failure(let error): bad = error as? NoteFailure == .unreadable
            }
            let days = (names ?? []).compactMap { name -> Day? in
                let found = files.count(folder, name)
                // Nothing left after the last note was deleted.
                return found.empty && name != selected ? nil : Day(date: name, count: found.count)
            }
            DispatchQueue.main.async {
                guard let self, self.loads == load, self.folder == folder else { return }
                self.missing = names == nil
                self.days = days.contains { $0.date == today } ? days : (days + [Day(date: today, count: 0)]).sorted { $0.date > $1.date }
                guard self.selected == selected, self.editing == nil else { return }
                self.unreadable = bad
                if self.day != shown { self.day = shown }
            }
        }
    }

    func select(_ date: String, hit: NoteHit? = nil) {
        finish { [self] done in
            guard done else { return }
            target = hit
            if hit == nil { query = "" }
            if date != selected {
                selected = date
                day = nil
                unreadable = false
            }
            refresh()
        }
    }
    func clearTarget() { target = nil }

    // MARK: Adding

    /// The place and time are those of the start of the recording.
    func add(_ body: String, incomplete: Bool, folder: URL, started: Date, done: @escaping (NoteFailure?) -> Void) {
        let note = NoteText(time: NoteDate.time(started), label: incomplete ? L("不完整") : nil, body: body)
        let draft = NoteDraft(folder: folder, date: NoteDate.day(started), note: note)
        drafts.append(draft)
        write(draft, done: done)
    }

    /// `force`: the user has looked at the file and wants the text at its end.
    func retry(_ id: UUID, force: Bool = false, here: Bool = false, done: @escaping (NoteFailure?) -> Void = { _ in }) {
        guard let index = drafts.firstIndex(where: { $0.id == id }), drafts[index].state != .saving else { return }
        if here, let folder { drafts[index].folder = folder; drafts[index].attempt = nil }
        drafts[index].state = .saving
        write(drafts[index], force: force || here, done: done)
    }
    func discard(_ id: UUID) { drafts.removeAll { $0.id == id && $0.state != .saving } }

    private func write(_ draft: NoteDraft, force: Bool = false, done: @escaping (NoteFailure?) -> Void) {
        files.queue.async { [files] in
            var attempt = draft.attempt
            let result = Result { try files.add(draft.note, to: draft.folder, date: draft.date, earlier: draft.attempt, force: force, attempt: &attempt) }
            DispatchQueue.main.async { [self] in
                switch result {
                case .success(let change):
                    drafts.removeAll { $0.id == draft.id }
                    if draft.folder == folder { grew(draft.date, change) }
                    done(nil)
                case .failure(let error):
                    let failure = error as? NoteFailure ?? .write
                    if let index = drafts.firstIndex(where: { $0.id == draft.id }) {
                        drafts[index].state = .failed(failure)
                        drafts[index].attempt = failure == .unsure ? attempt : nil
                    }
                    done(failure)
                }
            }
        }
    }

    /// A note was added at the end, so an open edit further up can go on.
    private func grew(_ date: String, _ change: NoteFiles.Change) {
        if editing != nil, date == selected, day?.data == change.old { day = NoteDay(change.new, date: date) }
        // A new note is what the user wants to see, unless they are looking at something else.
        if editing == nil, query.isEmpty, date == today, selected != date, !days.contains(where: { $0.date == selected && $0.count ?? 1 > 0 }) { selected = date }
        if editing == nil, date == selected { arrived += 1 }
        refresh()
    }

    // MARK: Editing

    func edit(_ index: Int, at point: CGPoint? = nil) {
        guard editing != index else { return }
        // The first save may move nothing, but the day has to be the one shown.
        finish { [self] done in
            guard done, let day, day.entries.indices.contains(index) else { return }
            query = ""
            target = nil
            original = day.entries[index].body
            text = original
            problem = nil
            flaw = nil
            clicked = point
            editing = index
        }
    }
    func cancelEdit() {
        guard !saving else { return }
        leave()
        refresh()
    }
    private func leave() {
        editing = nil
        problem = nil
        flaw = nil
        emptied = false
        compose = nil
    }

    func typed(_ new: String) {
        text = new
        if flaw != nil { flaw = nil }
    }

    /// Return and ⌘S.
    func submit() { finish(asks: true) { _ in } }
    /// The field of a note lost the keyboard. The question about an empty note must not end the edit.
    func left(_ index: Int) { if editing == index, !emptied { finish() } }

    /// Saves an open edit. `done` gets false when it could not be saved and is still open.
    func finish(_ done: @escaping (Bool) -> Void = { _ in }) { finish(asks: false, done) }
    private func finish(asks: Bool, _ done: @escaping (Bool) -> Void) {
        guard editing != nil else { return done(true) }
        compose?()
        guard let editing, let day, let folder else { return done(true) }
        if saving { waiting.append((asks, done)); return }
        guard text != original else {
            leave()
            refresh()
            return done(true)
        }
        if NoteDay.blank(text) {
            if NoteDay.blank(original) { /* Nothing to lose and nothing to write. */ }
            else if asks { emptied = true; return done(false) }
            else { say(.kept) }
            leave()
            refresh()
            return done(true)
        }
        flaw = NoteDay.flaw(text)?.line
        saving = true
        waiting.append((asks, done))
        let body = text, date = selected
        change(date, base: day.data, { try $0.editing(editing, body: body) }) { [self] result in
            var ok = false
            switch result {
            case .success(let change):
                shift(date, folder, change, at: day.entries[editing].range.lowerBound)
                self.day = NoteDay(change.new, date: date)
                // Typed on while the file was being written.
                if text == body { leave(); ok = true } else { original = body; problem = nil }
                refresh()
            case .failure(let failure): problem = failure
            }
            resume(ok)
        }
    }
    /// Answers everyone who waited for a write. What was typed meanwhile is saved first, with one question at most.
    private func resume(_ ok: Bool) {
        saving = false
        let calls = waiting
        waiting = []
        guard !calls.isEmpty else { return }
        let all = { (ok: Bool) in calls.forEach { $0.done(ok) } }
        if editing != nil, problem == nil { finish(asks: calls.allSatisfy(\.asks), all) } else { all(ok) }
    }

    /// Back to the empty text, where ⌘Z still works.
    func keepEmptied() { emptied = false }
    /// The user confirmed. The edit stays open when the file cannot be written.
    func removeEmptied() {
        guard emptied, !saving, let editing, let day, let folder, day.entries.indices.contains(editing) else { return }
        emptied = false
        saving = true
        let entry = day.entries[editing], date = selected
        var gone: RemovedNote?
        change(date, base: day.data, { now in
            let cut = now.removing(editing)
            gone = RemovedNote(folder: folder, date: date, bytes: cut.bytes, offset: cut.offset, before: now.data, base: cut.data,
                               note: NoteText(time: entry.time, label: entry.label, body: entry.body))
            return cut.data
        }) { [self] result in
            switch result {
            case .success(let change):
                if let gone { removed.append(gone) }
                self.day = NoteDay(change.new, date: date)
                leave()
                refresh()
            case .failure(let failure): problem = failure
            }
            resume(result.isDone)
        }
    }

    /// After another program changed the file. The text of the user stays, as a draft.
    func reload() {
        guard let editing, let folder, !saving else { return }
        compose?()
        if dirty, !NoteDay.blank(text) { keep(NoteText(time: day?.entries[editing].time ?? "", label: day?.entries[editing].label, body: text), folder, selected, .edited) }
        leave()
        refresh()
    }
    private func keep(_ note: NoteText, _ folder: URL, _ date: String, _ origin: NoteDraft.Origin) {
        var draft = NoteDraft(origin: origin, folder: folder, date: date, note: note)
        draft.state = .failed(problem ?? .changed)
        drafts.append(draft)
    }

    /// Waits for everything that is being written.
    func settle(_ done: @escaping () -> Void) {
        finish { [files] _ in files.queue.async { DispatchQueue.main.async(execute: done) } }
    }

    /// The window goes away. Text that cannot be saved stays as a draft.
    func close() {
        finish { [self] done in
            if !done { reload() }
            removed = []
            query = ""
            target = nil
        }
    }

    func complete(_ index: Int) {
        act(on: index) { now in
            guard let new = now.completing(index) else { throw NoteFailure.unclosed }
            return new
        }
    }
    /// One box at a time, so a second click cannot act on what the first one changes.
    @Published private(set) var ticking = false
    func tick(_ index: Int, line: Int, done: Bool) {
        guard !ticking else { return }
        ticking = true
        act(on: index, { now in
            guard let new = now.ticking(index, line: line, done: done) else { throw NoteFailure.changed }
            return new
        }) { [self] in ticking = false }
    }
    private func act(on index: Int, _ make: @escaping (NoteDay) throws -> Data, ended: @escaping () -> Void = {}) {
        guard let shown = day, shown.entries.indices.contains(index) else { return ended() }
        let entry = shown.entries[index]
        finish { [self] done in
            // Saving an edit of another note may have moved this one, not renumbered it.
            guard done, let day, let folder, day.entries.indices.contains(index), day.entries[index].body == entry.body,
                  day.entries[index].time == entry.time else { return ended() }
            let date = selected
            change(date, base: day.data, make) { [self] result in
                switch result {
                case .success(let change):
                    shift(date, folder, change, at: day.entries[index].range.lowerBound)
                    if self.day?.data == day.data, selected == date { self.day = NoteDay(change.new, date: date) }
                case .failure(let failure): notice = failure
                }
                refresh()
                ended()
            }
        }
    }
    /// An action that was not an edit has failed. Nothing was changed.
    @Published var notice: NoteFailure?
    /// A word at the bottom for a moment. Saying it again keeps it longer.
    enum Toast { case copied, kept }
    @Published private(set) var toast: Toast?
    private var toasts = 0
    private func say(_ word: Toast?) {
        toasts += 1
        toast = word
        let mine = toasts
        DispatchQueue.main.asyncAfter(deadline: .now() + (word == .kept ? 2.5 : 1.5)) { [weak self] in if self?.toasts == mine { self?.toast = nil } }
    }
    func copied(_ done: Bool) {
        say(done ? .copied : nil)
        notice = done ? nil : .copy
    }

    // MARK: Deleting

    /// Never the note that is being edited. Its text would be lost if the file could not be written.
    func remove(_ index: Int) {
        guard editing != index, let folder, let shown = day, shown.entries.indices.contains(index) else { return }
        let entry = shown.entries[index], date = selected
        var gone: RemovedNote?
        finish { [self] done in
            guard done, let day, day.entries.indices.contains(index), day.entries[index].body == entry.body, day.entries[index].time == entry.time else { return }
            change(date, base: day.data, { now in
                let cut = now.removing(index)
                gone = RemovedNote(folder: folder, date: date, bytes: cut.bytes, offset: cut.offset, before: now.data, base: cut.data,
                                   note: NoteText(time: entry.time, label: entry.label, body: entry.body))
                return cut.data
            }) { [self] result in
                switch result {
                case .success: if let gone { removed.append(gone) }
                case .failure(let failure): notice = failure
                }
                refresh()
            }
        }
    }

    /// Puts the last deleted note back where it was, if the file is still what the deletion left.
    func undo() {
        guard let last = removed.last else { return }
        finish { [self] done in
            guard done, removed.last == last else { return }
            removed.removeLast()
            files.queue.async { [files] in
                let result = Result { try files.change(last.folder, last.date, base: last.base) { last.restored(in: $0) } }
                DispatchQueue.main.async { [self] in
                    switch result {
                    case .success(let change):
                        // The deletion before this one can follow, the file is again what it left.
                        if let index = removed.lastIndex(where: { $0.date == last.date && $0.folder == last.folder }),
                           last.before.starts(with: removed[index].base) { removed[index].base = change.new }
                        if last.folder == folder, selected != last.date { select(last.date) } else { refresh() }
                    case .failure: keep(last.note, last.folder, last.date, .deleted)
                    }
                }
            }
        }
    }

    /// Another change by the user moves the place of the last deletion.
    private func shift(_ date: String, _ folder: URL, _ change: NoteFiles.Change, at start: Int) {
        guard let index = removed.lastIndex(where: { $0.date == date && $0.folder == folder }), let old = change.old,
              old.starts(with: removed[index].base) else { return }
        if start < removed[index].offset { removed[index].offset += change.new.count - old.count }
        removed[index].base = change.new
    }

    private func change(_ date: String, base: Data, _ make: @escaping (NoteDay) throws -> Data, done: @escaping (Result<NoteFiles.Change, NoteFailure>) -> Void) {
        guard let folder else { return done(.failure(.folder)) }
        files.queue.async { [files] in
            let result = Result { try files.change(folder, date, base: base, make) }.mapError { $0 as? NoteFailure ?? .write }
            DispatchQueue.main.async { done(result) }
        }
    }

    // MARK: Searching

    private func search() {
        searches += 1
        pause?.cancel()
        target = nil
        hits = []
        skipped = 0
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let folder else { searching = false; return }
        searching = true
        let search = searches
        let work = DispatchWorkItem { [weak self] in self?.look(for: words, in: folder, search) }
        pause = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay, execute: work)
    }

    private func look(for words: String, in folder: URL, _ search: Int) {
        // Its own queue, so saving a note never waits for a search.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var found = [NoteHit](), bad = 0
            var lost = false
            /// False when nobody waits for the result any more.
            func show(_ last: Bool) -> Bool {
                DispatchQueue.main.sync {
                    guard let self, self.searches == search else { return false }
                    self.hits = found
                    self.skipped = bad
                    if last { self.searching = false; self.missing = lost }
                    return true
                }
            }
            do {
                for (index, date) in try NoteFiles.days(folder).enumerated() {
                    if index % 60 == 59, !show(false) { return }
                    guard let data = (try? NoteFiles.read(folder, date)).flatMap({ $0 }), let day = NoteDay(data, date: date) else { bad += 1; continue }
                    found += NoteSearch.hits(words, in: day, date: date)
                    if found.count >= NoteSearch.limit { found = Array(found.prefix(NoteSearch.limit)); break }
                }
            } catch { lost = true }
            _ = show(true)
        }
    }
}

private extension Result {
    var isDone: Bool { if case .success = self { return true } else { return false } }
}
