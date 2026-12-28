import Foundation

// Never deliver returns, tabs, escape sequences or other terminal controls.
func singleLine(_ text: String) -> String {
    text.components(separatedBy: CharacterSet.controlCharacters.union(.whitespacesAndNewlines))
        .filter { !$0.isEmpty }.joined(separator: " ")
}

// Noise can be transcribed as bare punctuation. That is not a dictation result.
func hasWords(_ text: String) -> Bool { text.contains { $0.isLetter || $0.isNumber } }

/// Chinese becomes Simplified. Japanese keeps its own characters: 電話 must not turn into 电话.
/// Japanese is recognized by its share of kana, so one の in a Chinese sentence does not count.
func simplified(_ text: String) -> String {
    var kana = 0, han = 0
    for scalar in text.unicodeScalars {
        switch scalar.value {
        case 0x3041...0x3096, 0x30A1...0x30FA, 0xFF66...0xFF9D: kana += 1
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF: han += 1
        default: break
        }
    }
    guard kana * 9 < han else { return text }
    return text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
}

enum InputMode: String, Codable, CaseIterable, Identifiable {
    case daily, prompt, coding, writing, raw
    var id: String { rawValue }
    var title: String {
        switch self {
        case .daily: return L("日常")
        case .prompt: return L("AI 指令")
        case .coding: return L("编程")
        case .writing: return L("写作")
        case .raw: return L("原文")
        }
    }
    var detail: String {
        switch self {
        case .daily: return L("轻度纠正同音词、口误和中文标点，保留聊天语气。")
        case .prompt: return L("整理开头的语气词、连续指令和技术词，保留原意。")
        case .coding: return L("仅校正技术词和词库用语，保持标点和语气。")
        case .writing: return L("去除开头的语气词，规范中文标点并补全句末标点。")
        case .raw: return L("跳过词库和纠错，保持识别器输出的单行文字。")
        }
    }
}

struct Phrase: Codable, Identifiable, Equatable {
    var id = UUID()
    var heard: String
    var written: String
    var enabled = true
}

/// Rules out most dictionary entries for a text without searching for each of them.
/// It only looks at how an entry starts, so it may say yes too often but never no by mistake.
struct TermFilter {
    private var singles = Set<UInt32>()
    private var pairs = Set<UInt64>()

    init(_ text: String) {
        // One character can be stored in several ways, such as é in one piece or as e with an accent.
        // Ignoring case also makes ß match ss.
        for form in [text, text.precomposedStringWithCanonicalMapping, text.decomposedStringWithCanonicalMapping,
                     text.uppercased(), text.folding(options: .caseInsensitive, locale: nil)] {
            var previous: UInt32?
            for scalar in form.unicodeScalars {
                let value = Self.fold(scalar.value)
                singles.insert(value)
                if let previous { pairs.insert(UInt64(previous) << 32 | UInt64(value)) }
                previous = value
            }
        }
    }

    func mayContain(_ term: String) -> Bool {
        var scalars = term.unicodeScalars.makeIterator()
        // Only plain letters, digits, signs and Han characters. Anything that could match in another form is searched for.
        guard let first = scalars.next().flatMap(Self.plain) else { return true }
        guard singles.contains(first) else { return false }
        guard let second = scalars.next().flatMap(Self.plain) else { return true }
        return pairs.contains(UInt64(first) << 32 | UInt64(second))
    }

    private static func plain(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar.value {
        case 0x21...0x7E, 0x3400...0x4DBF, 0x4E00...0x9FFF: return fold(scalar.value)
        default: return nil
        }
    }
    /// Lowercase, with the two other characters that match K and S when case is ignored.
    private static func fold(_ value: UInt32) -> UInt32 {
        switch value {
        case 0x41...0x5A: return value + 32
        case 0x212A: return 0x6B
        case 0x17F: return 0x73
        default: return value
        }
    }
}

struct Corrections: Codable, Equatable {
    var useDictionary = true
    var smart = true
    var phrases: [Phrase] = [
        Phrase(heard: "给特哈布", written: "GitHub"),
        Phrase(heard: "扣得克斯", written: "Codex"),
        Phrase(heard: "派森", written: "Python")
    ]

