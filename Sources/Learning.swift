import Foundation
import NaturalLanguage

/// What to offer after the user corrected a dictation by hand. Nothing here is saved or logged.
struct Lesson: Equatable {
    /// Filled in with the new spelling. With an existing entry it keeps that entry's id.
    var phrase: Phrase
    /// The spelling of the existing entry that caused the mistake, or nil for a new entry.
    var replaced: String?
    /// The same correction is offered only once. Upper and lower case count, "python → Python" is a correction.
    var key: String { phrase.heard + "\n" + phrase.written }
}

enum Learning {
    /// UTF-16 units, like the ranges the accessibility interface uses.
    static let longestChange = 40
    static let longestTerm = 24

    // MARK: Text in pieces

    /// A Latin word or number, or a single other character. `start` counts characters.
    struct Piece: Equatable { let text: String; let start: Int; var end: Int { start + text.count } }

    static func isHan(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { (0x3400...0x4DBF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) || (0x20000...0x323AF).contains($0.value) }
    }
    private static func isLatin(_ c: Character) -> Bool {
        (c.isLetter || c.isNumber) && c.unicodeScalars.allSatisfy { $0.value < 0x250 || (0x300...0x36F).contains($0.value) }
    }

    /// node.js, C++ and my-app stay whole, so a correction never cuts a name in half.
    static func pieces(_ text: [Character]) -> [Piece] {
        var result = [Piece](), i = 0
        while i < text.count {
            var end = i + 1
            if isLatin(text[i]) {
                while end < text.count {
                    if isLatin(text[end]) { end += 1 }
                    else if ".-_'’".contains(text[end]), end + 1 < text.count, isLatin(text[end + 1]) { end += 2 }
                    else { break }
                }
                while end < text.count, "+#".contains(text[end]) { end += 1 }
            }
            result.append(Piece(text: String(text[i..<end]), start: i))
            i = end
        }
        return result
    }

