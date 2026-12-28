import Foundation

/// One Markdown file per day, and what one of its notes covers. Works on bytes, so everything outside of an edit stays as it was.
struct NoteDay: Equatable {
    struct Entry: Equatable {
        var time: String
        /// What follows the time in the heading, such as the mark for an incomplete note.
        var label: String?
        /// From the heading to the next one or the end of the file.
        var range: Range<Int>
        var heading: Range<Int>
        /// The text without the empty lines around it.
        var core: Range<Int>
        var body: String
        var incomplete: Bool { label.map(NoteDay.incompleteLabels.contains) ?? false }
    }
    let data: Data
    let entries: [Entry]
    /// Text before the first note, without the title Sayfall writes. Shown, never edited.
    let preface: String

    /// Every interface language, because the language may have been changed since.
    static let incompleteLabels = Set(L10n.table["不完整"] ?? ["不完整"])

    /// nil when the file is not UTF-8.
    init?(_ data: Data, date: String) {
        guard String(data: data, encoding: .utf8) != nil else { return nil }
        let bytes = [UInt8](data)
        func text(_ range: Range<Int>) -> String {
            String(decoding: bytes[range], as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        }
        var heads = [(time: String, label: String?, range: Range<Int>)]()
        var fence: (mark: UInt8, count: Int)?
        var start = 0
        while start < bytes.count {
            var next = start
            while next < bytes.count, bytes[next] != 10 { next += 1 }
            var end = next
            if end > start, bytes[end - 1] == 13 { end -= 1 }
            next = min(next + 1, bytes.count)
            let line = bytes[start..<end]
            if let open = fence {
                if let mark = Self.fence(line), mark.mark == open.mark, mark.count >= open.count, mark.bare { fence = nil }
            } else if let mark = Self.fence(line) {
                fence = (mark.mark, mark.count)
            } else if let head = Self.heading(String(decoding: line, as: UTF8.self)) {
                heads.append((head.time, head.label, start..<next))
            }
            start = next
        }
        /// Whole empty lines go, the indentation of the first line stays.
        func core(_ range: Range<Int>) -> Range<Int> {
            var low = range.lowerBound, high = range.upperBound, at = low
            while at < high, [9, 10, 13, 32].contains(bytes[at]) { at += 1; if bytes[at - 1] == 10 { low = at } }
            if at == high { return range.lowerBound..<range.lowerBound }
            while high > low, [9, 10, 13, 32].contains(bytes[high - 1]) { high -= 1 }
            return low..<high
        }
        entries = heads.indices.map { i in
            let head = heads[i], end = i + 1 < heads.count ? heads[i + 1].range.lowerBound : bytes.count
            let inside = core(head.range.upperBound..<end)
            return Entry(time: head.time, label: head.label, range: head.range.lowerBound..<end, heading: head.range, core: inside, body: text(inside))
        }
        var before = text(core(0..<(heads.first?.range.lowerBound ?? bytes.count)))
        if before.hasPrefix("\u{FEFF}") { before.removeFirst() }
        if before == "# " + date { before = "" }
        else if before.hasPrefix("# " + date + "\n") { before = String(before.dropFirst(date.count + 3)).trimmingCharacters(in: .newlines) }
        preface = before
        self.data = data
    }

    /// Also used to show a note, so that both agree on what is code.
    static func fence(_ line: ArraySlice<UInt8>) -> (mark: UInt8, count: Int, bare: Bool)? {
        let rest = line.drop { $0 == 32 }
        guard rest.startIndex - line.startIndex <= 3, let mark = rest.first, mark == 96 || mark == 126 else { return nil }
        let count = rest.prefix { $0 == mark }.count
        let info = rest.dropFirst(count)
        guard count >= 3, mark == 126 || !info.contains(96) else { return nil }
        return (mark, count, info.allSatisfy { $0 == 32 || $0 == 9 })
    }

    private static func heading(_ line: String) -> (time: String, label: String?)? {
        guard line.hasPrefix("## "), let match = line.wholeMatch(of: #/## ((?:[01][0-9]|2[0-3]):[0-5][0-9])(?: · (.*?))?[ \t]*/#) else { return nil }
        let label = match.2.map(String.init) ?? ""
        return (String(match.1), label.isEmpty ? nil : label)
    }

    private var newline: String {
        guard let first = data.firstIndex(of: 10), first > data.startIndex, data[first - 1] == 13 else { return "\n" }
        return "\r\n"
    }

    // MARK: Changes. Each returns the whole new file, or nil when the result would not read back as intended.

    static func adding(_ note: NoteText, to data: Data?, date: String) -> Data? {
        let old = data ?? Data()
        guard let day = NoteDay(old, date: date) else { return nil }
        let eol = day.newline
        var new = old
        if old.isEmpty { new.append(contentsOf: ("# " + date + eol + eol).utf8) }
        else if old.last != 10 { new.append(contentsOf: (eol + eol).utf8) }
        else if !(old.suffix(2) == Data([10, 10]) || old.suffix(4) == Data([13, 10, 13, 10])) { new.append(contentsOf: eol.utf8) }
        let body = trimmed(note.body)
        let head = "## " + note.time + (note.label.map { " · " + $0 } ?? "")
        let written = [head, "", body.replacingOccurrences(of: "\n", with: eol), ""].joined(separator: eol)
        new.append(contentsOf: written.utf8)
        // An open code block at the end would swallow the note.
        guard let result = NoteDay(new, date: date), result.entries.count == day.entries.count + 1,
              Array(result.entries.prefix(day.entries.count)).map(\.time) == day.entries.map(\.time),
              result.entries[day.entries.count].time == note.time, result.entries[day.entries.count].label == note.label else { return nil }
        return new
    }

    static func blank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    /// The first line of a text that would start another note, or hide the notes after it.
    static func flaw(_ body: String) -> (failure: NoteFailure, line: Int)? {
        var fence: (mark: UInt8, count: Int, line: Int)?
        for (index, text) in body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").enumerated() {
            let mark = Self.fence(ArraySlice(text.utf8))
            if let open = fence {
                if let mark, mark.mark == open.mark, mark.count >= open.count, mark.bare { fence = nil }
            } else if let mark { fence = (mark.mark, mark.count, index) }
            else if heading(text) != nil { return (.heading, index) }
        }
        return fence.map { (.unclosed, $0.line) }
    }

    /// Lines that did not change keep their bytes, also between two changes.
    func editing(_ index: Int, body: String) throws -> Data {
        let entry = entries[index], text = Self.trimmed(body)
        if Self.blank(text) {
            guard entry.core.isEmpty else { throw NoteFailure.blank }
            return data
        }
        if let flaw = Self.flaw(text) { throw flaw.failure }
        let new: Data
        if entry.core.isEmpty {
            let eol = newline, at = entry.heading.upperBound
            let written = (data[entry.heading].last == 10 ? "" : eol) + eol + text.replacingOccurrences(of: "\n", with: eol) + eol
            new = replacing(at..<at, Data(written.utf8))
        } else { new = replacing(entry.core, merged(entry.core, text)) }
        guard let result = keeping(new, except: index) else { throw NoteFailure.unclosed }
        return result
    }

    private func merged(_ core: Range<Int>, _ text: String) -> Data {
        var old = [(text: [UInt8], end: [UInt8])]()
        for line in data[core].split(separator: 10, omittingEmptySubsequences: false) {
            old.append(line.last == 13 ? (Array(line.dropLast()), [13, 10]) : (Array(line), [10]))
        }
        // The last line has no end inside of the note.
        let last = old.count - 1
        if old[last].end.count == 2 { old[last].text.append(13) }
        old[last].end = []
        let new = text.utf8.split(separator: 10, omittingEmptySubsequences: false).map(Array.init)
        var top = 0, bottom = 0
        while top < min(old.count, new.count), old[top].text == new[top] { top += 1 }
        while bottom < min(old.count, new.count) - top, old[old.count - 1 - bottom].text == new[new.count - 1 - bottom] { bottom += 1 }
        /// The old line each new line was, or took the place of.
        var from = [Int?](repeating: nil, count: new.count)
        for i in 0..<top { from[i] = i }
        for i in 0..<bottom { from[new.count - 1 - i] = old.count - 1 - i }
        let before = old[top..<(old.count - bottom)].map(\.text), after = Array(new[top..<(new.count - bottom)])
        var gone = Set(before.indices), added = Set(after.indices)
        // Comparing takes too long when thousands of lines are new. Then they are matched in order.
        if before.count * after.count <= 1_000_000 {
            gone = []; added = []
            for step in after.difference(from: before) {
                switch step {
                case .remove(let i, _, _): gone.insert(i)
                case .insert(let i, _, _): added.insert(i)
                }
            }
        }
        var i = 0, j = 0
        while i < before.count || j < after.count {
            while i < before.count, j < after.count, gone.contains(i), added.contains(j) { from[top + j] = top + i; i += 1; j += 1 }
            while i < before.count, gone.contains(i) { i += 1 }
            while j < after.count, added.contains(j) { j += 1 }
            if i < before.count, j < after.count { from[top + j] = top + i; i += 1; j += 1 }
        }
        var result = Data(), end = old[0].end.isEmpty ? Array(newline.utf8) : old[0].end
        for (index, line) in new.enumerated() {
            result.append(contentsOf: line)
            if let i = from[index], !old[i].end.isEmpty { end = old[i].end }
            if index < new.count - 1 { result.append(contentsOf: end) }
        }
        return result
    }

    /// Changes the one character between the brackets. nil when that line is no longer this task.
    func ticking(_ index: Int, line: Int, done: Bool) -> Data? {
        let entry = entries[index]
        guard NoteMarkdown.blocks(entry.body).contains(where: {
            if case .task(_, done, _, line) = $0 { return true } else { return false }
        }) else { return nil }
        var at = entry.core.lowerBound
        for _ in 0..<line { guard let end = data[at..<entry.core.upperBound].firstIndex(of: 10) else { return nil }; at = end + 1 }
        guard let bracket = data[at..<entry.core.upperBound].firstIndex(of: 91), [32, 88, 120].contains(data[bracket + 1]) else { return nil }
        return keeping(replacing(bracket + 1..<bracket + 2, Data([done ? 32 : 120])), except: index)
    }

    func completing(_ index: Int) -> Data? {
        let entry = entries[index]
        let line = data[entry.heading]
        let end = line.last != 10 ? "" : line.dropLast().last == 13 ? "\r\n" : "\n"
        return keeping(replacing(entry.heading, Data(("## " + entry.time + end).utf8)), except: index)
    }

    func removing(_ index: Int) -> (data: Data, bytes: Data, offset: Int) {
        let range = entries[index].range
        return (replacing(range, Data()), Data(data[range]), range.lowerBound)
    }

    private func replacing(_ range: Range<Int>, _ bytes: Data) -> Data {
        var new = data
        new.replaceSubrange(range, with: bytes)
        return new
    }
    /// No note may appear or disappear, and the others must read as before.
    private func keeping(_ new: Data, except index: Int) -> Data? {
        guard let result = NoteDay(new, date: ""), result.entries.count == entries.count else { return nil }
        return zip(entries, result.entries).enumerated().allSatisfy { at, pair in
            pair.0.time == pair.1.time && (at == index || pair.0.label == pair.1.label && pair.0.body == pair.1.body)
        } ? new : nil
    }
    private static func trimmed(_ text: String) -> String {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        func blank(_ line: String?) -> Bool { line.map { $0.allSatisfy { " \t\r".contains($0) } } ?? false }
        while blank(lines.first) { lines.removeFirst() }
        while blank(lines.last) { lines.removeLast() }
        return lines.joined(separator: "\n")
    }
}

struct NoteText: Equatable {
    var time: String
    var label: String?
    var body: String
}

/// File names and times are always Gregorian and local, whatever the interface language is.
enum NoteDate {
    private static func formatter(_ format: String) -> DateFormatter {
        let result = DateFormatter()
        result.calendar = Calendar(identifier: .gregorian)
        result.locale = Locale(identifier: "en_US_POSIX")
        result.dateFormat = format
        result.isLenient = false
        result.timeZone = .autoupdatingCurrent
        return result
    }
    private static let days = formatter("yyyy-MM-dd"), times = formatter("HH:mm")
    static func day(_ date: Date) -> String { days.string(from: date) }
    static func time(_ date: Date) -> String { times.string(from: date) }
    static func date(_ day: String) -> Date? {
        guard day.wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) != nil else { return nil }
        return days.date(from: day)
    }
}

