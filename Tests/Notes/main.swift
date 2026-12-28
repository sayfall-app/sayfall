import Foundation

// Invented notes in a temporary folder. Never touches the user's own notes or settings.
var checks = 0
func check(_ ok: Bool, _ what: String = "", line: UInt = #line) {
    precondition(ok, "Notes check failed at line \(line) \(what)")
    checks += 1
}
final class MemoryDefaults: UserDefaults {
    var values = [String: Any]()
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}
setvbuf(stdout, nil, _IONBF, 0)
let manager = FileManager.default
let root = manager.temporaryDirectory.appendingPathComponent("sayfall-notes-\(getpid())")
try manager.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? manager.removeItem(at: root) }
var number = 0
func folder() -> URL {
    number += 1
    let url = root.appendingPathComponent("folder-\(number)", isDirectory: true)
    try! manager.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
let date = "2026-12-27"
extension NoteDay { func edited(_ index: Int, body: String) -> Data? { try? editing(index, body: body) } }
func day(_ text: String) -> NoteDay { NoteDay(Data(text.utf8), date: date)! }
func string(_ data: Data?) -> String { data.map { String(decoding: $0, as: UTF8.self) } ?? "nil" }
func note(_ time: String, _ body: String, _ label: String? = nil) -> NoteText { NoteText(time: time, label: label, body: body) }

// MARK: The format

let first = NoteDay.adding(note("09:12", "官网首页要加一段演示。"), to: nil, date: date)!
check(string(first) == "# 2026-12-27\n\n## 09:12\n\n官网首页要加一段演示。\n")
let second = NoteDay.adding(note("09:12", "官网首页要加一段演示。"), to: first, date: date)!
check(string(second) == string(first) + "\n## 09:12\n\n官网首页要加一段演示。\n")
let third = NoteDay.adding(note("15:05", "买一个支架，要能夹在", "不完整"), to: second, date: date)!
do {
    let day = NoteDay(third, date: date)!
    check(day.entries.map(\.time) == ["09:12", "09:12", "15:05"] && day.preface.isEmpty)
    check(day.entries.map(\.incomplete) == [false, false, true] && day.entries[2].body == "买一个支架，要能夹在")
    check(string(day.completing(2)).hasSuffix("## 15:05\n\n买一个支架，要能夹在\n"))
    // Two equal notes in the same minute: only the chosen one changes.
    let edited = NoteDay(day.edited(1, body: "改过的第二条")!, date: date)!
    check(edited.entries.map(\.body) == ["官网首页要加一段演示。", "改过的第二条", "买一个支架，要能夹在"])
    let cut = day.removing(1)
    check(cut.data == Data((string(first) + "\n## 15:05 · 不完整\n\n买一个支架，要能夹在\n").utf8))
    // Editing without a change gives the same bytes.
    for index in 0..<3 { check(day.edited(index, body: day.entries[index].body) == third) }
}
// The mark is known in every interface language, other labels are only shown.
for word in L10n.table["不完整"]! { check(day("## 10:00 · \(word)\n\nx\n").entries[0].incomplete, word) }
check(day("## 10:00 · 开会\n\nx\n").entries[0].label == "开会" && !day("## 10:00 · 开会\n\nx\n").entries[0].incomplete)
for bad in ["## 24:00", "## 9:12", "### 09:12", "## 09:12 开会", " ## 09:12", "##09:12", "## 09:60", "## 09:123"] {
    check(day(bad + "\n\nx\n").entries.isEmpty, bad)
}
check(day("## 09:12  \nx").entries[0].body == "x")
// Text around the notes. What another program adds at the end belongs to the last note.
do {
    let text = "# 2026-12-27\n\n早上的计划\n\n## 09:12\n\n一\n\n别处加的一段\n\n## 10:00\n二\n\n最后加的\n"
    let day = day(text)
    check(day.preface == "早上的计划" && day.entries.map(\.body) == ["一\n\n别处加的一段", "二\n\n最后加的"])
    check(day.entries.allSatisfy { $0.body.contains("\n") })
    check(string(day.edited(0, body: "新")) == text.replacingOccurrences(of: "一\n\n别处加的一段", with: "新"))
    check(string(day.removing(1).data) == "# 2026-12-27\n\n早上的计划\n\n## 09:12\n\n一\n\n别处加的一段\n\n")
}
// Headings inside code are text. An open code block must not hide a new note.
do {
    let text = "## 09:12\n\n```\n## 10:00\n```\n\n~~~~ a\n~~~\n## 11:00\n~~~~\n"
    check(day(text).entries.count == 1)
    check(NoteDay.adding(note("12:00", "新"), to: Data(text.utf8), date: date) != nil)
    for open in ["## 09:12\n\n```\ncode\n", "## 09:12\n\n~~~ x\n```\n", "```\n"] { check(NoteDay.adding(note("12:00", "新"), to: Data(open.utf8), date: date) == nil, open) }
    check(day("## 09:12\n\na\n\n## 10:00\n\nb\n").edited(0, body: "```\nopen") == nil)
    check(day("## 09:12\n\na\n").edited(0, body: "```\nopen") == nil) // The next recording would not fit in.
    check(day("## 09:12\n\n`` ` ``\n```a`b\n## 10:00\n").entries.count == 2)
}
// Several lines, indentation, empty lines and a heading typed by the user.
do {
    let body = "    缩进\n- 一\n  - 二\n\n\n```\ncode  \n```\n# 标题  结尾"
    let once = day("## 09:12\n\na\n\n## 10:00\n\nb\n").edited(0, body: "\n\n" + body + "\n \n")!
    check(string(once) == "## 09:12\n\n" + body + "\n\n## 10:00\n\nb\n" && NoteDay(once, date: date)!.entries[0].body == body)
    // An edit never makes two notes out of one, or an empty one.
    for body in ["a\n\n## 10:00\n\nb", "## 10:00", "a\r\n## 10:00 · 不完整  \r\nb", "```\n```\n## 10:00"] {
        check(day("## 09:12\n\na\n").edited(0, body: body) == nil && NoteDay.flaw(body)?.failure == .heading, body)
        check(NoteDay.adding(note("11:00", body), to: nil, date: date) == nil, body)
    }
    check(NoteDay.flaw("a\n\n## 10:00")?.line == 2 && NoteDay.flaw("a\n~~~\n## 10:00")?.line == 1 && NoteDay.flaw("a\n~~~\n## 10:00")?.failure == .unclosed)
    for body in ["```\n## 10:00\n```", "\\## 10:00", "## 10:00 开会", " ## 10:00", "### 10:00"] { check(NoteDay.flaw(body) == nil && day("## 09:12\n\na\n").edited(0, body: body) != nil, body) }
    let empty = day("## 09:12\n\n## 10:00\n\nb\n").edited(0, body: "补上")!
    check(NoteDay(empty, date: date)!.entries.map(\.body) == ["补上", "b"])
    check(NoteDay(day("## 09:12").edited(0, body: "补上")!, date: date)!.entries.map(\.body) == ["补上"])
    for body in ["", " \n\t\n", "　"] { check(day("## 09:12\n\na\n\n## 10:00\n\nb").edited(0, body: body) == nil) }
    check(string(day("## 09:12\n\n## 10:00\n\nb").edited(0, body: " ")) == "## 09:12\n\n## 10:00\n\nb")
}
// Only the changed lines are written. Mixed line ends, spaces and combined characters elsewhere stay byte for byte.
do {
    let head = "\u{FEFF}# 2026-12-27\r\n\r\n## 09:12\n\n", tail = "  \r\n\n## 10:00\r\n别的\n一条"
    let core = "一\r\n  二  \n\r\n👩‍👩‍👧 e\u{301}\n\t三\r\n四\n五"
    func edit(_ change: (String) -> String, _ expected: String, line: UInt = #line) {
        let day = day(head + core + tail)
        let result = day.edited(0, body: change(day.entries[0].body))
        check(result == Data((head + expected + tail).utf8), string(result).debugDescription, line: line)
    }
    edit({ $0 }, core)
    edit({ $0.replacingOccurrences(of: "三", with: "叁") }, core.replacingOccurrences(of: "三", with: "叁"))
    edit({ "新" + $0 + "尾" }, "新" + core + "尾")
    edit({ $0.replacingOccurrences(of: "一\n", with: "壹\n").replacingOccurrences(of: "四\n五", with: "肆\n伍") }, core.replacingOccurrences(of: "一\r", with: "壹\r").replacingOccurrences(of: "四\n五", with: "肆\n伍"))
    edit({ $0 + "\n六\n七" }, core + "\n六\n七")
    edit({ "零\n" + $0 }, "零\r\n" + core)
    edit({ $0.replacingOccurrences(of: "\n四\n五", with: "") }, core.replacingOccurrences(of: "\r\n四\n五", with: ""))
    edit({ $0.replacingOccurrences(of: "一\n", with: "") }, core.replacingOccurrences(of: "一\r\n", with: ""))
    edit({ $0.replacingOccurrences(of: "\t三\n", with: "\t三\n插\n") }, core.replacingOccurrences(of: "\t三\r\n", with: "\t三\r\n插\r\n"))
    edit({ $0.replacingOccurrences(of: "e\u{301}", with: "\u{E9}") }, core.replacingOccurrences(of: "e\u{301}", with: "\u{E9}", options: .literal))
    // Random changes: reads back as typed, and nothing outside of the note moves.
    var seed: UInt64 = 7
    func random(_ below: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(below)) }
    var good = 0
    for _ in 0..<400 {
        let old = (0..<(1 + random(9))).map { _ in ["甲", "乙", "", "  丙"][random(4)] + ["\n", "\r\n"][random(2)] }.joined() + "末"
        let day = day(head + old + tail)
        var lines = day.entries[0].body.components(separatedBy: "\n")
        for _ in 0..<(1 + random(4)) {
            let at = random(lines.count)
            switch random(3) { case 0: lines[at] = "改\(random(9))"; case 1: lines.insert("插\(random(9))", at: at); default: if lines.count > 1 { lines.remove(at: at) } }
        }
        guard lines.contains(where: { !$0.isEmpty }) else { good += 1; continue }
        while lines.first == "" { lines.removeFirst() }
        while lines.last == "" { lines.removeLast() }
        let body = lines.joined(separator: "\n")
        guard let data = day.edited(0, body: body), let result = NoteDay(data, date: date) else { continue }
        // Up to the first note and from its last character on, nothing changes.
        let before = Data(head.utf8), after = day.data[day.entries[0].core.upperBound...]
        if result.entries[0].body == body, result.entries[1] .body == day.entries[1].body, data.starts(with: before), data.suffix(after.count) == after { good += 1 }
    }
    check(good == 400, "\(good)")
    let start = ProcessInfo.processInfo.systemUptime
    let long = (0..<5000).map { "第\($0)行" }
    check(day("## 09:12\n\n" + long.joined(separator: "\n")).edited(0, body: long.map { $0 + "改" }.joined(separator: "\n")) != nil)
    check(ProcessInfo.processInfo.systemUptime - start < 2)
}
// Tasks: which lines are one, and that a click changes one byte.
do {
    func tasks(_ body: String) -> [Int] { NoteMarkdown.blocks(body).compactMap { if case .task(_, _, _, let line) = $0 { return line } else { return nil } } }
    check(NoteMarkdown.blocks("- [ ] 甲\n  * [x] 乙\n+ [X]  丙") == [.task(0, false, "甲", 0), .task(1, true, "乙", 1), .task(0, true, "丙", 2)])
    check(tasks("   - [ ] 三格\n\n文字\n    - [ ] 四格") == [0])
    check(tasks("- 一\n    - [ ] 二\n        - [ ] 三\n\n    - [ ] 四") == [1, 2, 4])
    check(tasks("- 一\n          - [ ] 代码") == [] && tasks("\t- [ ] 代码") == [])
    check(tasks("```\n- [ ] 码\n```\n- [ ] 真\n~~~\n- [ ] 没完") == [3])
    check(tasks("- 一\n    ```\n- [ ] 码\n    ```\n- [ ] 说不准") == [])
    check(tasks("\\- [ ] 甲\n- \\[ ] 乙\n- [ ]\n- [ ]丙\n- [y] 丁\n> - [ ] 戊\n文字 - [ ] 己\n-      [ ] 庚\n1. [ ] 辛") == [])
    check(NoteMarkdown.blocks("> 一\n>二\n> > 三\n后") == [.quote(["一", "二", "> 三"]), .text("后")])
    check(NoteMarkdown.blocks("一\n\n---\n* * *\n- 二\n___\n三\n---\n四\n***\n--") == [.text("一"), .space, .rule, .rule, .bullet(0, "二"), .rule, .text("三"), .text("---"), .text("四"), .rule, .text("--")])
    let text = "## 09:12\r\n\r\n- [ ] 同\r\n- [ ] 同\n  - [X] 大写\n```\n- [ ] 同\n```\n\n## 09:12\n\n- [ ] 同\n"
    let day = day(text)
    func tick(_ index: Int, _ line: Int, _ done: Bool) -> String? { day.ticking(index, line: line, done: done).map { string($0) } }
    let bytes = [UInt8](text.utf8)
    func differs(_ new: String?) -> [Int]? { new.map { let new = [UInt8]($0.utf8); return new.count == bytes.count ? bytes.indices.filter { bytes[$0] != new[$0] } : [-1] } }
    check(differs(tick(0, 0, false)) == [15] && differs(tick(0, 1, false))!.count == 1 && differs(tick(0, 1, false)) != [15])
    check(tick(0, 2, true)!.contains("- [ ] 大写") && tick(1, 0, false)!.hasSuffix("- [x] 同\n") && differs(tick(1, 0, false))!.count == 1)
    check(tick(0, 0, true) == nil && tick(0, 4, false) == nil && tick(0, 9, false) == nil)
}
// Windows line ends, a byte order mark, no line end at the end, and a file that is not text.
do {
    let text = "\u{FEFF}# 2026-12-27\r\n\r\n## 09:12\r\n\r\n一\r\n二\r\n\r\n## 10:00\r\n\r\n三"
    let day = day(text)
    check(day.preface.isEmpty && day.entries.map(\.body) == ["一\n二", "三"])
    check(string(day.edited(0, body: "一\n四")) == text.replacingOccurrences(of: "二", with: "四"))
    check(string(NoteDay.adding(note("11:00", "五"), to: day.data, date: date)) == text + "\r\n\r\n## 11:00\r\n\r\n五\r\n")
    check(NoteDay(Data([0xFF, 0xFE, 0x41]), date: date) == nil && NoteDay.adding(note("11:00", "五"), to: Data([0xFF]), date: date) == nil)
}
// Every deletion can be put back byte for byte.
for index in 0..<3 {
    let day = NoteDay(third, date: date)!, cut = day.removing(index)
    let gone = RemovedNote(folder: root, date: date, bytes: cut.bytes, offset: cut.offset, before: third, base: cut.data, note: note("09:12", ""))
    check(gone.restored(in: NoteDay(cut.data, date: date)!) == third)
}
check(NoteDate.date("2026-02-30") == nil && NoteDate.date("2026-1-2") == nil && NoteDate.date("notes") == nil && NoteDate.date(date) != nil)

