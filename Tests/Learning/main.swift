import AppKit

var count = 0
func check(_ ok: Bool, _ note: String = "", line: UInt = #line) {
    precondition(ok, "Learning check failed at line \(line) \(note)")
    count += 1
}
let empty: Corrections = { var c = Corrections(); c.phrases = []; return c }()
func offer(_ pasted: String, _ edited: String, raw: String? = nil, mode: InputMode = .daily, rules: Corrections = empty) -> String? {
    Learning.offer(raw: raw ?? pasted, pasted: pasted, edited: edited, mode: mode, rules: rules)
        .map { $0.phrase.heard + "→" + $0.phrase.written + ($0.replaced.map { "（原 " + $0 + "）" } ?? "") }
}
// The table in the plan.
for (old, new, want) in [
    ("打开塞佛的设置", "打开 Sayfall 的设置", "塞佛→Sayfall"),
    ("我用塞佛写代码", "我用 Sayfall 写代码", "塞佛→Sayfall"),
    ("打开塞佛的设置", "打开赛佛的设置", "塞佛→赛佛"),
    ("打开非书的设置", "打开飞书的设置", "非书→飞书"),
    ("脚本去到了", "脚本取到了", nil), ("今天下午开会", "明天下午开会", nil), ("明天下午三点", "明天下午四点", nil),
    ("这个功能很好", "这个功能非常好", nil), ("打开设置", "打开设置。", nil)] as [(String, String, String?)] {
    check(offer(old, new) == want, "\(old) → \(new): \(offer(old, new) ?? "不问")")
}
// Names and terms. nil marks what is knowingly missed. The menu still takes those.
let terms: [(String, String, String?)] = [
    ("我用塞佛写代码", "我用赛佛写代码", "塞佛→赛佛"), ("用塞佛试试", "用赛佛试试", "塞佛→赛佛"),
    ("把文件发给张珊看", "把文件发给张三看", "张珊→张三"), ("请联系李磊确认", "请联系李蕾确认", "李磊→李蕾"),
    ("用 cloud code 改一下", "用 Claude Code 改一下", "cloud code→Claude Code"), ("打开 cloud 看看", "打开 Claude 看看", "cloud→Claude"),
    ("部署到 cooper netties 上", "部署到 Kubernetes 上", nil), ("我在用 note js", "我在用 Node.js", "note js→Node.js"),
    ("用扣得克斯写", "用 Codex 写", "扣得克斯→Codex"), ("请派森处理", "请 Python 处理", "派森→Python"),
    ("打开 figma 文件", "打开 Figma 文件", "figma→Figma"), ("提交到给特哈布", "提交到 GitHub", "给特哈布→GitHub"),
    ("安装豪母布鲁", "安装 Homebrew", "豪母布鲁→Homebrew"), ("用瑞艾克特重写", "用 React 重写", "瑞艾克特→React"),
    ("打开飞哥马画图", "打开 Figma 画图", "飞哥马→Figma"), ("科劳德回答得很快", "克劳德回答得很快", "科劳德→克劳德"),
    ("在斯莱克里说", "在 Slack 里说", "斯莱克→Slack"), ("用 post grass 存", "用 Postgres 存", "post grass→Postgres"),
    ("看 type scrip 文档", "看 TypeScript 文档", "type scrip→TypeScript"), ("塞佛很好用", "Sayfall 很好用", "塞佛→Sayfall")]