enum NoteFailure: Error, Equatable {
    /// Certain that nothing was written.
    case folder, unreadable, changed, unclosed, write
    /// A line of the text would start another note.
    case heading
    /// An edit never leaves a note without text.
    case blank
    /// The file is neither what it was nor what it should be.
    case unsure
    /// The clipboard did not take the text.
    case copy
}

/// Reads and writes the files of one folder. Every write goes through one queue.
final class NoteFiles {
    static let shared = NoteFiles()
    let queue = DispatchQueue(label: "com.sayfall.notes", qos: .userInitiated)
    /// Replaced in tests to fail, or to let another program save in between.
    var swap: (_ new: URL, _ old: URL, _ exists: Bool) throws -> Void = { new, old, exists in
        if exists { _ = try FileManager.default.replaceItemAt(old, withItemAt: new) }
        // Fails when another program has created the file in the meantime.
        else if renamex_np(new.path, old.path, UInt32(RENAME_EXCL)) != 0 { try FileManager.default.moveItem(at: new, to: old) }
    }
    /// Files after Sayfall itself added a note at the end. Offsets from before are still right then.
    private var grown = [String: [(old: Data, new: Data)]]()

    static func url(_ folder: URL, _ date: String) -> URL { folder.appendingPathComponent(date + ".md") }

