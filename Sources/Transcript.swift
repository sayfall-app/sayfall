import Foundation

/// The text of one file. Positions are samples at 16 kHz from the start of the audio.
struct Transcript: Codable, Equatable, Identifiable {
    static let format = 1

    /// `queued` starts by itself. `waiting` was queued when the app quit and starts when the user says so.
    enum Status: String, Codable { case queued, waiting, running, stopped, done, failed }
    enum Reason: String, Codable { case user, quit, model, modelGone, modelMissing, audioMissing, audioChanged, damaged, engine, disk }
    /// `empty`: there is sound but no words. `failed`: the engine gave nothing. `partial`: only the first part was recognized.
    enum Mark: String, Codable { case empty, failed, partial }

    struct Piece: Codable, Equatable {
        var from: Int
        var to: Int
        /// As recognized, before the dictionary.
        var text: String
        var mark: Mark?
    }
    /// About 30 seconds, shown as one paragraph.
    struct Block: Codable, Equatable {
        var pieces: [Piece]
        /// By the first piece of each row of text.
        var stops: [Int: [Stop]] = [:]
        /// The second pass is done or not needed.
        var tidy = false
        var from: Int { pieces.first?.from ?? 0 }
        var to: Int { pieces.last?.to ?? 0 }
    }
    /// How the file is found again and told from another one in its place.
    struct Source: Codable, Equatable {
        var path: String
        var bookmark: Data?
        var file: UInt64
        var size: Int64
        var changed: Date
    }

    var format = Transcript.format
    var id = UUID()
    var name: String
    var added: Date
    /// Files added together keep their order.
    var index = 0
    var source: Source
    var status = Status.queued
    var reason: Reason?
    var model = ""
    var stamp = ""
    /// Why a service stopped. Apart from `reason`, so earlier versions can still read the file.
    var problem: String?
    var length = 0
    /// Recognized up to here.
    var position = 0
    /// Everything was read. Only marks may still be missing.
    var complete = false
    /// The dictionary entries that changed something in this text.
    var terms: [Phrase] = []
    var blocks: [Block] = []

    static let online = "online:"
    /// The service that gets the audio. nil: this Mac.
    var service: OnlineService? { model.hasPrefix(Self.online) ? OnlineService(rawValue: String(model.dropFirst(Self.online.count))) : nil }
    var trouble: OnlineProblem? { problem.flatMap(OnlineProblem.init(rawValue:)) }

    /// For the list, without the text.
    var summary: Transcript { var copy = self; copy.blocks = []; copy.terms = []; return copy }
    /// After the app was quit in the middle.
    mutating func restore() {
        if status == .queued { status = .waiting }
        guard status == .running else { return }
        status = complete ? .done : .stopped
        reason = complete ? nil : .quit
    }
    static func before(_ a: Transcript, _ b: Transcript) -> Bool { a.added != b.added ? a.added < b.added : a.index < b.index }
    /// Newest first, files added together in their order.
    static func listed(_ a: Transcript, _ b: Transcript) -> Bool { a.added != b.added ? a.added > b.added : a.index < b.index }
}

/// A line on the page: a start time with its text, or a place where text is missing.
struct TranscriptRow: Equatable {
    struct Cut: Equatable { let raw: NSRange; let shown: NSRange; let term: UUID? }
    let block: Int
    let piece: Int
    let from: Int
    let to: Int
    let raw: String
    let text: String
    let mark: Transcript.Mark?
    let cuts: [Cut]

    /// Where a selection lies in the recognized text. nil if it touches what an entry has already changed.
    func recognized(_ selection: NSRange) -> NSRange? {
        var low = selection.location, high = NSMaxRange(selection), shift = 0, first: Int?, last: Int?
        for cut in cuts {
            if cut.term != nil, cut.shown.location < high, NSMaxRange(cut.shown) > low { return nil }
            if first == nil {
                if low < cut.shown.location { first = low - shift } else if low < NSMaxRange(cut.shown) { first = cut.raw.location }
            }
            if last == nil {
                if high <= cut.shown.location { last = high - shift } else if high <= NSMaxRange(cut.shown) { last = NSMaxRange(cut.raw) }
            }
            shift += cut.shown.length - cut.raw.length
        }
        low = first ?? low - shift
        high = last ?? high - shift
        return high > low ? NSRange(location: low, length: high - low) : nil
    }
}

extension Transcript.Block {
    /// Neighboring pieces with text, and each marked one alone. Values are positions in `pieces`.
    var parts: [Range<Int>] {
        var result: [Range<Int>] = []
        for (index, piece) in pieces.enumerated() {
            if piece.mark == nil, let last = result.last, last.upperBound == index, pieces[last.lowerBound].mark == nil { result[result.count - 1] = last.lowerBound..<(index + 1) }
            else { result.append(index..<(index + 1)) }
        }
        return result
    }
    func raw(_ part: Range<Int>) -> String { pieces[part].map(\.text).reduce("", Punctuation.join) }

    /// Takes the marks of the second pass where the words around them agree.
    mutating func punctuate(_ second: String) {
        stops = [:]
        tidy = true
        for part in parts where pieces[part.lowerBound].mark == nil && part.count > 1 {
            let found = Punctuation.stops(raw(part), second)
            if !found.isEmpty { stops[part.lowerBound] = found }
        }
    }
    /// A second pass only helps where pieces were joined.
    var needsPass: Bool { !tidy && parts.contains { $0.count > 1 } }