var missed = 0
for (old, new, want) in terms {
    let got = offer(old, new)
    check(got == want, "\(old) → \(new): \(got ?? "不问")")
    if want == nil { missed += 1 }
}
// Ordinary editing. None of it may ask.
let ordinary = [
    ("明天上午开会", "明天下午开会"), ("三点开始", "四点开始"), ("我觉得可以", "我认为可以"), ("这个方案不错", "这个方案很不错"),
    ("你帮我看一下", "麻烦你帮我看一下"), ("请尽快回复", "请尽快回复我"), ("周三交付", "周五交付"), ("他说可以", "她说可以"),
    ("我们在说一次", "我们再说一次"), ("做的很好", "做得很好"), ("这是他的书", "这是她的书"), ("价格是三百", "价格是五百"),
    ("预算一千二", "预算 1200"), ("下周一见", "下周二见"), ("发给客户", "发给老板"), ("先吃饭再开会", "先开会再吃饭"),
    ("今天天气很好", "今天天气不错"), ("我想去北京", "我想去上海"), ("打开设置", "打开 settings"), ("打开设置", "打开 Settings"),
    ("开个会议", "开个 Meeting"), ("这个文件有问题", "那个文件有问题"), ("问题解决了", "问题还没解决"), ("可以吗", "可以吗？"),
    ("好的，谢谢", "好的，谢谢你"), ("把图片发我", "把视频发我"), ("我已经到了", "我快到了"), ("同意这个计划", "不同意这个计划"),
    ("代码写完了", "代码快写完了"), ("晚上八点", "晚上 8 点"), ("上海的天气", "北京的天气"), ("他们都来了", "她们都来了"),
    ("我在家", "我在公司"), ("这里有错", "这里没错"), ("明天发布新版", "明天发布 V2"), ("请检查权利", "请检查权力"),
    ("看看这篇文章", "看看这本书"), ("我下午在", "我下午不在"), ("先做首页", "先做登录页"), ("加一个按钮", "加两个按钮"),
    ("I like it", "I love it"), ("this is good", "this is great"), ("meet on Monday", "meet on Friday"), ("see you in June", "see you in July"),
    ("hello there", "Hello there"), ("it works. thanks", "it works. Thanks"), ("two file", "two files"), ("open the app", "close the app"),
    ("iPhone 14 很好", "iPhone 15 很好"), ("版本 1.2 发布", "版本 1.3 发布"), ("用 GPT4 写", "用 GPT5 写"), ("买 Apple 手机", "买 Apples 手机"),
    ("第一季度完成", "第二季度完成"), ("他是经理", "他是总监"), ("今天很忙", "今天有点忙"), ("我会去的", "我不会去的"),
    ("明天下午三点开会", "会议改到后天上午，请大家提前准备好各自的材料"), ("删掉这句", ""), ("请看附件", "请看附件和图片"),
    ("时间不够", "时间足够"), ("以后再说", "以后在说"), ("打开塞佛的设置", "打开 sai'fo 的设置"), ("打开塞佛的设置", "打开 saifo 的设置"),
    ("打开塞佛的设置", "打开 say 的设置"), ("打开塞佛的设置", "打开的设置")]
for (old, new) in ordinary { check(offer(old, new) == nil, "\(old) → \(new): \(offer(old, new) ?? "")") }

// The recognized text decides what to listen for, not the polished one.
check(offer("打开塞佛的设置。", "打开 Sayfall 的设置。", raw: "打开赛佛的设置") == "赛佛→Sayfall")
check(offer("打开塞佛，然后保存。", "打开 Sayfall，然后保存。", raw: "打开塞佛然后保存") == "塞佛→Sayfall")
check(offer("先看塞佛的文档", "先看 Sayfall 的文档", raw: "完全是另外一句话") == nil)
// The same word twice: only the entry behind the first one is at fault.
var one = empty; one.phrases = [Phrase(heard: "塞佛", written: "赛佛")]
check(offer("赛佛和赛佛", "Sayfall和赛佛", raw: "塞佛和赛佛", rules: one) == "塞佛→Sayfall（原 赛佛）")
check(offer("塞佛和塞佛和塞佛", "塞佛和 Sayfall 和塞佛") == "塞佛→Sayfall")
let lesson = Learning.offer(raw: "塞佛和赛佛", pasted: "赛佛和赛佛", edited: "Sayfall和赛佛", mode: .daily, rules: one)!
check(lesson.phrase.id == one.phrases[0].id && lesson.phrase.enabled)
var learned = one
check(learned.learn(lesson) && learned.phrases.count == 1 && learned.process("塞佛和赛佛", mode: .daily) == "Sayfall和赛佛")
// Words that polishing removed leave no safe place to look.
check(offer("塞佛", "Sayfall", raw: "塞佛塞佛") == nil || offer("塞佛", "Sayfall", raw: "塞佛塞佛") == "塞佛塞佛→Sayfall")

// Entries that would not act here are never offered.
var off = empty; off.useDictionary = false
check(offer("打开塞佛的设置", "打开 Sayfall 的设置", rules: off) == nil)
check(offer("打开塞佛的设置", "打开 Sayfall 的设置", mode: .raw) == nil)
check(offer("运行 `塞佛` 看看", "运行 `Sayfall` 看看") == nil)
check(offer("打开 https://a.com/塞佛 看看", "打开 https://a.com/Sayfall 看看") == nil)
var longer = empty; longer.phrases = [Phrase(heard: "塞佛软件", written: "塞佛软件")]
check(offer("打开塞佛软件", "打开 Sayfall 软件", rules: longer) == nil)
// Asked once.
let first = Learning.offer(raw: "打开塞佛", pasted: "打开塞佛", edited: "打开赛佛", mode: .daily, rules: empty)!
check(Learning.offer(raw: "打开塞佛", pasted: "打开塞佛", edited: "打开赛佛", mode: .daily, rules: empty, skipping: [first.key]) == nil)
// Several changes: the first that qualifies.
check(offer("明天打开塞佛的设置", "后天打开 Sayfall 的设置") == "塞佛→Sayfall")