    static func isFolder(_ url: URL) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) && folder.boolValue
    }

    /// Days with a file directly in the folder, newest first. No links, no subfolders.
    static func days(_ folder: URL) throws -> [String] {
        guard isFolder(folder), let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { throw NoteFailure.folder }
        return names.filter { $0.hasSuffix(".md") }.map { String($0.dropLast(3)) }
            .filter { NoteDate.date($0) != nil && regular(url(folder, $0)) }.sorted(by: >)
    }
    private static func regular(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeRegular
    }

    /// nil when there is no file for that day.
    static func read(_ folder: URL, _ date: String) throws -> Data? {
        guard isFolder(folder) else { throw NoteFailure.folder }
        let url = url(folder, date)
        guard (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil else { return nil }
        guard regular(url), let data = try? Data(contentsOf: url) else { throw NoteFailure.unreadable }
        return data
    }

    /// Notes per file, kept while a file does not change. Call on the queue.
    private var counts = [String: (size: UInt64, changed: Date, count: Int?, empty: Bool)]()
    func count(_ folder: URL, _ date: String) -> (count: Int?, empty: Bool) {
        let path = Self.url(folder, date).path
        let facts = try? FileManager.default.attributesOfItem(atPath: path)
        let size = facts?[.size] as? UInt64 ?? 0, changed = facts?[.modificationDate] as? Date ?? .distantPast
        if let known = counts[path], known.size == size, known.changed == changed { return (known.count, known.empty) }
        let day = (try? Self.read(folder, date)).flatMap { $0 }.flatMap { NoteDay($0, date: date) }
        let empty = day.map { $0.entries.isEmpty && $0.preface.isEmpty } ?? false
        counts[path] = (size, changed, day?.entries.count, empty)
        return (day?.entries.count, empty)
    }

    struct Change { var old: Data?; var new: Data }
    /// What a failed write started from and wanted, to find out later whether it went through.
    struct Attempt: Equatable { var before: Data?; var after: Data }

    /// Call on the queue. `make` gets the file as it is now.
    private func write(_ folder: URL, _ date: String, attempt: inout Attempt?, _ make: (Data?) throws -> Data) throws -> Change {
        guard Self.isFolder(folder) else { throw NoteFailure.folder }
        let url = Self.url(folder, date)
        var result: Result<Change, Error> = .failure(NoteFailure.write)
        var tried: Attempt?
        var problem: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &problem) { place in
            result = Result {
                let old = try Self.read(folder, date)
                let new = try make(old)
                if new == old { return Change(old: old, new: new) }
                tried = Attempt(before: old, after: new)
                let temporary = folder.appendingPathComponent("." + date + "-" + UUID().uuidString + ".tmp")
                defer { try? FileManager.default.removeItem(at: temporary) }
                try new.write(to: temporary, options: .withoutOverwriting)
                if old == nil { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path) }
                // Another editor may have saved while the new file was being written.
                guard try Self.read(folder, date) == old else { tried = nil; throw NoteFailure.changed }
                try self.swap(temporary, url, old != nil)
                return Change(old: old, new: new)
            }
        }
        attempt = tried
        switch result {
        case .success(let change): return change
        case .failure(let error as NoteFailure): throw error
        case .failure:
            guard let tried else { throw NoteFailure.write }
            guard let now = try? Self.read(folder, date) else {
                // Unreadable now, or gone. Only a file that never existed is certain.
                if tried.before == nil, Self.isFolder(folder), !FileManager.default.fileExists(atPath: url.path) { throw NoteFailure.write }
                throw NoteFailure.unsure
            }
            if now == tried.after { return Change(old: tried.before, new: tried.after) }
            throw now == tried.before ? NoteFailure.write : NoteFailure.unsure
        }
    }

    /// Adds a note at the end. An earlier attempt that may have gone through is checked first, unless `force`.
    func add(_ note: NoteText, to folder: URL, date: String, earlier: Attempt? = nil, force: Bool = false, attempt: inout Attempt?) throws -> Change {
        if let earlier, !force {
            attempt = earlier
            guard Self.isFolder(folder) else { throw NoteFailure.unsure }
            let now: Data?
            do { now = try Self.read(folder, date) } catch { throw NoteFailure.unsure }
            if now == earlier.after { return added(Change(old: earlier.before, new: earlier.after), folder, date) }
            guard now == earlier.before else { throw NoteFailure.unsure }
        }
        // Text from an edit that could not be saved may still have such a line.
        if let flaw = NoteDay.flaw(note.body) { throw flaw.failure }
        var tries = 0
        while true {
            do {
                return added(try write(folder, date, attempt: &attempt) { old in
                    guard old == nil || NoteDay(old!, date: date) != nil else { throw NoteFailure.unreadable }
                    guard let new = NoteDay.adding(note, to: old, date: date) else { throw NoteFailure.unclosed }
                    return new
                }, folder, date)
            } catch NoteFailure.changed where tries < 3 { tries += 1 } // Nothing was written. Start from the new file.
        }
    }

    private func added(_ change: Change, _ folder: URL, _ date: String) -> Change {
        if let old = change.old {
            let path = Self.url(folder, date).path
            grown[path] = (grown[path] ?? []).suffix(19) + [(old, change.new)]
        }
        return change
    }

    /// Changes a file only if it is still `base`, apart from notes Sayfall added since.
    func change(_ folder: URL, _ date: String, base: Data, _ make: (NoteDay) throws -> Data) throws -> Change {
        var attempt: Attempt?
        return try write(folder, date, attempt: &attempt) { now in
            guard let now, follows(now, base, folder, date) else { throw NoteFailure.changed }
            guard let day = NoteDay(now, date: date) else { throw NoteFailure.unreadable }
            return try make(day)
        }
    }

    /// True when `now` is `base`, or `base` with nothing but notes Sayfall has added.
    private func follows(_ now: Data, _ base: Data, _ folder: URL, _ date: String) -> Bool {
        var known = base
        for step in grown[Self.url(folder, date).path] ?? [] where known != now && step.old == known { known = step.new }
        return known == now
    }
}