    func rows(_ block: Int, _ rules: Corrections) -> [TranscriptRow] {
        parts.map { part in
            let first = pieces[part.lowerBound], text = raw(part)
            var changes = rules.entries(in: text).map { (range: $0.range, output: $0.output, term: $0.term) }
            // The words of an entry stay as they were matched.
            for stop in stops[part.lowerBound] ?? [] {
                let range = NSRange(location: stop.at, length: stop.length)
                guard NSMaxRange(range) <= (text as NSString).length,
                      !changes.contains(where: { NSIntersectionRange($0.range, range).length > 0 || range.length == 0 && NSLocationInRange(range.location, $0.range) && range.location > $0.range.location }) else { continue }
                changes.append((range, stop.text, nil))
            }
            let result = NSMutableString(string: text)
            var cuts: [TranscriptRow.Cut] = [], shift = 0
            for change in changes.sorted(by: { $0.range.location < $1.range.location }) {
                let at = NSRange(location: change.range.location + shift, length: change.range.length), length = (change.output as NSString).length
                result.replaceCharacters(in: at, with: change.output)
                cuts.append(.init(raw: change.range, shown: NSRange(location: at.location, length: length), term: change.term))
                shift += length - change.range.length
            }
            return TranscriptRow(block: block, piece: part.lowerBound, from: first.from, to: pieces[part.upperBound - 1].to, raw: text, text: result as String, mark: first.mark, cuts: cuts)
        }
    }
}

extension Transcript {
    static func rules(_ terms: [Phrase]) -> Corrections {
        var rules = Corrections()
        rules.smart = false
        rules.phrases = terms
        return rules
    }
    func rows(_ terms: [Phrase]? = nil) -> [TranscriptRow] {
        let rules = Self.rules(terms ?? self.terms)
        return blocks.enumerated().flatMap { $1.rows($0, rules) }
    }
    /// Only the entries that match here are kept with the text. The result is the same as with the whole dictionary.
    func used(_ rules: Corrections) -> [Phrase] {
        guard rules.useDictionary else { return [] }
        var words = rules
        words.smart = false
        let found = Set(blocks.enumerated().flatMap { $1.rows($0, words) }.flatMap(\.cuts).compactMap(\.term))
        return rules.phrases.filter { found.contains($0.id) }
    }

    /// One place that would read differently.
    struct Change: Equatable, Identifiable {
        let block: Int, piece: Int, at: Int
        let from: Int
        let before: String, old: String, new: String, after: String
        var id: String { "\(block).\(piece).\(at)" }
    }
    /// What other entries would change, from the same calculation that later writes the text.
    func changes(to next: [Phrase]) -> [Change] {
        let near = 10
        return zip(rows(), rows(next)).flatMap { old, new -> [Change] in
            guard old.text != new.text else { return [] }
            let raw = old.raw as NSString
            let was = old.cuts.filter { $0.term != nil }, now = new.cuts.filter { $0.term != nil }
            func shown(_ row: TranscriptRow, _ cut: TranscriptRow.Cut) -> String { (row.text as NSString).substring(with: cut.shown) }
            // Places where either one changes something, joined where they overlap.
            var spans: [NSRange] = []
            for range in (was + now).map(\.raw).sorted(by: { $0.location < $1.location }) {
                if let last = spans.last, NSMaxRange(last) > range.location { spans[spans.count - 1] = NSUnionRange(last, range) } else { spans.append(range) }
            }
            func reads(_ row: TranscriptRow, _ cuts: [TranscriptRow.Cut], _ span: NSRange) -> String {
                let result = NSMutableString(string: raw.substring(with: span))
                for cut in cuts.reversed() where NSIntersectionRange(cut.raw, span).length > 0 {
                    result.replaceCharacters(in: NSRange(location: cut.raw.location - span.location, length: cut.raw.length), with: shown(row, cut))
                }
                return result as String
            }
            return spans.compactMap { span in
                let first = reads(old, was, span), second = reads(new, now, span)
                guard first != second else { return nil }
                let low = raw.rangeOfComposedCharacterSequences(for: NSRange(location: max(0, span.location - near), length: min(near, span.location)))
                let end = NSMaxRange(span), high = raw.rangeOfComposedCharacterSequences(for: NSRange(location: end, length: min(near, raw.length - end)))
                return Change(block: old.block, piece: old.piece, at: span.location, from: old.from,
                              before: (low.location > 0 ? "…" : "") + raw.substring(with: low), old: first, new: second,
                              after: raw.substring(with: high) + (NSMaxRange(high) < raw.length ? "…" : ""))
            }
        }
    }

    // MARK: Leaving the app

    static func time(_ samples: Int) -> String {
        let seconds = samples / AudioReader.rate
        return seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    static func says(_ mark: Mark) -> String {
        switch mark {
        case .empty: return L("有声音，但没有识别出文字")
        case .failed: return L("这一段没有转出来")
        case .partial: return L("这一段没有识别完")
        }
    }
    /// Everything that is missing is said here too.
    func written(markdown: Bool, times: Bool) -> String {
        var lines = rows().map { row -> String in
            let note = row.mark.map { "〔" + (row.text.isEmpty ? Self.time(row.from) + "–" + Self.time(row.to) + " " : "") + Self.says($0) + "〕" }
            let text = [row.text.isEmpty ? nil : row.text, note].compactMap { $0 }.joined(separator: " ")
            guard times else { return text }
            return (markdown ? "**\(Self.time(row.from))**" : Self.time(row.from)) + "  " + text
        }
        if !complete { lines.append("〔" + L("只转到 %@，后面还没有转。", Self.time(position)) + "〕") }
        lines.insert((markdown ? "# " : "") + name.replacingOccurrences(of: "\n", with: " "), at: 0)
        return lines.joined(separator: "\n\n") + "\n"
    }
}