// Adding, a second time, and a full dictionary.
var book = empty
check(book.learn(first) && book.phrases == [first.phrase] && !{ var b = book; return b.learn(Lesson(phrase: Phrase(heard: "塞佛", written: "别的"))) }())
check(offer("打开塞佛", "打开赛佛", rules: book) == nil)
var full = empty; full.phrases = (0..<Vocabulary.limit).map { Phrase(heard: "词\($0)", written: "词") }
check(offer("打开塞佛", "打开赛佛", rules: full) == nil && !full.learn(first))

// The window takes every change, also the ones the capsule stays silent about.
func all(_ pasted: String, _ edited: String, mode: InputMode = .daily, rules: Corrections = empty) -> [String] {
    Learning.all(raw: pasted, pasted: pasted, edited: edited, mode: mode, rules: rules).map { $0.phrase.heard + "→" + $0.phrase.written }
}
check(all("打开塞佛的设置，发给王伟看", "打开赛佛的设置，发给王维看") == ["塞佛→赛佛", "王伟→王维"], "\(all("打开塞佛的设置，发给王伟看", "打开赛佛的设置，发给王维看"))")
check(all("部署到 cooper netties 上", "部署到 kubernetes 上") == ["cooper netties→kubernetes"])
check(all("打开塞佛", "打开赛佛", mode: .raw) == ["塞佛→赛佛"])
check(all("我们在说一次", "我们再说一次").isEmpty && all("打开设置", "打开设置。").isEmpty && all("你好", "你好").isEmpty)
check(all("塞佛和塞佛", "赛佛和赛佛") == ["塞佛→赛佛"])
check(all("打开塞佛\n的设置", "打开赛佛\n的设置") == ["塞佛→赛佛"])