    /// What is wrong with an entry on its own.
    static func problem(_ phrase: Phrase) -> String? {
        if phrase.heard.isEmpty || phrase.written.isEmpty { return L("请填写识别词和替换文字") }
        if phrase.heard.count > 100 || phrase.written.count > 300 { return L("识别词限 100 字，替换文字限 300 字") }
        return nil
    }

    /// Every entry is usable and none is there twice. Asking `problem` for each would compare all pairs.
    var sound: Bool {
        var seen = Set<String>()
        return phrases.allSatisfy { Self.problem($0) == nil && seen.insert($0.heard.lowercased()).inserted }
    }

    func problem(_ phrase: Phrase) -> String? {
        if let problem = Self.problem(phrase) { return problem }
        if phrases.contains(where: { $0.id != phrase.id && $0.heard.lowercased() == phrase.heard.lowercased() }) {
            return L("词库已有这个识别词，请编辑原词条")
        }
        return nil
    }

    struct Edit: Equatable {
        let range: NSRange
        let output: String
        /// The dictionary entry behind it. nil for a built-in rule.
        var term: UUID?
    }

    /// What the dictionary alone changes in a single line, in order. The same matching as in a dictation.
    func entries(in text: String) -> [Edit] {
        var words = self
        words.smart = false
        guard useDictionary, !text.isEmpty else { return [] }
        return words.edits(text, mode: .writing).0.sorted { $0.range.location < $1.range.location }
    }

    // Evaluate all patterns on the original input. Higher priority spans reserve
    // their range, so a replacement cannot trigger a second rule.
    func process(_ input: String, mode: InputMode) -> String {
        let text = singleLine(input)
        guard mode != .raw, smart || useDictionary, !text.isEmpty else { return text }
        let (edits, protectedEnd) = self.edits(text, mode: mode)
        let result = NSMutableString(string: text)
        for edit in edits.sorted(by: { $0.range.location > $1.range.location }) {
            result.replaceCharacters(in: edit.range, with: edit.output)
        }
        var output = singleLine(result as String)
        if output.isEmpty { return text }
        if smart, mode == .writing, !protectedEnd, output.last?.isLetter == true,
           output.range(of: #"\p{Han}$"#, options: .regularExpression) != nil {
            output += Self.asks(output) ? "？" : "。"
        }
        return output
    }