// MARK: Files

struct Refused: Error {}
func read(_ folder: URL, _ day: String = date) -> String { string(try? Data(contentsOf: NoteFiles.url(folder, day))) }
func put(_ text: String, _ folder: URL, _ day: String = date) { try! Data(text.utf8).write(to: NoteFiles.url(folder, day), options: .atomic) }
func failure(_ work: () throws -> Void) -> NoteFailure? { do { try work(); return nil } catch { return error as? NoteFailure } }
do {
    let files = NoteFiles(), place = folder()
    var attempt: NoteFiles.Attempt?
    _ = try files.add(note("09:12", "一"), to: place, date: date, attempt: &attempt)
    check(read(place) == "# 2026-12-27\n\n## 09:12\n\n一\n")
    let mode = try manager.attributesOfItem(atPath: NoteFiles.url(place, date).path)[.posixPermissions] as? Int
    check(mode == 0o600)
    // Only real files named like a day, directly in the folder.
    put("x", place, "notes"); put("x", place, "2026-13-01")
    try manager.createDirectory(at: place.appendingPathComponent("2026-12-01.md"), withIntermediateDirectories: true)
    try manager.createSymbolicLink(at: NoteFiles.url(place, "2026-12-02"), withDestinationURL: NoteFiles.url(place, date))
    put("", place, "2025-12-27")
    check(try NoteFiles.days(place) == [date, "2025-12-27"])
    check(failure { _ = try files.add(note("10:00", "二"), to: place, date: "2026-12-02", attempt: &attempt) } == .unreadable)
    check(failure { _ = try NoteFiles.days(root.appendingPathComponent("gone")) } == .folder)
    check(failure { _ = try files.add(note("10:00", "二"), to: root.appendingPathComponent("gone"), date: date, attempt: &attempt) } == .folder)
    check(!manager.fileExists(atPath: root.appendingPathComponent("gone").path))
    // Notes added by Sayfall do not get in the way of an edit, anything else does.
    let base = try NoteFiles.read(place, date)!
    _ = try files.add(note("10:00", "二"), to: place, date: date, attempt: &attempt)
    _ = try files.add(note("10:01", "三"), to: place, date: date, attempt: &attempt)
    _ = try files.change(place, date, base: base) { $0.edited(0, body: "改")! }
    check(NoteDay(try NoteFiles.read(place, date)!, date: date)!.entries.map(\.body) == ["改", "二", "三"])
    let before = read(place)
    put(before + "外面加的\n", place)
    check(failure { _ = try files.change(place, date, base: Data(before.utf8)) { $0.edited(0, body: "又改")! } } == .changed)
    check(read(place) == before + "外面加的\n")
    // Saved by another program between reading and writing.
    let usual = files.swap
    let now = try NoteFiles.read(place, date)!
    put("", place, "2025-12-27")
    check(failure { _ = try files.change(place, date, base: now) { day in put("外面的版本\n", place); return day.edited(0, body: "又改")! } } == .changed)
    check(read(place) == "外面的版本\n")
    // Adding starts again from the new file instead.
    var once = false
    files.swap = { new, old, exists in try usual(new, old, exists) }
    let mixed = folder()
    put("## 08:00\n\n早\n", mixed)
    let writer = NoteFiles()
    writer.swap = { new, old, exists in
        if !once { once = true; throw Refused() }
        try usual(new, old, exists)
    }
    check(failure { _ = try writer.add(note("09:00", "上"), to: mixed, date: date, attempt: &attempt) } == .write)
    check(read(mixed) == "## 08:00\n\n早\n")
    check(try manager.contentsOfDirectory(atPath: mixed.path) == [date + ".md"])
}
// Did it go through? A failed write is compared with the file before and after.
do {
    let files = NoteFiles(), usual = files.swap, place = folder()
    var attempt: NoteFiles.Attempt?
    let twin = note("09:12", "一")
    _ = try files.add(twin, to: place, date: date, attempt: &attempt)
    // The second equal note fails. The first one must not pass for it.
    files.swap = { _, _, _ in throw Refused() }
    check(failure { _ = try files.add(twin, to: place, date: date, attempt: &attempt) } == .write)
    files.swap = usual
    _ = try files.add(twin, to: place, date: date, attempt: &attempt)
    check(NoteDay(try NoteFiles.read(place, date)!, date: date)!.entries.count == 2)
    // Written, but reported as failed.
    files.swap = { new, old, exists in try usual(new, old, exists); throw Refused() }
    _ = try files.add(note("10:00", "二"), to: place, date: date, attempt: &attempt)
    check(NoteDay(try NoteFiles.read(place, date)!, date: date)!.entries.count == 3)
    // The folder is gone right after. Later it shows that the note is there.
    let away = root.appendingPathComponent("away-\(number)")
    files.swap = { new, old, exists in try usual(new, old, exists); try manager.moveItem(at: place, to: away); throw Refused() }
    check(failure { _ = try files.add(note("11:00", "三"), to: place, date: date, attempt: &attempt) } == .unsure)
    let earlier = attempt
    files.swap = usual
    check(earlier != nil && failure { _ = try files.add(note("11:00", "三"), to: place, date: date, earlier: earlier, attempt: &attempt) } == .unsure)
    try manager.moveItem(at: away, to: place)
    _ = try files.add(note("11:00", "三"), to: place, date: date, earlier: earlier, attempt: &attempt)
    check(NoteDay(try NoteFiles.read(place, date)!, date: date)!.entries.map(\.body) == ["一", "一", "二", "三"])
    // Changed since: only the user can tell. Forced, it goes to the end.
    put(read(place) + "外面\n", place)
    check(failure { _ = try files.add(note("11:00", "三"), to: place, date: date, earlier: earlier, attempt: &attempt) } == .unsure)
    _ = try files.add(note("11:00", "三"), to: place, date: date, earlier: earlier, force: true, attempt: &attempt)
    check(NoteDay(try NoteFiles.read(place, date)!, date: date)!.entries.count == 5)
}
// No permission to write.
do {
    let files = NoteFiles(), place = folder()
    var attempt: NoteFiles.Attempt?
    try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: place.path)
    check(failure { _ = try files.add(note("09:00", "一"), to: place, date: date, attempt: &attempt) } == .write)
    try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: place.path)
    check(try manager.contentsOfDirectory(atPath: place.path).isEmpty)
}