// The field: nothing is read before every other check has passed.
final class Field {
    var text = "", reads = [Int](), silent = false, focus: FocusTarget
    /// Characters the app counts but does not hand out.
    var phantom = 0
    init(_ focus: FocusTarget) { self.focus = focus }
    var reader: FieldReader {
        FieldReader(focus: { self.focus }, count: { self.silent ? nil : self.text.utf16.count + self.phantom }, read: { at, length in
            self.reads.append(length)
            guard at >= 0, at + length <= self.text.utf16.count else { return nil }
            return (self.text as NSString).substring(with: NSRange(location: at, length: length))
        })
    }
}
func focus(_ field: String? = "f", window: String = "w", pid: pid_t = 9, role: String = "AXTextArea", subrole: String? = nil,
           terminal: Bool = false, at: Int? = 3) -> FocusTarget {
    FocusTarget(pid: pid, bundleID: "a", trusted: true, field: field.map { $0 as NSString }, window: window as NSString, role: field == nil ? nil : role,
                subrole: subrole, terminalField: terminal, selection: at.map { NSRange(location: $0, length: 0) })
}
let said = "打开塞佛的设置"
func opened(_ around: (String, String) = ("你好。", "再见。")) -> (Field, EditSession) {
    let field = Field(focus(at: around.0.utf16.count))
    var session = EditSession(field.focus, text: said, at: 0)!
    field.text = around.0 + around.1
    check(session.confirm(field.reader, at: 0.1) == nil)
    field.text = around.0 + said + around.1
    field.focus = focus(at: around.0.utf16.count + said.utf16.count)
    check(session.confirm(field.reader, at: 0.2) == true)
    field.reads = []
    return (field, session)
}
do {
    let (field, session) = opened()
    check(session.look(field.reader, at: 1) == .text(said))
    field.text = "你好。打开 Sayfall 的设置再见。"
    check(session.look(field.reader, at: 1) == .text("打开 Sayfall 的设置") && field.reads == [13, 20])
    // Far more text somewhere else in the same field.
    field.reads = []
    field.text = String(repeating: "长", count: 5000) + field.text
    check(session.look(field.reader, at: 1) == .ended(.size) && field.reads.isEmpty)
    field.text = ""
    check(session.look(field.reader, at: 1) == .ended(.bounds) && field.reads.isEmpty)
    field.text = "啊你好。" + said + "再见。"
    check(session.look(field.reader, at: 1) == .ended(.surroundings) && field.reads == [14])
}
do { // Another field, window or app, a minute later, or an app that says nothing.
    let (field, session) = opened()
    for other in [focus("g"), focus(window: "v"), focus(pid: 8), focus(nil, pid: 8), focus(subrole: "AXSecureTextField"), focus(terminal: true), focus(role: "AXButton")] {
        field.focus = other
        check(session.look(field.reader, at: 1) == .ended(.moved) && field.reads.isEmpty)
    }
    field.focus = focus(nil)
    check(session.look(field.reader, at: 1) == .silent && field.reads.isEmpty)
    field.focus = focus()
    check(session.look(field.reader, at: 60.1) == .ended(.time) && field.reads.isEmpty)
    field.silent = true
    check(session.look(field.reader, at: 1) == .silent && field.reads.isEmpty)
}
do { // An empty field, emoji around the text, and long surroundings of which only 20 characters count.
    let (field, session) = opened(("", ""))
    field.text = "打开赛佛的设置"
    check(session.look(field.reader, at: 1) == .text("打开赛佛的设置"))
    let (wide, second) = opened((String(repeating: "前", count: 400) + "👍", "👍" + String(repeating: "后", count: 400)))
    check(second.look(wide.reader, at: 1) == .text(said) && wide.reads == [47])
}
do { // Feishu, as measured: the hint counts as text, so the cursor starts at 14 and the paste lands at 0. Two characters too many.
    let field = Field(focus(at: 14))
    var session = EditSession(field.focus, text: said, at: 0)!
    field.phantom = 2
    field.text = said + "\n\n\n"
    check(session.confirm(field.reader, at: 0.1) == nil)
    field.focus = focus(at: said.utf16.count)
    check(session.confirm(field.reader, at: 0.2) == true)
    check(field.reads.max()! <= max(said.utf16.count, EditSession.context))
    field.text = "打开 Sayfall 的设置\n\n\n"
    check(session.look(field.reader, at: 1) == .text("打开 Sayfall 的设置"))
    field.text = "打开 Sayfall 的设置，再见\n\n"
    check(session.look(field.reader, at: 1) == .ended(.surroundings))
}
do { // The cursor only suggests a place. Other text there, a selection, or a cursor too far left is no proof.
    for (text, place) in [("你好。别的文字，不是听写", NSRange(location: 10, length: 0)), ("你好啊" + said, NSRange(location: 10, length: 2)),
                          (said, NSRange(location: 2, length: 0))] {
        let field = Field(focus(at: 1))
        var session = EditSession(field.focus, text: said, at: 0)!
        let f = focus()
        field.focus = FocusTarget(pid: f.pid, bundleID: f.bundleID, trusted: true, field: f.field, window: f.window, role: f.role,
                                  subrole: nil, terminalField: false, selection: place)
        field.text = text
        check(session.confirm(field.reader, at: 0.1) == nil)
    }
    // Far too many characters counted: rather give up.
    let field = Field(focus(at: 0))
    var session = EditSession(field.focus, text: said, at: 0)!
    field.text = said
    field.phantom = 15
    check(session.confirm(field.reader, at: 0.1) == nil)
}
// Password fields, terminals, unknown inputs and unknown cursor positions are never followed.
for target in [focus(subrole: "AXSecureTextField"), focus(terminal: true), focus(role: "AXGroup"), focus(nil), focus(at: nil)] {
    check(EditSession(target, text: said, at: 0) == nil)
}
do { // The paste did not arrive, or the user left before it did.
    let field = Field(focus())
    var session = EditSession(field.focus, text: said, at: 0)!
    field.text = "你好。别的文字，不是听写"
    check(session.confirm(field.reader, at: 0.1) == nil)
    field.focus = focus("g")
    field.reads = []
    check(session.confirm(field.reader, at: 0.2) == false && field.reads.isEmpty)
}

// Speed on a long dictation, with some room for slow machines.
let long = String(repeating: "今天下午三点我们开会讨论一下产品的发布计划，", count: 27) + "打开塞佛的设置。"
let start = ProcessInfo.processInfo.systemUptime
check(offer(long, long.replacingOccurrences(of: "塞佛", with: "赛佛")) == "塞佛→赛佛")
let spent = (ProcessInfo.processInfo.systemUptime - start) * 1000
check(spent < 500)
print("Passed \(count) learning checks: \(ordinary.count) ordinary edits, \(terms.count) terms, \(missed) missed on purpose,", String(format: "%.0f ms for %d characters", spent, long.count))