/// A note removed from a file, with where it was.
struct RemovedNote: Equatable {
    var folder: URL
    var date: String
    var bytes: Data
    var offset: Int
    var before: Data
    /// The file right after it was removed.
    var base: Data
    var note: NoteText

    /// The removal and its undo restore the same bytes at the same place.
    func restored(in day: NoteDay) -> Data {
        var data = day.data
        data.insert(contentsOf: bytes, at: offset)
        return data
    }
}

struct NoteHit: Equatable, Identifiable {
    var date: String
    var index: Int
    var time: String
    /// The line with the first match.
    var line: String
    var id: String { date + "#" + String(index) }
}

enum NoteSearch {
    static let limit = 300
    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    static func hits(_ query: String, in day: NoteDay, date: String) -> [NoteHit] {
        day.entries.enumerated().compactMap { index, entry in
            guard let match = entry.body.range(of: query, options: options) else { return nil }
            var line = String(entry.body[entry.body.lineRange(for: match)]).trimmingCharacters(in: .whitespacesAndNewlines)
            // Keep the match in sight in a long paragraph.
            if line.count > 120, let found = line.range(of: query, options: options) {
                let from = line.index(found.lowerBound, offsetBy: -30, limitedBy: line.startIndex) ?? line.startIndex
                let to = line.index(found.upperBound, offsetBy: 70, limitedBy: line.endIndex) ?? line.endIndex
                line = (from > line.startIndex ? "…" : "") + line[from..<to] + (to < line.endIndex ? "…" : "")
            }
            return NoteHit(date: date, index: index, time: entry.time, line: line)
        }.reversed()
    }
}