    /// For every piece of `a` the piece of `b` it still is, if any.
    static func align(_ a: [String], _ b: [String]) -> [Int?] {
        var head = 0
        while head < min(a.count, b.count), a[head] == b[head] { head += 1 }
        var tail = 0
        while tail < min(a.count, b.count) - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        var result = [Int?](repeating: nil, count: a.count)
        for i in 0..<head { result[i] = i }
        for i in 0..<tail { result[a.count - 1 - i] = b.count - 1 - i }
        let old = Array(a[head..<(a.count - tail)]), new = Array(b[head..<(b.count - tail)])
        guard !old.isEmpty, !new.isEmpty else { return result }
        var gone = Set<Int>(), added = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): gone.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        var j = 0
        for i in old.indices where !gone.contains(i) {
            while added.contains(j) { j += 1 }
            result[head + i] = head + j
            j += 1
        }
        return result
    }

    // MARK: Changes

    struct Change: Equatable { var old: Range<Int>; var new: Range<Int> }

    private static let trimmed = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，。！？、；：,!?;:“”‘’\"()（）《》〈〉【】[]…—"))
    private static func trim(_ range: Range<Int>, in text: [Character]) -> Range<Int> {
        func loose(_ c: Character) -> Bool { c.unicodeScalars.allSatisfy(trimmed.contains) }
        var range = range
        while let c = range.first, loose(text[c]) { range = (c + 1)..<range.upperBound }
        while let c = range.last, loose(text[c]) || (text[c] == "." && range.count > 1) { range = range.lowerBound..<c }
        return range
    }

    /// Replaced passages, in order. Words that were only added or removed are left out.
    static func changes(_ old: [Character], _ new: [Character]) -> [Change] {
        let a = pieces(old), b = pieces(new)
        let map = align(a.map(\.text), b.map(\.text))
        var spans = [(a: Range<Int>, b: Range<Int>)](), i = 0, j = 0
        while i < a.count || j < b.count {
            let from = (i, j)
            while i < a.count, map[i] == nil { i += 1 }
            j = i < a.count ? map[i]! : b.count
            if i > from.0 || j > from.1 {
                // "cloud code" becoming "Claude Code" is one change, not two.
                if let last = spans.last, a[last.a.upperBound..<from.0].allSatisfy({ $0.text == " " }), last.a.upperBound < from.0 {
                    spans[spans.count - 1] = (last.a.lowerBound..<i, last.b.lowerBound..<j)
                } else { spans.append((from.0..<i, from.1..<j)) }
            }
            if i < a.count { i += 1; j += 1 }
        }
        func characters(_ range: Range<Int>, _ list: [Piece]) -> Range<Int> {
            range.isEmpty ? 0..<0 : list[range.lowerBound].start..<list[range.upperBound - 1].end
        }
        return spans.map { Change(old: trim(characters($0.a, a), in: old), new: trim(characters($0.b, b), in: new)) }
            .filter { !$0.old.isEmpty && !$0.new.isEmpty }
    }

    // MARK: Is it a misheard term?

    /// Frequent words of one character. They rule out a change and stop a term from growing. Not a word list.
    private static let common = Set("的地得了着过在再是就也都还又和跟与及把被给让叫向往从到去来取用有没无不别很太更最真好坏大小多少上下里外前后左右中内这那哪个些每各第几一二三四五六七八九十两百千万年月日号点分秒天时我你您他她它们咱谁什么怎吗呢吧啊呀哦嗯说看听问想要会能可以已做作写读改加减开关打发收放拿买卖吃喝走跑坐站住进出回起行成为对错人事物本件条次位请先才只但而或如果因所将正")

    /// Whole words by the system tokenizer, in character offsets. It splits names it does not know into single characters.
    static func words(_ text: [Character]) -> [Range<Int>] {
        let string = String(text), tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = string
        var at = string.startIndex, offset = 0
        return tokenizer.tokens(for: string.startIndex..<string.endIndex).map { token in
            offset += string.distance(from: at, to: token.lowerBound)
            let start = offset
            offset += string.distance(from: token.lowerBound, to: token.upperBound)
            at = token.upperBound
            return start..<offset
        }
    }

    /// Made of words the system knows, so replacing it everywhere would do harm.
    private static func known(_ range: Range<Int>, _ words: [Range<Int>]) -> Bool {
        let inside = words.filter { $0.overlaps(range) }
        return !inside.isEmpty && inside.allSatisfy { $0.count >= 2 && range.contains($0.lowerBound) && $0.upperBound <= range.upperBound }
    }

    /// Without tones, and with the pairs that many speakers and recognizers do not tell apart.
    private static func sound(_ c: Character) -> String {
        var text = (String(c).applyingTransform(.toLatin, reverse: false) ?? String(c))
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        for (long, short) in [("zh", "z"), ("ch", "c"), ("sh", "s")] where text.hasPrefix(long) { text = short + text.dropFirst(2) }
        return text.hasSuffix("ng") ? String(text.dropLast()) : text
    }

    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in a.indices {
            var corner = row[0]
            row[0] = i + 1
            for j in b.indices {
                let next = a[i] == b[j] ? corner : min(corner, row[j], row[j + 1]) + 1
                corner = row[j + 1]
                row[j + 1] = next
            }
        }
        return row[b.count]
    }

    /// The whole term around a change, or nil when it is not worth asking or not clear.
    /// `asked`: the user came to add a term, so only what could never be a good entry is left out.
    static func term(_ change: Change, _ old: [Character], _ new: [Character], asked: Bool) -> Change? {
        let before = old[change.old], after = new[change.new]
        guard before.count <= longestTerm, String(after).utf16.count <= longestChange,
              before.contains(where: { $0.isLetter || $0.isNumber }), after.contains(where: \.isLetter) else { return nil }
        let han = before.contains(where: isHan), toHan = after.allSatisfy(isHan)
        let marked = after.contains { $0.isUppercase || ($0.isNumber && $0.isASCII) }

        if before.allSatisfy(isHan), toHan {
            let pairs = Array(zip(before, after))
            if before.count == after.count, pairs.allSatisfy({ common.contains($0) && common.contains($1) }) { return nil }
            if !asked { guard before.count == after.count, before.count <= 8, pairs.allSatisfy({ sound($0) == sound($1) }) else { return nil } }
            var result = change
            if before.count == 1 || after.count == 1 {
                guard before.count == after.count, let whole = grown(change, old, new) else { return nil }
                result = whole
            }
            return !asked && known(result.old, words(old)) ? nil : result
        }
        if han {
            // Chinese to a Latin name. Letters without a capital may still be waiting in an input method.
            guard before.count >= 2 else { return nil }
            return asked || (marked && !known(change.old, words(old))) ? change : nil
        }
        guard !asked else { return change }
        guard before.count >= 2, marked, !after.contains(where: isHan) else { return nil }
        let a = Array(String(before).lowercased().filter { $0.isLetter || $0.isNumber })
        let b = Array(String(after).lowercased().filter { $0.isLetter || $0.isNumber })
        if a == b {
            // A capital at the start of a sentence is writing, not a name.
            let start = old[..<change.old.lowerBound].last { $0 != " " }
            let plain = after.dropFirst().allSatisfy { !$0.isUppercase } && before.dropFirst() == after.dropFirst()
            return plain && (start == nil || ".!?。！？".contains(start!)) ? nil : change
        }
        // Another number or a plural is a different meaning, not a mistake.
        guard a.filter({ !$0.isNumber }) != b.filter({ !$0.isNumber }),
              !["s", "es", "d", "ed"].contains(where: { a + Array($0) == b || b + Array($0) == a }) else { return nil }
        return Double(distance(a, b)) <= Double(max(a.count, b.count)) * 0.4 ? change : nil
    }

    /// One changed character is never an entry. Take the word it belongs to, or the one neighbour it can go with.
    private static func grown(_ change: Change, _ old: [Character], _ new: [Character]) -> Change? {
        func grow(_ left: Int, _ right: Int) -> Change? {
            let a = (change.old.lowerBound - left)..<(change.old.upperBound + right)
            let b = (change.new.lowerBound - left)..<(change.new.upperBound + right)
            guard a.lowerBound >= 0, b.lowerBound >= 0, a.upperBound <= old.count, b.upperBound <= new.count,
                  old[a].prefix(left) == new[b].prefix(left), old[a].suffix(right) == new[b].suffix(right),
                  new[b].allSatisfy(isHan) else { return nil }
            return Change(old: a, new: b)
        }
        let after = words(new), before = words(old)
        if let word = after.first(where: { $0.contains(change.new.lowerBound) }), (2...4).contains(word.count) {
            return grow(change.new.lowerBound - word.lowerBound, word.upperBound - change.new.upperBound)
        }
        // A neighbour counts when the old text had it in single characters, so it was not a word there.
        // Correcting 科 in 科劳德 makes 劳德 one piece, which shows that they belong together.
        func neighbour(_ word: Range<Int>?, _ shift: Int) -> Int {
            guard let word, word.count <= 2, new[word].allSatisfy(isHan), !new[word].contains(where: common.contains),
                  word.allSatisfy({ before.contains(($0 - shift)..<($0 - shift + 1)) }) else { return 0 }
            return word.count
        }
        let left = neighbour(after.first { $0.upperBound == change.new.lowerBound }, change.new.lowerBound - change.old.lowerBound)
        let right = neighbour(after.first { $0.lowerBound == change.new.upperBound }, change.new.upperBound - change.old.upperBound)
        guard (left == 0) != (right == 0) else { return nil }
        return grow(left, right)
    }

    // MARK: Back to what was recognized

    /// The passage of `target` that became `range` of `text`, found by position and by the text around it.
    /// The same word elsewhere does not count. Nil unless there is exactly one answer.
    static func origin(_ range: Range<Int>, _ text: [Character], in target: [Character]) -> Range<Int>? {
        let a = pieces(text), b = pieces(target)
        guard let first = a.firstIndex(where: { $0.end > range.lowerBound }),
              let last = a.lastIndex(where: { $0.start < range.upperBound }), first <= last else { return nil }
        func loose(_ piece: Piece) -> Bool { piece.text.unicodeScalars.allSatisfy(trimmed.contains) }
        func find(_ map: [Int?]) -> Range<Int>? {
            // Punctuation may have been added while polishing. Anything else must be right next to the word.
            var left = first - 1, right = last + 1
            while left >= 0, map[left] == nil, loose(a[left]) { left -= 1 }
            while right < a.count, map[right] == nil, loose(a[right]) { right += 1 }
            guard left < 0 || map[left] != nil, right >= a.count || map[right] != nil else { return nil }
            let from = left < 0 ? 0 : map[left]! + 1, to = right >= a.count ? b.count : map[right]!
            return from < to ? from..<to : nil
        }
        let names = a.map(\.text), others = b.map(\.text)
        // Read from both ends. With repeated words the two can disagree, then nobody can tell which one it was.
        let backwards = Array(align(names.reversed(), others.reversed()).reversed()).map { $0.map { b.count - 1 - $0 } }
        guard let found = find(align(names, others)), found == find(backwards) else { return nil }
        let result = trim(b[found.lowerBound].start..<b[found.upperBound - 1].end, in: target)
        return result.isEmpty ? nil : result
    }

    // MARK: The offer

    /// Checks one change against the dictionary by running the real rules on what was recognized.
    private static func lesson(_ change: Change, _ pasted: [Character], _ edited: [Character], raw: [Character],
                               mode: InputMode, rules: Corrections) -> Lesson? {
        guard let place = origin(change.old, pasted, in: raw), place.count <= longestTerm else { return nil }
        let heard = String(raw[place]), written = String(edited[change.new])
        guard heard != written, !(place.count == 1 && isHan(raw[place.lowerBound])) else { return nil }
        var lesson = Lesson(phrase: Phrase(heard: heard, written: written))
        var trial = rules
        if let i = trial.phrases.firstIndex(where: { $0.heard.lowercased() == heard.lowercased() }) {
            let entry = trial.phrases[i]
            guard entry.written != written else { return nil }
            lesson = Lesson(phrase: Phrase(id: entry.id, heard: entry.heard, written: written), replaced: entry.written)
            trial.phrases[i] = lesson.phrase
        } else {
            guard trial.phrases.count < Vocabulary.limit else { return nil }
            trial.phrases.append(lesson.phrase)
        }
        guard trial.problem(lesson.phrase) == nil else { return nil }
        // A mark that no rule and no text contains shows whether the entry acts here and not somewhere else.
        let mark = "\u{E000}"
        trial.phrases[trial.phrases.firstIndex { $0.id == lesson.phrase.id }!].written = mark
        let result = Array(trial.process(String(raw), mode: mode))
        guard let spot = origin(place, raw, in: result), String(result[spot]) == mark else { return nil }
        return lesson
    }

    private static func lessons(raw: String, pasted: String, edited: String, mode: InputMode, rules: Corrections, asked: Bool) -> LazyMapSequence<LazyFilterSequence<LazyMapSequence<[Change], Lesson?>>, Lesson> {
        let raw = Array(singleLine(raw)), old = Array(singleLine(pasted)), new = Array(singleLine(edited))
        return (old == new ? [] : changes(old, new)).lazy.compactMap { change in
            term(change, old, new, asked: asked).flatMap { lesson($0, old, new, raw: raw, mode: mode, rules: rules) }
        }
    }

    /// After an edit in another app: the first change that looks like a misheard name or term.
    /// Rather misses one than asks about ordinary writing.
    static func offer(raw: String, pasted: String, edited: String, mode: InputMode, rules: Corrections,
                      skipping: Set<String> = []) -> Lesson? {
        guard mode != .raw, rules.useDictionary else { return nil }
        // A rewrite is not a correction. Look at its size before comparing it word by word.
        let a = Array(pasted.utf16), b = Array(edited.utf16)
        var head = 0, tail = 0
        while head < min(a.count, b.count), a[head] == b[head] { head += 1 }
        while tail < min(a.count, b.count) - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        guard max(a.count, b.count) - head - tail <= longestChange else { return nil }
        return lessons(raw: raw, pasted: pasted, edited: edited, mode: mode, rules: rules, asked: false)
            .first { !skipping.contains($0.key) }
    }

    /// In the window the user opened to correct the last result: every change that could become an entry.
    static func all(raw: String, pasted: String, edited: String, mode: InputMode, rules: Corrections) -> [Lesson] {
        var seen = Set<String>()
        // Raw text skips the dictionary, but the entry still helps in every other mode.
        return lessons(raw: raw, pasted: pasted, edited: edited, mode: mode == .raw ? .daily : mode, rules: rules, asked: true)
            .filter { seen.insert($0.phrase.heard.lowercased()).inserted }
    }
}

extension Corrections {
    /// Adds the entry or updates the one it came from. False when the dictionary changed in the meantime.
    mutating func learn(_ lesson: Lesson) -> Bool {
        guard problem(lesson.phrase) == nil else { return false }
        if let i = phrases.firstIndex(where: { $0.id == lesson.phrase.id }) { phrases[i] = lesson.phrase; return true }
        guard lesson.replaced == nil, phrases.count < Vocabulary.limit else { return false }
        phrases.insert(lesson.phrase, at: 0)
        return true
    }
}