// MARK: The window's state

func wait(_ what: String = "", line: UInt = #line, _ done: () -> Bool) {
    let end = Date(timeIntervalSinceNow: 5)
    while !done() {
        precondition(Date() < end, "Waited too long at line \(line) \(what)")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
    }
}
func settle(_ files: NoteFiles) { for _ in 0..<4 { files.queue.sync {}; RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.004)) } }
let noon = NoteDate.date(date)!.addingTimeInterval(12 * 3600)
func model(_ files: NoteFiles, _ place: URL, _ defaults: MemoryDefaults = MemoryDefaults(suiteName: "com.sayfall.tests")!) -> NotesModel {
    let model = NotesModel(defaults, files: files)
    model.clock = { noon }
    check(model.enable(place))
    model.select(date)
    settle(files)
    return model
}
func bodies(_ model: NotesModel) -> [String] { model.day?.entries.map(\.body) ?? [] }
NotesModel.delay = 0.01

do { // Off by default. Nothing is created until the user agrees.
    let defaults = MemoryDefaults(suiteName: "com.sayfall.tests")!, files = NoteFiles()
    let place = root.appendingPathComponent("new/inside")
    let model = NotesModel(defaults, files: files)
    model.clock = { noon }
    check(!model.enabled && model.folder == nil && defaults.values.isEmpty)
    model.refresh(); model.query = "x"; settle(files)
    check(!manager.fileExists(atPath: place.path) && model.days.isEmpty)
    var states = [Bool]()
    model.onEnabled = { states.append($0) }
    check(model.enable(place) && manager.fileExists(atPath: place.path))
    settle(files)
    // An empty day is shown and no file is created for it.
    check(try model.days == [.init(date: date, count: 0)] && model.day == nil && (manager.contentsOfDirectory(atPath: place.path)).isEmpty)
    var ended = false
    model.add("一", incomplete: false, folder: place, started: noon) { check($0 == nil); ended = true }
    check(model.drafts.count == 1 && model.unsaved)
    wait { ended }
    settle(files)
    check(bodies(model) == ["一"] && model.days == [.init(date: date, count: 1)] && !model.unsaved)
    model.disable()
    check(states == [true, false] && !model.enabled && read(place).contains("一"))
    let again = NotesModel(defaults, files: files)
    check(!again.enabled && again.folder?.path == place.path)
    check(again.enable(place) && NotesModel(defaults, files: files).enabled)
    check(!NotesModel(MemoryDefaults(suiteName: "x")!, files: files).enable(URL(fileURLWithPath: "/System/sayfall-notes")))
}
do { // A recording that goes past midnight belongs to the day it began. Incomplete ones are marked until the user says otherwise.
    let files = NoteFiles(), place = folder(), model = model(files, place)
    model.add("跨过零点", incomplete: true, folder: place, started: NoteDate.date(date)!.addingTimeInterval(-60)) { _ in }
    settle(files)
    check(read(place, "2026-12-26") == "# 2026-12-26\n\n## 23:59 · 不完整\n\n跨过零点\n" && read(place) == "nil")
    model.select("2026-12-26"); settle(files)
    check(model.day?.entries[0].incomplete == true)
    model.complete(0); settle(files)
    check(read(place, "2026-12-26") == "# 2026-12-26\n\n## 23:59\n\n跨过零点\n" && model.day?.entries[0].incomplete == false)
}
do { // Editing: cancel, save, a note added meanwhile, and another program.
    let files = NoteFiles(), place = folder()
    put("## 09:12\n\n一\n\n## 09:12\n\n一\n", place)
    let model = model(files, place), start = read(place)
    model.edit(1); model.text = "不要"; model.cancelEdit(); settle(files)
    check(read(place) == start && model.editing == nil)
    model.edit(1); model.text = "第二条"
    model.add("新的", incomplete: false, folder: place, started: noon) { _ in }
    settle(files)
    check(model.editing == 1 && model.text == "第二条" && bodies(model) == ["一", "一", "新的"])
    // Blur and ⌘S at the same time save once.
    var ends = [Bool]()
    model.finish { ends.append($0) }; model.finish { ends.append($0) }
    settle(files)
    check(ends == [true, true] && bodies(model) == ["一", "第二条", "新的"] && model.editing == nil)
    // Saving right after a note was added, before its result is known here.
    model.edit(0); model.text = "第一条"
    model.add("又一条", incomplete: false, folder: place, started: noon) { _ in }
    model.finish()
    settle(files)
    check(try model.problem == nil && NoteDay(NoteFiles.read(place, date)!, date: date)!.entries.map(\.body) == ["第一条", "第二条", "新的", "又一条"])
    // Another program changed the second of two equal notes. Neither may be touched.
    for change in ["## 09:12\n\n一\n\n## 09:12\n\n外面改的\n", "## 09:12\n\n一\n", "## 09:12\n\n一\n\n## 09:12\n\n一二\n"] {
        put(start, place); model.refresh(); settle(files)
        model.edit(1); model.text = "我改的"
        put(change, place)
        var saved: Bool?
        model.finish { saved = $0 }; settle(files)
        check(saved == false && model.problem == .changed && model.editing == 1 && read(place) == change)
        // It cannot be left by choosing another day, and the text survives the reload.
        model.select("2026-12-01"); settle(files)
        check(model.selected == date && model.editing == 1)
        model.reload(); settle(files)
        check(model.editing == nil && model.drafts.last?.note.body == "我改的" && model.drafts.last?.asks == true && model.drafts.last?.state == .failed(.changed) && bodies(model).first == "一")
        model.discard(model.drafts.last!.id)
        check(!model.unsaved && read(place) == change)
        // The same for deleting and for the mark.
        put(start, place); model.refresh(); settle(files)
        put(change, place)
        model.remove(1); settle(files)
        check(read(place) == change && model.notice == .changed && model.removed.isEmpty)
        model.notice = nil
        put(start, place); model.refresh(); settle(files)
        put(change, place)
        model.complete(1); settle(files)
        check(read(place) == change && model.notice == .changed)
        model.notice = nil
    }
    // An open code block in the middle would hide the notes below.
    put(start, place); model.refresh(); settle(files)
    model.edit(0); model.text = "```\n"
    model.finish(); settle(files)
    check(model.problem == .unclosed && model.editing == 0 && read(place) == start)
    // Closing the window keeps the text.
    model.close(); settle(files)
    check(model.editing == nil && model.drafts.map(\.note.body) == ["```\n"])
}
do { // Emptied text: a question only after Return, everything else keeps the note.
    let files = NoteFiles(), place = folder(), usual = files.swap
    let text = "## 09:00\n\n一\n\n## 10:00\n\n二\n\n## 11:00\n\n"
    put(text, place)
    let model = model(files, place)
    for leave in [{ model.left(0) }, { model.edit(1) }, { model.select("2026-12-01") }, { model.close() }, { model.settle {} }] {
        model.edit(0); settle(files); model.text = " \n"
        leave(); settle(files)
        check(!model.emptied && model.toast == .kept && read(place) == text && model.editing != 0 && model.drafts.isEmpty && model.removed.isEmpty)
        model.cancelEdit(); model.select(date); settle(files)
    }
    model.edit(0); model.text = ""; model.submit(); settle(files)
    check(model.emptied && model.editing == 0 && read(place) == text)
    model.left(0) // The question took the keyboard.
    check(model.emptied && model.editing == 0)
    model.keepEmptied()
    check(!model.emptied && model.editing == 0 && model.text.isEmpty)
    // Refused while it is being edited, whatever sent it.
    model.remove(0); settle(files)
    check(read(place) == text && model.editing == 0)
    files.swap = { _, _, _ in throw Refused() }
    model.submit(); model.removeEmptied(); settle(files)
    check(model.problem == .write && model.editing == 0 && read(place) == text && model.removed.isEmpty)
    files.swap = usual
    model.removeEmptied() // Not without asking again.
    check(read(place) == text)
    model.submit(); model.removeEmptied(); settle(files)
    check(bodies(model) == ["二", ""] && model.editing == nil && model.removed.map(\.note.body) == ["一"] && model.problem == nil)
    model.undo(); settle(files)
    check(read(place) == text)
    // A note that was empty before is left alone, or filled.
    model.edit(2); model.text = " "; model.submit(); settle(files)
    check(model.editing == nil && !model.emptied && read(place) == text)
    model.edit(2); model.text = "补"; model.submit(); settle(files)
    check(bodies(model) == ["一", "二", "补"])
    // Emptied while the first text is being written: one question, and the last saved text is what stays.
    model.edit(0); model.text = "新"; model.submit(); model.submit(); model.text = ""; settle(files)
    check(model.emptied && model.editing == 0 && bodies(model)[0] == "新")
    model.keepEmptied(); model.left(0); settle(files)
    check(model.editing == nil && bodies(model)[0] == "新")
    model.edit(0); model.text = "又新"; model.submit(); model.select("2026-12-01"); model.text = ""; settle(files)
    check(!model.emptied && model.selected == "2026-12-01" && read(place).contains("又新"))
    model.select(date); settle(files)
    // A heading in the text: not written, and its line is known until the user types.
    let now = read(place)
    model.edit(0); model.typed("甲\n## 09:12\n乙"); model.submit(); settle(files)
    check(model.problem == .heading && model.flaw == 1 && model.editing == 0 && read(place) == now)
    model.typed("甲\n\\## 09:12\n乙")
    check(model.flaw == nil)
    model.submit(); settle(files)
    check(model.editing == nil && bodies(model)[0] == "甲\n\\## 09:12\n乙" && bodies(model).count == 3)
    // A late event of the field that was left does not end the next edit.
    model.edit(1); model.left(0)
    check(model.editing == 1)
    model.cancelEdit()
}
do { // Boxes: the chosen one, once, and never against another program.
    let files = NoteFiles(), place = folder(), usual = files.swap
    let text = "## 09:12\n\n- [ ] 同\n- [ ] 同\n\n## 09:12\n\n- [ ] 同\n- [ ] 同\n"
    put(text, place)
    let model = model(files, place)
    model.tick(1, line: 1, done: false); model.tick(1, line: 1, done: false); model.tick(0, line: 0, done: false)
    check(model.ticking); settle(files)
    check(read(place) == String(text.dropLast(8)) + "- [x] 同\n" || read(place).hasSuffix("- [ ] 同\n- [x] 同\n"))
    check(!model.ticking && model.removed.isEmpty && model.editing == nil && model.notice == nil && read(place).components(separatedBy: "[x]").count == 2)
    model.tick(1, line: 1, done: true); settle(files)
    check(read(place) == text)
    // Right after another, before the file was read again.
    model.tick(0, line: 0, done: false)
    wait { !model.ticking }
    model.tick(0, line: 1, done: false); settle(files)
    check(model.notice == nil && read(place).hasPrefix("## 09:12\n\n- [x] 同\n- [x] 同\n"))
    // Deleted, ticked, put back: the tick stays.
    model.remove(1); settle(files); model.tick(0, line: 0, done: true); settle(files); model.undo(); settle(files)
    check(read(place) == text.replacingOccurrences(of: "## 09:12\n\n- [ ] 同\n- [ ] 同\n\n", with: "## 09:12\n\n- [ ] 同\n- [x] 同\n\n"))
    let outside = "外面\n" + text
    put(outside, place)
    model.tick(0, line: 0, done: false); settle(files)
    check(model.notice == .changed && read(place) == outside && !model.ticking)
    model.notice = nil
    files.swap = { _, _, _ in throw Refused() }
    model.tick(0, line: 0, done: false); settle(files)
    check(model.notice == .write && read(place) == outside && !model.ticking)
    files.swap = usual
}
do { // Deleting and putting back.
    let files = NoteFiles(), place = folder()
    let text = "# 2026-12-27\n\n## 09:00\n\n一\n\n## 09:00\n\n二\n\n## 11:00\n\n三\n"
    put(text, place)
    let model = model(files, place)
    for order in [[0, 0, 0], [2, 1, 0], [1, 0, 0], [1, 1, 0], [0, 1, 0]] {
        for index in order { model.remove(index); settle(files) }
        check(model.removed.count == 3 && bodies(model).isEmpty)
        for _ in order { model.undo(); settle(files) }
        check(read(place) == text && model.removed.isEmpty && model.drafts.isEmpty, "\(order)")
    }
    // A new note and an edit in between do not matter.
    model.remove(1); settle(files)
    model.add("四", incomplete: false, folder: place, started: noon) { _ in }
    settle(files)
    model.edit(0); model.text = "改得更长的一"; model.finish(); settle(files)
    model.undo(); settle(files)
    check(bodies(model) == ["改得更长的一", "二", "三", "四"])
    model.remove(0); settle(files); model.add("五", incomplete: false, folder: place, started: noon) { _ in }
    settle(files); model.remove(0); settle(files)
    model.undo(); settle(files); model.undo(); settle(files)
    check(bodies(model) == ["改得更长的一", "二", "三", "四", "五"] && model.drafts.isEmpty)
    // Another program brought the note back already. It must not be there twice.
    let whole = read(place)
    model.remove(1); settle(files)
    put(whole, place)
    model.undo(); settle(files)
    check(read(place) == whole && model.drafts.map(\.note.body) == ["二"] && model.drafts[0].asks)
    model.retry(model.drafts[0].id); settle(files)
    check(model.drafts.isEmpty || read(place) == whole)
}
do { // Not saved: several drafts, a retry, another place, giving up.
    let files = NoteFiles(), usual = files.swap, place = folder(), other = folder(), model = model(files, place)
    files.swap = { _, _, _ in throw Refused() }
    var results = [NoteFailure?]()
    for body in ["一", "二", "三"] { model.add(body, incomplete: body == "二", folder: place, started: noon) { results.append($0) } }
    settle(files)
    check(results == [.write, .write, .write] && model.drafts.map(\.note.body) == ["一", "二", "三"] && read(place) == "nil")
    model.retry(model.drafts[0].id); settle(files)
    check(model.drafts.count == 3)
    model.close(); settle(files)
    check(model.drafts.count == 3 && model.unsaved)
    files.swap = usual
    // The draft goes to the place it was recorded for, not to the new one.
    model.move(to: other); settle(files)
    check(model.folder == other && model.day == nil)
    model.retry(model.drafts[1].id); settle(files)
    check(read(place) == "# 2026-12-27\n\n## 12:00 · 不完整\n\n二\n" && read(other) == "nil")
    try manager.removeItem(at: place)
    model.retry(model.drafts[0].id); settle(files)
    check(model.drafts[0].state == .failed(.folder))
    model.retry(model.drafts[0].id, here: true); settle(files)
    check(read(other) == "# 2026-12-27\n\n## 12:00\n\n一\n" && bodies(model) == ["一"])
    model.discard(model.drafts[0].id)
    check(!model.unsaved)
    try manager.removeItem(at: other)
    model.refresh(); settle(files)
    check(model.missing)
}
do { // A file that is not text is named and left alone.
    let files = NoteFiles(), place = folder()
    try Data([0xFF, 0xFE, 0x00]).write(to: NoteFiles.url(place, date))
    let model = model(files, place)
    check(model.unreadable && model.day == nil && model.days == [.init(date: date, count: nil)])
    var result: NoteFailure?
    model.add("一", incomplete: false, folder: place, started: noon) { result = $0 }
    settle(files)
    check(try result == .unreadable && (Data(contentsOf: NoteFiles.url(place, date))) == Data([0xFF, 0xFE, 0x00]))
    model.query = "一"
    wait { !model.searching }
    check(model.hits.isEmpty && model.skipped == 1)
}

