import Foundation

/// One change to the marks between two words. Counts UTF-16 units in the text of the first pass.
struct Stop: Codable, Equatable {
    var at: Int
    var length: Int
    var text: String
}

/// Cutting at pauses puts a full stop wherever someone hesitates. The same audio in one stretch has better marks but may
/// lack sentences. So the words always stay those of the first pass, and only marks between words that agree are taken over.
enum Punctuation {
    private struct Word { let range: NSRange; let text: String; let key: String }
    private static let words = try! NSRegularExpression(pattern: #"[\p{Han}\p{Hiragana}\p{Katakana}ー]|[\p{L}\p{M}\p{N}]+(?:['’.\-%][\p{L}\p{M}\p{N}]+)*"#)
    private static let marks = CharacterSet(charactersIn: "，。？！,.?!"), ends = CharacterSet(charactersIn: "。？！.?!")
    /// How many words before and after have to agree.
    private static let near = 3

    private static func split(_ text: String) -> [Word] {
        let source = text as NSString
        return words.matches(in: text, range: NSRange(location: 0, length: source.length)).map {
            let word = source.substring(with: $0.range)
            return Word(range: $0.range, text: word, key: word.lowercased())
        }
    }
    /// The words around each gap, for those that are there once. Past the start or end counts as a word of its own.
    private static func places(_ all: [Word]) -> [[String]: Int] {
        var found = [[String]: Int](), twice = Set<[String]>()
        guard all.count > 1 else { return [:] }
        for index in 0..<(all.count - 1) {
            let key = ((index - near + 1)...(index + near)).map { all.indices.contains($0) ? all[$0].key : $0 < 0 ? "^" : "$" }
            if found.updateValue(index, forKey: key) != nil { twice.insert(key) }
        }
        return found.filter { !twice.contains($0.key) }
    }
    private static func only(_ text: String) -> Bool { text.unicodeScalars.allSatisfy { marks.contains($0) || $0 == " " } }
    private static func has(_ text: String, _ set: CharacterSet) -> Bool { text.unicodeScalars.contains(where: set.contains) }
    static func wide(_ character: Character?) -> Bool {
        guard let value = character?.unicodeScalars.first?.value else { return false }
        return (0x2E80...0x9FFF).contains(value) || (0xF900...0xFAFF).contains(value) || (0xFF00...0xFF9F).contains(value) || (0x20000...0x3FFFF).contains(value)
    }
    static func join(_ first: String, _ second: String) -> String {
        guard let last = first.last, let next = second.first else { return first + second }
        return first + (wide(last) && (wide(next) || !last.isLetter) ? "" : " ") + second
    }

    static func stops(_ first: String, _ second: String) -> [Stop] {
        let a = split(first), b = split(second), text = first as NSString, other = second as NSString
        let there = places(b)
        func gap(_ all: [Word], _ index: Int, _ source: NSString) -> NSRange {
            NSRange(location: NSMaxRange(all[index].range), length: all[index + 1].range.location - NSMaxRange(all[index].range))
        }
        var result: [Stop] = [], before = -1
        for (at, match) in places(a).compactMap({ key, at in there[key].map { (at, $0) } }).sorted(by: { $0.0 < $1.0 }) {
            guard match > before else { continue }
            before = match
            let range = gap(a, at, text), old = text.substring(with: range)
            var new = other.substring(with: gap(b, match, other))
            let left = a[at], right = a[at + 1]
            // 3. 5 is a number that was torn apart.
            guard only(old), only(new), !(left.text.last!.isNumber && right.text.first!.isNumber),
                  old.filter({ $0 != " " }) != new.filter({ $0 != " " }) else { continue }
            if new.allSatisfy({ $0 == " " }) { new = wide(left.text.last) && wide(right.text.first) ? "" : " " }
            else if wide(new.last(where: { $0 != " " })) { new = new.trimmingCharacters(in: .whitespaces) }
            var stop = Stop(at: range.location, length: range.length, text: new)
            // A sentence that no longer starts or ends here changes the case of one letter. US and us stay as they are.
            let word = b[match + 1].text
            if has(old, ends) != has(new, ends), word != right.text, word.dropFirst() == right.text.dropFirst() {
                let letter = String(right.text.first!)
                stop.length += (letter as NSString).length
                stop.text += String(word.first!)
            }
            result.append(stop)
        }
        return result
    }
}

/// Whisper writes "," and "?" after Chinese characters. After English words and numbers they stay as they are.
func chineseCommas(_ text: String) -> String {
    let marks: [Character: Character] = [",": "，", "?": "？", "!": "！"]
    var last: Character?
    return String(text.map { one in
        defer { last = one }
        return Punctuation.wide(last) ? marks[one] ?? one : one
    })
}
