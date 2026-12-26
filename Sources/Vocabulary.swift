import Foundation

/// Reads and writes the dictionary as a table, and decides what an import would change.
enum Vocabulary {
    /// Launch and matching were measured with this many entries.
    static let limit = 5000
    static let largestFile = 8 * 1_048_576

    struct Row: Equatable {
        let line: Int
        let heard: String
        let written: String
        var enabled: Bool? = nil
    }

    // MARK: Reading

    /// UTF-8, UTF-16 with a mark, or the encoding Excel uses on Chinese systems. Nil for anything that is not text.
    static func text(from data: Data) -> String? {
        let text: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { text = String(data: data, encoding: .utf16) }
        else {
            let chinese = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: String.Encoding(rawValue: chinese))
        }
        guard let text, !text.unicodeScalars.contains(where: { $0.value < 32 && ![9, 10, 13].contains($0.value) }) else { return nil }
        return text
    }

    /// One entry per line: what was heard, the replacement and optionally whether it is enabled.
    /// Each line may use a tab, a comma or a Chinese comma. Quotes work as in any CSV file.
    static func rows(_ text: String) -> [Row] {
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }
        var rows = [Row](), at = 0, line = 1, first = true
        while at < scalars.count {
            let (fields, end) = record(scalars, at)
            let start = line
            for i in at..<end where scalars[i] == "\n" || (scalars[i] == "\r" && (i + 1 == scalars.count || scalars[i + 1] != "\n")) { line += 1 }
            at = end
            guard let row = row(fields, line: start) else { continue }
            if first, isHeader(fields.values) { first = false; continue }
            first = false
            rows.append(row)
        }
        return rows
    }

    private typealias Record = (fields: (values: [String], mark: String), end: Int)
    private static func record(_ s: [Unicode.Scalar], _ at: Int) -> Record {
        for quotes in [true, false] {
            for mark in ["\t", ",", "，"] as [Unicode.Scalar] {
                if let found = split(s, at, mark, quotes: quotes), found.fields.values.count > 1 { return found }
            }
        }
        return split(s, at, "\t", quotes: false)!
    }

    /// Nil if a quoted field does not end properly. Then the quote is part of the text.
    private static func split(_ s: [Unicode.Scalar], _ start: Int, _ mark: Unicode.Scalar, quotes: Bool) -> Record? {
        var values = [String](), field = String.UnicodeScalarView(), at = start
        func ends(_ i: Int) -> Bool { i >= s.count || s[i] == "\n" || s[i] == "\r" }
        while true {
            if quotes, at < s.count, s[at] == "\"", field.isEmpty {
                at += 1
                while true {
                    guard at < s.count else { return nil }
                    if s[at] == "\"" {
                        if at + 1 < s.count, s[at + 1] == "\"" { field.append("\""); at += 2; continue }
                        at += 1
                        break
                    }
                    field.append(s[at]); at += 1
                }
                guard ends(at) || s[at] == mark else { return nil }
            }
            while !ends(at), s[at] != mark { field.append(s[at]); at += 1 }
            values.append(String(field))
            field = String.UnicodeScalarView()
            if ends(at) { break }
            at += 1
        }
        if at < s.count { at += s[at] == "\r" && at + 1 < s.count && s[at + 1] == "\n" ? 2 : 1 }
        return ((values, String(mark)), at)
    }

    private static let on: Set<String> = ["是", "yes", "true", "1"], off: Set<String> = ["否", "no", "false", "0"]
    private static func row(_ fields: (values: [String], mark: String), line: Int) -> Row? {
        var values = fields.values.map(singleLine)
        while values.count > 2, values.last == "" { values.removeLast() } // Spreadsheets add empty columns.
        guard values.contains(where: { !$0.isEmpty }) else { return nil }
        var enabled: Bool?
        if values.count == 3, let last = values.last?.lowercased(), on.contains(last) || off.contains(last) {
            enabled = on.contains(last)
            values.removeLast()
        }
        // A comma in the replacement: hello,Hello, world
        let written = values.count > 2 ? singleLine(fields.values.dropFirst().joined(separator: fields.mark)) : values.count > 1 ? values[1] : ""
        return Row(line: line, heard: values[0], written: written, enabled: enabled)
    }
    /// The first line of an exported file, whichever language it was saved in.
    private static func isHeader(_ values: [String]) -> Bool {
        func names(_ key: String) -> [String] { (L10n.table[key] ?? []).map { $0.lowercased() } }
        let cells = values.map { singleLine($0).lowercased() }
        return cells.count > 1 && names("识别到的文字").contains(cells[0]) && names("替换为").contains(cells[1])
    }

    // MARK: Writing

    static func csv(_ phrases: [Phrase]) -> String {
        func field(_ text: String) -> String {
            let plain = !text.contains { "\",，\t\r\n".contains($0) } && text == text.trimmingCharacters(in: .whitespaces)
            return plain ? text : "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        let chinese = [.hans, .hant].contains(L10n.current)
        let lines = [[L("识别到的文字"), L("替换为"), L("启用")]] + phrases.map { [$0.heard, $0.written, $0.enabled ? (chinese ? "是" : "yes") : (chinese ? "否" : "no")] }
        // The mark at the start lets Excel recognize Chinese text.
        return "\u{FEFF}" + lines.map { $0.map(field).joined(separator: ",") + "\r\n" }.joined()
    }

    // MARK: Deciding

    struct Plan {
        struct Conflict: Identifiable {
            let now: Phrase
            let written: String
            let enabled: Bool?
            var id: UUID { now.id }
        }
        struct Skipped: Identifiable {
            let line: Int
            let reason: String
            var id: Int { line }
        }
        fileprivate(set) var added = [Phrase]()
        fileprivate(set) var conflicts = [Conflict]()
        fileprivate(set) var skipped = [Skipped]()
        fileprivate(set) var same = 0
        /// How many entries would have to go before this fits.
        fileprivate(set) var excess = 0

        /// New entries come first, in their order. A replaced entry keeps its place, and its state unless the table has one.
        func applied(to phrases: [Phrase], replacing chosen: Set<UUID>) -> [Phrase] {
            let changes = Dictionary(uniqueKeysWithValues: conflicts.filter { chosen.contains($0.id) }.map { ($0.id, $0) })
            return added + phrases.map { phrase in
                guard let change = changes[phrase.id] else { return phrase }
                return Phrase(id: phrase.id, heard: phrase.heard, written: change.written, enabled: change.enabled ?? phrase.enabled)
            }
        }
    }

    static func plan(_ rows: [Row], for phrases: [Phrase]) -> Plan {
        var plan = Plan(), seen = [String: Row]()
        let known = Dictionary(phrases.map { ($0.heard.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        for row in rows {
            let phrase = Phrase(heard: row.heard, written: row.written, enabled: row.enabled ?? true), key = row.heard.lowercased()
            if let problem = Corrections.problem(phrase) { plan.skipped.append(.init(line: row.line, reason: problem)); continue }
            if let earlier = seen[key] {
                if earlier.written == row.written { plan.same += 1 }
                else { plan.skipped.append(.init(line: row.line, reason: L("与第 %@ 行的识别词重复", String(earlier.line)))) }
                continue
            }
            seen[key] = row
            if let now = known[key] {
                if now.written == row.written { plan.same += 1 }
                else { plan.conflicts.append(.init(now: now, written: row.written, enabled: row.enabled)) }
            } else { plan.added.append(phrase) }
        }
        plan.excess = plan.added.isEmpty ? 0 : max(0, phrases.count + plan.added.count - limit)
        return plan
    }
}