    private func edits(_ text: String, mode: InputMode) -> ([Edit], Bool) {
        let whole = NSRange(text.startIndex..., in: text)
        var edits: [Edit] = []
        var reserved = IndexSet()
        var protectedEnd = false

        func matches(_ pattern: String, _ replacement: String? = nil, literal: Bool = false, term: UUID? = nil, where allowed: (NSRange) -> Bool = { _ in true }) {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
            for match in re.matches(in: text, range: whole) {
                let r = match.range
                let span = r.location..<NSMaxRange(r)
                guard r.length > 0, !reserved.intersects(integersIn: span), allowed(r) else { continue }
                reserved.insert(integersIn: span)
                guard let replacement else {
                    if NSMaxRange(r) == whole.length { protectedEnd = true }
                    continue
                }
                let value = literal ? replacement : re.replacementString(for: match, in: text, offset: 0, template: replacement)
                edits.append(Edit(range: r, output: value, term: term))
            }
        }

        let word = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
        let filter = TermFilter(text)
        let terms: [(pattern: String, output: String, dotted: Bool, id: UUID)] = !useDictionary ? [] :
            phrases.filter { $0.enabled && filter.mayContain($0.heard) }.sorted(by: { $0.heard.count > $1.heard.count }).compactMap { term in
                let key = singleLine(term.heard)
                let value = singleLine(term.written)
                guard let first = key.unicodeScalars.first, let last = key.unicodeScalars.last, !value.isEmpty,
                      text.range(of: key, options: .caseInsensitive) != nil else { return nil }
                let left = word.contains(first) ? #"(?<![a-z0-9_])"# : ""
                let right = word.contains(last) ? #"(?![a-z0-9_])"# : ""
                return (left + NSRegularExpression.escapedPattern(for: key) + right, value, key.contains("."), term.id)
            }
        // Before the protected spans below, which would hold on to the dots in "O.S." and "15.2".
        // Code, paths and the user's own words still come first.
        if smart {
            let versions = SystemVersion.edits(text)
            if !versions.isEmpty {
                var taken = IndexSet()
                for pattern in [SystemVersion.untouched] + terms.map(\.pattern) {
                    guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
                    for match in re.matches(in: text, range: whole) where match.range.length > 0 {
                        taken.insert(integersIn: match.range.location..<NSMaxRange(match.range))
                    }
                }
                for (range, output) in versions {
                    let span = range.location..<NSMaxRange(range)
                    guard !taken.intersects(integersIn: span) else { continue }
                    reserved.insert(integersIn: span)
                    edits.append(Edit(range: range, output: output))
                }
            }
        }

        // The pattern below would hold on to an entry like node.js. It may change when it stands alone,
        // not inside code, an address, a path or a longer name such as my-node.js or node.js.map.
        let dotted = terms.filter { $0.dotted }
        if !dotted.isEmpty {
            let kept = (try? NSRegularExpression(pattern: SystemVersion.untouched, options: [.caseInsensitive]))?
                .matches(in: text, range: whole).map(\.range) ?? []
            for term in dotted {
                matches(#"(?<![a-z0-9_./\\@-])"# + term.pattern + #"(?![/\\@-]|\.[a-z0-9_])"#, term.output, literal: true, term: term.id) { range in
                    !kept.contains { NSIntersectionRange($0, range).length > 0 }
                }
            }
        }
        // Common inline code, URLs, addresses, filesystem paths and flags.
        matches(#"`[^`]*(?:`|$)|(?:[a-z]+://|www\.|(?:~|\.{1,2})?/|[a-z]:\\|--)[^\s，。！？；、]+|[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}|[a-z0-9_-]+(?:\.[a-z0-9_-]+)+|[a-z0-9_.-]+/[^\s，。！？；、]+"#)
        for term in terms { matches(term.pattern, term.output, literal: true, term: term.id) }
        if smart {
            for (range, output) in SpokenVersion.edits(text) {
                let span = range.location..<NSMaxRange(range)
                guard !reserved.intersects(integersIn: span) else { continue }
                reserved.insert(integersIn: span)
                edits.append(Edit(range: range, output: output))
            }
            func term(_ pattern: String, _ output: String) {
                matches("(?<![a-z0-9_])(?:" + pattern + ")(?![a-z0-9_])", output)
            }
            term("git[ -]?hub", "GitHub")
            term("v[ ]?s[ ]?code", "VS Code")
            term("chat[ ]?g[ ]?p[ ]?t", "ChatGPT")
            term("open[ ]?ai", "OpenAI")
            term("python", "Python")
            term("sayfall", "Sayfall")
            if mode == .coding || mode == .prompt {
                for script in ["dev", "build", "test", "start"] {
                    term("npm (?:rune|run) " + script, "npm run " + script)
                }
                term("type[ ]?script", "TypeScript")
                term("java[ ]?script", "JavaScript")
                term("codex", "Codex")
                term("api", "API")
                term("json", "JSON")
                term("docker", "Docker")
                term("sql", "SQL")
            }
            if mode != .coding {
                if mode == .prompt || mode == .writing {
                    matches("^(?:嗯+|呃+|额+)[,，、 ]+(?:那个[,，、 ]+)?(?=.{2})", "")
                }
                if mode == .prompt {
                    matches("[，,。] *(?=第[二三四五六七八九十]步)", "；")
                    matches("(?<=第[一二三四五六七八九十]步)[，,]", "，")
                }
                // Avoid rewriting ambiguous homophones outside their intended context.
                matches("登陆(?=账号|账户|系统|网站|网页|后台|客户端|界面|页面|密码|验证码|失败|成功)", "登录")
                matches("(?<=请)在(?=试一次|发一遍|说一遍|检查一遍|运行一次)", "再")
                matches("以经(?=完成|收到|发送|安装|打开|提交|上线|下载)", "已经")
                matches("截止(?=目前)", "截至")
                matches("(?<=文件)夹夹(?=里|中|下)", "夹")
                matches("会议是(?=在(?:[一二三四五六七八九十0-9负地]+[楼层]|[东南西北][区座]|[A-Za-z][0-9]{2,})(?:[，,。 ]*房间号|[，,。 ]*门牌号))", "会议室")
                matches("(?<=[上下]午)([一二三四五六七八九十0-9]{1,3})点办(?=开会|见面|出发|提醒)", "$1点半")
                matches(#"(帮我|我想要|我想|请把|请帮我|然后|这个)[，, ]?\1(?=[\p{Han}a-z0-9])"#, "$1")
                matches("(?<=\\p{Han}), *(?=[^0-9]|$)", "，")
                matches("(?<=\\p{Han})\\? *", "？")
                matches("(?<=\\p{Han})! *", "！")
                matches(#"(?<=\p{Han})\.(?= |$) *"#, "。")
                matches("([，。])\\1+", "$1")

            }
        }
        return (edits, protectedEnd)
    }

    // "我没说什么" is a statement. "有没有什么" and "为什么没说什么" are questions.
    private static func asks(_ text: String) -> Bool {
        guard text.hasSuffix("吗") || text.hasSuffix("么") || text.hasSuffix("呢") else { return false }
        guard text.hasSuffix("什么") else { return true }
        let clause = text.components(separatedBy: CharacterSet(charactersIn: "，。！？；")).last ?? text
        let question = clause.range(of: #"(.)[不没]\1|为什么|怎么"#, options: .regularExpression) != nil
        return question || clause.range(of: "[没不别未无]", options: .regularExpression) == nil
    }
}

/// "M O S十五G以上" is macOS 15 及以上. Recognizers lose the soft end of "Mac" and hear 及 as 级, 集 or G.
/// Changes nothing unless a system name and a plausible version stand together.
enum SystemVersion {
    /// Inline code, addresses, paths and flags.
    static let untouched = #"`[^`]*(?:`|$)|(?:[a-z]+://|www\.|(?:~|\.{1,2})?/|[a-z]:\\|--)[^\s，。！？；、]+|[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}|[a-z0-9_.-]+/[^\s，。！？；、]+"#

    // 1 a clear name, 2 a misheard macOS, 3 the version, 4 what 及 was heard as, 5 the limit
    private static let pattern = try! NSRegularExpression(pattern:
        #"(?<![a-z0-9_.\-])(?:(mac[ ]?o[ .]{0,2}s|ipad[ ]?o[ ]?s|i[ ]?o[ ]?s|watch[ ]?os|tv[ ]?os|vision[ ]?os|windows|android|安卓)"# +
        #"|((?:m|mate?|meta?|med|麦克)[ ]?o[ .]{0,2}s))\.?[ ]*"# +
        #"([0-9]{1,2}(?:\.[0-9]{1,2}){0,2}|[幺零一二三四五六七八九十]{1,3}(?:点[零一二三四五六七八九]{1,2}){0,2})"# +
        #"(?:[ ]*([及级集即]|g)?[ ]*(以上|以下))?"#, options: [.caseInsensitive])
    private static let names = ["mac": "macOS", "ipad": "iPadOS", "ios": "iOS", "watch": "watchOS", "tv": "tvOS",
                                "vision": "visionOS", "windows": "Windows", "android": "Android", "安卓": "安卓"]
    // 十五个, 15%, 10 年: a count of something, not a version.
    private static let counted = #"^(?:[0-9a-z%％]|\.[0-9])|^[ ]*[幺零一二三四五六七八九十百千万亿个台种款次位人名条项张本件套步章节级倍块元年月日天周点分秒号]"#
    // "iOS 15G 以上的空间" is a size.
    private static let sizes = #"^[ ]*的?[ ]*(?:可用|剩余|运行)?[ ]*(?:空间|内存|显存|存储|硬盘|磁盘|容量|流量|大小|文件|安装包)"#

    static func edits(_ text: String) -> [(range: NSRange, output: String)] {
        let source = text as NSString
        return pattern.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { match in
            func group(_ index: Int) -> String? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : source.substring(with: range)
            }
            func next(_ pattern: String) -> Bool {
                source.substring(from: NSMaxRange(match.range)).range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
            }
            guard let spoken = group(3), let version = digits(spoken), let major = Int(version.prefix { $0 != "." }) else { return nil }
            let limit = group(5)
            var name = "macOS"
            if let clear = group(1) {
                let key = clear.lowercased().filter { $0 != " " && $0 != "." }
                name = names.first { key.hasPrefix($0.key) }?.value ?? clear
            } else if limit == nil, !next("^[ ]*(?:或更[高新低早]|或以[上下]|版本)") { return nil }
            guard (name == "macOS" ? 10...40 : 5...40).contains(major) else { return nil }
            if limit == nil {
                // A single Chinese numeral is too often something else: iOS 五个问题.
                guard !next(counted), spoken.count > 1 || spoken.first!.isASCII else { return nil }
            } else if group(4)?.lowercased() == "g" {
                // 5G, memory sizes and systems that are often mentioned with them stay as they are.
                guard !["Windows", "Android", "安卓"].contains(name), major >= 10, major != 16, major != 32, !next(sizes) else { return nil }
            }
            let end = limit.map { (group(4) == nil ? " " : " 及") + $0 } ?? (next(#"^\p{Han}"#) ? " " : "")
            return (match.range, name + " " + version + end)
        }
    }

    /// 15.2, 十五, 二十六, 幺五 and 十五点二 as digits.
    static func digits(_ spoken: String) -> String? {
        if spoken.first?.isASCII == true { return spoken }
        let values: [Character: Int] = ["零": 0, "幺": 1, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let parts = spoken.split(separator: "点", omittingEmptySubsequences: false)
        let major = parts[0]
        let number: Int
        if let ten = major.firstIndex(of: "十") {
            let before = major[..<ten], after = major[major.index(after: ten)...]
            guard before.count < 2, after.count < 2, after.first != "十" else { return nil }
            number = (before.first.map { values[$0] ?? 0 } ?? 1) * 10 + (after.first.map { values[$0] ?? 0 } ?? 0)
        } else {
            guard major.count < 3 else { return nil }
            number = major.reduce(0) { $0 * 10 + (values[$1] ?? 0) }
        }
        guard parts.count > 1 else { return String(number) }
        return ([String(number)] + parts.dropFirst().map { $0.map { String(values[$0] ?? 0) }.joined() }).joined(separator: ".")
    }
}

/// 一点一三点零 is 1.13.0. Times and lists such as 九点十点十一点 use the same words, so this needs a reason to believe it.
enum SpokenVersion {
    private static let digits = "幺零〇一二三四五六七八九"
    private static let pattern = try! NSRegularExpression(pattern:
        "(?<![0-9.第" + digits + "十百千万两点])((?:[0-9]{1,3}|[" + digits + "十]{1,3})(?:点(?:[0-9]{1,3}|[" + digits + "十]{1,3})){2,3})" +
        // Not when it goes on as a number, a time or a count.
        "(?![0-9.点" + digits + "十百千万两半分刻整钟多几]|[ ]*[个人号日月年块元位次条岁度倍折])")
    private static let named = #"(?:版本号?|version|\bv|\bip|地址)[是为叫从到 ：:]{0,3}$"#

    static func edits(_ text: String) -> [(range: NSRange, output: String)] {
        let source = text as NSString
        return pattern.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { match in
            let parts = source.substring(with: match.range).components(separatedBy: "点")
            let before = source.substring(with: NSRange(location: max(0, match.range.location - 12), length: min(12, match.range.location)))
            guard parts.contains(where: unlikeTime) ||
                    before.range(of: named, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
            let numbers = parts.compactMap(number)
            return numbers.count == parts.count ? (match.range, numbers.joined(separator: ".")) : nil
        }
    }

    /// Nobody says a time as 一三 or stops at 零. Minutes such as 零五 are common though.
    private static func unlikeTime(_ part: String) -> Bool {
        if ["零", "〇", "0"].contains(part) { return true }
        return part.count > 1 && !part.contains("十") && !"零〇0123456789".contains(part.first!)
    }

    /// 十三 is 13 and so is 一三.
    private static func number(_ part: String) -> String? {
        if part.first!.isASCII { return part.allSatisfy(\.isASCII) ? part : nil }
        let values: [Character: Int] = ["幺": 1, "零": 0, "〇": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        guard let ten = part.firstIndex(of: "十") else { return part.map { String(values[$0]!) }.joined() }
        let tens = part[..<ten], ones = part[part.index(after: ten)...]
        guard tens.count < 2, ones.count < 2, ones.first != "十", tens.first.map({ values[$0]! > 0 }) ?? true, ones.first.map({ values[$0]! > 0 }) ?? true else { return nil }
        return String((tens.first.map { values[$0]! } ?? 1) * 10 + (ones.first.map { values[$0]! } ?? 0))
    }
}