/// The Markdown people write by hand in a note. Everything else is shown as it is.
enum NoteMarkdown {
    enum Block: Equatable {
        case heading(Int, String), bullet(Int, String), number(Int, String, String), text(String), code(String), space
        case quote([String]), rule
        /// Depth, done, text and the line of the note it is on. Only where it is certain to be a task, so each one can be ticked.
        case task(Int, Bool, String, Int)
    }

    /// Spaces before the text. A tab goes to the next multiple of four.
    private static func column(_ line: String) -> Int {
        line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $1 == "\t" ? ($0 / 4 + 1) * 4 : $0 + 1 }
    }

    static func blocks(_ body: String) -> [Block] {
        var blocks = [Block](), code: [String]?, open: (mark: UInt8, count: Int, deep: Bool)?
        /// Where the text of the last list item starts. Further in than that by four is code.
        var item: Int?
        /// After a code block inside of a list, what follows may still be code.
        var certain = true
        for (index, line) in body.components(separatedBy: "\n").enumerated() {
            let bare = line.trimmingCharacters(in: .whitespaces), column = column(line)
            let fence = NoteDay.fence(ArraySlice((column > 3 ? bare : line).utf8))
            if let lines = code, let start = open {
                code = lines + [line]
                if let fence, column <= 3 || start.deep, fence.mark == start.mark, fence.count >= start.count, fence.bare {
                    blocks.append(.code(code!.joined(separator: "\n")))
                    code = nil
                }
                continue
            }
            if let fence {
                open = (fence.mark, fence.count, column > 3)
                code = [line]
                item = nil
                if column > 3 { certain = false }
                continue
            }
            let depth = min(4, line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2)
            /// Whether a list item here is one, and not code.
            func listed(_ width: Int) -> Bool {
                guard column <= 3 || item.map({ column < $0 + 4 }) ?? false else { return false }
                item = column + width
                return true
            }
            if bare.isEmpty { if blocks.last != .space { blocks.append(.space) } }
            else if let match = line.wholeMatch(of: #/(#{1,6})[ \t]+(.+?)(?:[ \t]+#+)?[ \t]*/#) {
                blocks.append(.heading(match.1.count, String(match.2)))
                item = nil
            } else if column <= 3, bare.wholeMatch(of: #/(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,}/#) != nil {
                // Right below a line of text, dashes make that line a heading for other programs.
                if case .text = blocks.last, bare.allSatisfy({ $0 == "-" }) { blocks.append(.text(line)) } else { blocks.append(.rule) }
                item = nil
            } else if column <= 3, bare.hasPrefix(">") {
                let text = String(bare.dropFirst(bare.hasPrefix("> ") ? 2 : 1))
                if case .quote(let lines) = blocks.last { blocks[blocks.count - 1] = .quote(lines + [text]) } else { blocks.append(.quote([text])) }
                item = nil
            } else if let match = bare.wholeMatch(of: #/[-*+]([ \t]+)(.+)/#) {
                let text = String(match.2), gap = match.1.count
                let real = listed(1 + (gap > 4 ? 1 : gap))
                if real, certain, gap <= 4, let task = text.wholeMatch(of: #/\[([ xX])\][ \t]+(.+)/#) {
                    blocks.append(.task(depth, task.1 != " ", String(task.2), index))
                } else { blocks.append(.bullet(depth, text)) }
            } else if let match = bare.wholeMatch(of: #/([0-9]{1,9}[.)])([ \t]+)(.+)/#) {
                _ = listed(match.1.count + (match.2.count > 4 ? 1 : match.2.count))
                blocks.append(.number(depth, String(match.1), String(match.3)))
            } else {
                blocks.append(.text(line))
                if column < item ?? 0 { item = nil }
            }
        }
        if let code { blocks.append(.code(code.joined(separator: "\n"))) }
        return blocks
    }
}