// MARK: Searching

do {
    let files = NoteFiles(), place = folder(), elsewhere = folder()
    let calendar = Calendar(identifier: .gregorian), start = NoteDate.date(date)!
    let count = 1825
    for back in 0..<count {
        let name = NoteDate.day(calendar.date(byAdding: .day, value: -back, to: start)!)
        let extra = back % 365 == 3 ? "整理用户反馈 Café" : "普通的一条"
        put("# \(name)\n\n" + (0..<5).map { "## 1\($0):00\n\n第 \($0) 条，\($0 == 2 ? extra : "今天讨论了发布计划和官网的内容，下周继续。")\n\n" }.joined(), place, name)
    }
    put("## 09:00\n\n" + String(repeating: "很长的一段文字，", count: 60_000) + "反馈在最后。\n", place, "2010-01-01")
    let model = model(files, place)
    wait("days") { model.days.count == count + 1 }
    let first = ProcessInfo.processInfo.systemUptime
    model.refresh(); files.queue.sync {}
    let again = ProcessInfo.processInfo.systemUptime - first
    let began = ProcessInfo.processInfo.systemUptime
    model.query = "反馈"
    wait("first") { !model.hits.isEmpty }
    let shown = ProcessInfo.processInfo.systemUptime - began
    // A note can be saved while the search runs.
    var saved = false
    model.add("搜索时记的", incomplete: false, folder: place, started: noon) { _ in saved = true }
    wait("all") { !model.searching && saved }
    let whole = ProcessInfo.processInfo.systemUptime - began
    check(model.hits.count == 6 && model.hits[0].date == "2026-12-24" && model.hits[0].index == 2 && model.hits[0].line.contains("反馈"))
    check(model.hits.last!.line.count < 160 && model.hits.last!.line.hasPrefix("…"))
    check(whole < 20)
    // Typing on drops the older search.
    for text in ["反", "反馈", "没有这个词", "CAFE"] { model.query = text; RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
    wait { !model.searching }
    check(model.hits.count == 5)
    model.query = "今天"
    wait { !model.searching }
    check(model.hits.count == NoteSearch.limit)
    model.query = "反馈"
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
    model.move(to: elsewhere)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
    check(model.query.isEmpty && model.hits.isEmpty && !model.searching)
    model.query = "反馈"
    wait { !model.searching }
    check(model.hits.isEmpty && model.skipped == 0 && !model.missing)
    model.move(to: place); settle(files)
    model.query = "反馈"
    wait { !model.searching }
    let hit = model.hits[1]
    model.select(hit.date, hit: hit); settle(files)
    check(model.selected == hit.date && model.target == hit && model.day?.entries[hit.index].body.contains("反馈") == true)
    print(String(format: "Searched %d days in %.2f s, first result after %.2f s, list read again in %.2f s", count, whole, shown, again))
}
print("Passed \(checks) notes checks")
