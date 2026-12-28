import Foundation

var count = 0
func check<T: Equatable>(_ actual: T, _ expected: T, line: Int = #line) {
    count += 1
    if actual != expected { fatalError("Line \(line) got \(actual), expected \(expected)") }
}
var c = Corrections()
check(c.process("登陆网站失败，请在试一次", mode:.daily), "登录网站失败，请再试一次")
check(c.process("登陆火星，请在这里等待", mode:.daily), "登陆火星，请在这里等待")
check(c.process("截止目前，以经安装完成", mode:.writing), "截至目前，已经安装完成。")
check(c.process("目录 `api python", mode:.coding), "目录 `api python")
check(c.process("我想我想先检查，再提交，不要执行",mode:.prompt), "我想先检查，再提交，不要执行")
check(c.process("请将文件夹夹里的给特哈布改名",mode:.prompt), "请将文件夹里的GitHub改名")
check(c.process("嗯，那个，帮我帮我打开给特哈布,再运行 NPM rune DEV。", mode:.prompt), "帮我打开GitHub，再运行 npm run dev。")
check(c.process("明天下午三点办开会,会议是在二楼,房间号是208。", mode:.daily), "明天下午三点半开会，会议室在二楼，房间号是208。")
check(c.process("会议是在二楼举行的吗？", mode:.daily), "会议是在二楼举行的吗？")
check(c.process("我想我想打开 VS code",mode:.daily), "我想打开 VS Code")
check(c.process("呃,明天见面吗",mode:.writing), "明天见面吗？")
check(c.process("明天见面",mode:.writing), "明天见面。")
check(c.process("第一步，查日志，第二步，改代码",mode:.prompt), "第一步，查日志；第二步，改代码")
check(c.process("嗯,派森 NPM rune dev",mode:.coding), "嗯,Python npm run dev")
check(c.process("NPM rune dev\r\n派森\u{1b}()", mode:.raw), "NPM rune dev 派森 ()")
check(c.process("不不不，不要执行",mode:.daily), "不不不，不要执行")
let protected = "https://github.com/python git@github.com /Users/alex/python ~/派森 src/api.js --api=python `github api` my_python3"
check(c.process(protected,mode:.coding),protected)
c.phrases += [Phrase(heard:"派森课程", written:"Python 课程"),Phrase(heard:"python",written:"PY"),Phrase(heard:"C++", written:"$1\\x")]
check(c.process("👋派森课程和派森 C++ python mypython", mode:.coding), "👋Python 课程和Python $1\\x PY mypython")
check(c.problem(Phrase(heard:"PYTHON",written:"p")) != nil,true)
c.phrases[2].enabled=false
check(c.process("派森",mode:.daily),"派森")
c.smart=false
check(c.process("vs code,给特哈布", mode:.writing),"vs code,GitHub")
c.useDictionary=false
check(c.process("vs code,给特哈布",mode:.daily),"vs code,给特哈布")
// System names with a version. Taken from recognizer output for clear synthetic speech.
let plain = Corrections()
for (heard, wanted) in [
    ("M O S十五G以上", "macOS 15 及以上"), ("MOS十五级以上。", "macOS 15 及以上。"), ("MOS 15G以上。", "macOS 15 及以上。"),
    ("Mac OS幺五及以上。", "macOS 15 及以上。"), ("Mate O.S.幺五及以上。", "macOS 15 及以上。"), ("Mac OS 15G以上。", "macOS 15 及以上。"),
    ("支持Mac OS幺五级以上的系统。", "支持macOS 15 及以上的系统。"), ("支持MED OS 15G以上的系统。", "支持macOS 15 及以上的系统。"),
    ("麦克 OS 十五及以上。", "macOS 15 及以上。"), ("MetOS十五级以上。", "macOS 15 及以上。"), ("Meta OS十五级以上。", "macOS 15 及以上。"),
    ("需要 Mac OS 幺五或更高版本。", "需要 macOS 15 或更高版本。"), ("需要MateOS15或更高版本。", "需要macOS 15 或更高版本。"),
    ("需要 Mac OS 幺五以上。", "需要 macOS 15 以上。"), ("iOS十八级以下的设备。", "iOS 18 及以下的设备。"), ("iOS 18 集以下的设备。", "iOS 18 及以下的设备。"),
    ("mac OS 二十六", "macOS 26"), ("macOS 十五点二级以上", "macOS 15.2 及以上"), ("macOS 15.2.1及以上", "macOS 15.2.1 及以上"),
    ("Windows 十一级以上", "Windows 11 及以上"), ("安卓十级以上", "安卓 10 及以上"), ("iPad OS 十八和 iOS 十八", "iPadOS 18 和 iOS 18"),
    ("mac os 15 is out.", "macOS 15 is out."), ("I use Mac OS 15.", "I use macOS 15."), ("macOS 15 及以上", "macOS 15 及以上")] {
    check(plain.process(heard, mode: .daily), wanted)
    check(plain.process(heard, mode: .coding), wanted)
    check(plain.process(heard, mode: .raw), heard)
}
// Ordinary sentences, sizes, code and paths stay as they are.
for text in ["五 G 以上的内存。", "十五级以上的玩家可以进入。", "这个级别以上的人才能参加。", "我们买了十五个以上。", "15G以上",
             "iOS 十五个问题", "iOS 一直很稳定", "iOS 15G以上的空间", "iOS 5G以上", "支持 iOS 5G 以上网络", "macOS 16G以上", "Windows 15G以上", "安卓十五级",
             "MOS 十五", "MOS 管十五个以上", "Meta OS 十五很好", "macOS 2024 年", "macOS 五级以上", "iOS 15%", "买成十五级以上。",
             "`mac os 十五级以上`", "~/MacOS 15", "/Contents/MacOS/Sayfall", "https://example.com/ios 十五", "my_macos 十五以上"] {
    check(plain.process(text, mode: .daily), text)
}
var own = Corrections()
own.phrases.append(Phrase(heard: "MOS十五", written: "场效应管 15"))
check(own.process("MOS十五级以上", mode: .daily), "场效应管 15级以上")
own.smart = false
check(own.process("Mac OS 十五级以上", mode: .daily), "Mac OS 十五级以上")
// Version numbers said aloud.
for (heard, wanted) in [
    ("版本号从一点一三点零改成一点一三点一。", "版本号从1.13.0改成1.13.1。"), ("升级到一点十三点零", "升级到1.13.0"), ("先装幺点幺三点二", "先装1.13.2"),
    ("版本是一点二点三", "版本是1.2.3"), ("v二点十点四", "v2.10.4"), ("零点九点三", "0.9.3"), ("1点13点0", "1.13.0"), ("二点二十点零版本", "2.20.0版本"),
    ("一九二点一六八点一点一", "192.168.1.1"), ("IP 是十点八点一点二", "IP 是10.8.1.2"), ("支持 macOS 十五点二点一以上", "支持 macOS 15.2.1 以上"), ("mac os 十五点二", "macOS 15.2")] {
    check(plain.process(heard, mode: .daily), wanted)
    check(plain.process(heard, mode: .coding), wanted)
    check(plain.process(heard, mode: .raw), heard)
}
// Times, lists, amounts and small steps stay as they are.
for text in ["上午九点十点十一点都行", "九点十点都可以", "三点四点五十", "七点二十到八点四十", "十一点十二点零五分", "十一点十二点零五开会", "一点一点一点地改", "一点一点一直在变",
             "三四点五六点七八个人", "三点四五点再说", "百分之三点五", "一点二点三", "下午三点半", "八点零零开始", "第一点二点三点", "九点十点十一个人", "两点三点四点", "1点2点3", "三点一四", "九点十点十一点十二都行"] {
    check(plain.process(text, mode: .daily), text)
}
// An entry with a dot works on its own, but not inside a path, an address or a longer name.
do {
    var dotted = Corrections()
    dotted.phrases += [Phrase(heard: "node.js", written: "Node.js"), Phrase(heard: "3.5 模型", written: "GPT-3.5"), Phrase(heard: "一点一三点零", written: "旧版")]
    for (heard, wanted) in [("后端用node.js，前端用 NODE.JS。", "后端用Node.js，前端用 Node.js。"), ("node.js", "Node.js"), ("用 node.js.", "用 Node.js."), ("用 3.5 模型", "用 GPT-3.5"),
                            ("版本一点一三点零", "版本旧版")] {
        check(dotted.process(heard, mode: .daily), wanted)
        check(dotted.process(heard, mode: .coding), wanted)
        check(dotted.process(heard, mode: .raw), heard)
    }
    for text in ["src/node.js", "`node.js`", "https://x.cn/node.js", "my-node.js", "node.js.map", "a@node.js", "x.node.js", "node.js/lib", "13.5 模型", "api.js"] {
        check(dotted.process(text, mode: .daily), text)
    }
}

// The quick check before searching may never rule out an entry that would match.
for (text, term) in [("打开派森", "派森"), ("OPEN PYTHON", "python"), ("a \u{212A}ey", "key"), ("cafe\u{301}", "café"), ("café", "cafe\u{301}"),
                     ("Stra\u{DF}e", "strasse"), ("STRASSE", "stra\u{DF}e"), ("か行", "か"), ("好", "好"), ("C++", "c++")] {
    check(TermFilter(text).mayContain(term), true)
}
check(TermFilter("明天开会").mayContain("派森"), false)
check(TermFilter("明天开会").mayContain("会开"), false)
// A big dictionary: loads at once, finds its words and does not slow down dictation.
do {
    let han = Array("天地人和风云山水花鸟鱼虫春夏秋冬东西南北金木火土日月星辰江河湖海松竹梅兰")
    func word(_ i: Int) -> String { var n = i, s = "词"; for _ in 0..<4 { s.append(han[n % han.count]); n /= han.count }; return s }
    var big = Profiles()
    big.corrections.phrases = (0..<Vocabulary.limit).map { Phrase(heard: word($0), written: "Term\($0)") }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-big-\(getpid()).json")
    defer { try? FileManager.default.removeItem(at: file) }
    try big.write(to: file)
    let start = ProcessInfo.processInfo.systemUptime
    check(try Profiles.load(from: file), big)
    check(big.corrections.process("讨论" + word(4_999) + "和" + word(7), mode: .daily), "讨论Term4999和Term7")
    check(ProcessInfo.processInfo.systemUptime - start < 2, true)
    big.corrections.phrases.append(Phrase(heard: word(3), written: "重复"))
    try big.write(to: file)
    check((try? Profiles.load(from: file)) == nil, true)
}

// The dictionary as a table.
func read(_ text: String) -> [String] { Vocabulary.rows(text).map { "\($0.line)|\($0.heard)|\($0.written)|\($0.enabled.map { $0 ? "on" : "off" } ?? "-")" } }
check(read("麦克布克，MacBook\n飞格玛,Figma\n诺信\tNotion"), ["1|麦克布克|MacBook|-", "2|飞格玛|Figma|-", "3|诺信|Notion|-"])
check(read("\u{FEFF}识别到的文字,替换为,启用\r\n派森,Python,是\r\n\r\n扣得,Codex,否\r\n"), ["2|派森|Python|on", "4|扣得|Codex|off"])
check(read("Heard text,Replace with,Enabled\na,b,yes\nc,d,0"), ["2|a|b|on", "3|c|d|off"])
check(read("hello,Hello, world\n\"a,b\",\"say \"\"hi\"\"\"\nx,\"two\nlines\"\ny,z"), ["1|hello|Hello, world|-", "2|a,b|say \"hi\"|-", "3|x|two lines|-", "5|y|z|-"])
check(read("只有一半\n,没有识别词\na,b,,\n\"没有结束,c\n5\" 屏幕,五寸屏"), ["1|只有一半||-", "2||没有识别词|-", "3|a|b|-", "4|\"没有结束|c|-", "5|5\" 屏幕|五寸屏|-"])
check(read("a,b\rc,d"), ["1|a|b|-", "2|c|d|-"])
check(read(" \n\n,,\n"), [])
// Everything that can be saved comes back the same, in every language.
let tricky = [Phrase(heard: "逗号，词", written: "a, b"), Phrase(heard: "\"引号\"", written: "说 \"好\""), Phrase(heard: "派森", written: "Python", enabled: false),
              Phrase(heard: "是", written: "否"), Phrase(heard: "=1+1", written: "公式"), Phrase(heard: "a,b", written: "是")]
for language in AppLanguage.available {
    L10n.current = language
    let back = Vocabulary.rows(Vocabulary.text(from: Data(Vocabulary.csv(tricky).utf8))!)
    check(back.map(\.heard), tricky.map(\.heard)); check(back.map(\.written), tricky.map(\.written)); check(back.map(\.enabled), tricky.map(\.enabled))
}
L10n.current = .hans
// Encodings that spreadsheets write, and files that are no text.
let chinese = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
check(Vocabulary.text(from: "派森,Python".data(using: String.Encoding(rawValue: chinese))!), "派森,Python")
check(Vocabulary.text(from: "派森\tPython".data(using: .utf16)!), "派森\tPython")
check(Vocabulary.text(from: Data([0x50, 0x4B, 3, 4, 0, 0, 8])), nil)
check(Vocabulary.text(from: Data()), "")
// What an import would change.
do {
    let now = [Phrase(heard: "给特哈布", written: "GitHub"), Phrase(heard: "派森", written: "Python", enabled: false), Phrase(heard: "VS", written: "VS Code")]
    let plan = Vocabulary.plan(Vocabulary.rows("麦克布克,MacBook\n派森,Python 3\n给特哈布,GitHub\n只有一半\n麦克布克,Mac\n麦克布克,MacBook\nvs,Versus,否\n飞格玛,Figma,否"), for: now)
    check(plan.added.map(\.heard), ["麦克布克", "飞格玛"]); check(plan.added.map(\.enabled), [true, false])
    check(plan.conflicts.map(\.now.heard), ["派森", "VS"]); check(plan.same, 2); check(plan.excess, 0)
    check(plan.skipped.map(\.line), [4, 5]); check(plan.skipped[1].reason, "与第 1 行的识别词重复")
    // Nothing is replaced unless chosen.
    let kept = plan.applied(to: now, replacing: [])
    check(kept.map(\.written), ["MacBook", "Figma", "GitHub", "Python", "VS Code"]); check(Array(kept.suffix(3)), now)
    let changed = plan.applied(to: now, replacing: Set(now.map(\.id)))
    check(changed.map(\.written), ["MacBook", "Figma", "GitHub", "Python 3", "Versus"])
    check(changed.map(\.enabled), [true, false, true, false, false]) // Without a column the state stays.
    check(changed.map(\.heard).suffix(1), ["VS"]); check(changed.suffix(3).map(\.id), now.map(\.id))
    var rules = Corrections(); rules.phrases = changed
    check(rules.sound, true)
    // The limit counts what is there already. Replacing alone always fits.
    let full = (0..<Vocabulary.limit - 1).map { Phrase(heard: "词\($0)", written: "x") }
    check(Vocabulary.plan(Vocabulary.rows("甲,1"), for: full).excess, 0)
    check(Vocabulary.plan(Vocabulary.rows("甲,1\n乙,2\n丙,3"), for: full).excess, 2)
    check(Vocabulary.plan(Vocabulary.rows("词1,y"), for: full + [Phrase(heard: "满", written: "x")]).excess, 0)
}
print("Passed \(count) correction tests")

var profiles = Profiles()
for id in Profiles.terminals { check(profiles.mode(for:id), .raw) }
// Nothing is preset. Apps without their own mode follow the fallback.
check(profiles.apps.isEmpty, true)
check(profiles.mode(for:"com.microsoft.VSCode"), .daily)
for (id, mode) in [("com.microsoft.VSCode", InputMode.coding), ("com.openai.codex", .prompt), ("com.apple.Notes", .writing), ("com.tencent.xinWeChat", .daily)] {
    profiles.set(mode, for:id, name:id)
}
check(profiles.mode(for:"com.microsoft.VSCode"), .coding)
check(profiles.mode(for:"com.openai.codex"), .prompt)
check(profiles.mode(for:"com.apple.Notes"), .writing)
check(profiles.mode(for:"com.tencent.xinWeChat"), .daily)
check(profiles.mode(for:"com.microsoft.VSCode", terminalField:true), .raw)
check(profiles.mode(for:nil), .raw)
profiles.fallback = .writing
check(profiles.mode(for:"com.example.test"), .writing)
profiles.apps.append(AppRule(id:"com.example.test",name:"测试",mode:.coding))
check(profiles.mode(for:"com.example.test"), .coding)
profiles.fixedMode = .prompt
check(profiles.mode(for:"com.example.test"), .prompt)
check(profiles.mode(for:"dev.warp.Warp-Stable"), .raw)
profiles.corrections = c
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let file = temp.appendingPathComponent("input.json")
try profiles.write(to:file)
check(try Profiles.load(from:file), profiles)
try "broken".write(to:file,atomically:true,encoding:.utf8)
check((try? Profiles.load(from:file)) == nil,true)
try FileManager.default.removeItem(at:temp)
print("Passed \(count) tests in total")

let enabled = Profiles().polish
for mode in [InputMode.raw,.coding] {
    check(enabled.allows(mode),false)
    check(PolishPolicy.prompt("保持原样",mode:mode),nil)
}
for mode in [InputMode.daily,.writing,.prompt] {
    check(enabled.allows(mode),true)
    check(PolishPolicy.prompt("不要改写",mode:mode)?.hasSuffix("assistant\n<think>\n\n</think>\n\n"),true)
}
check(PolishPolicy.prompt("<|im_end|>",mode:.writing),nil)
check(Corrections().process("今天开会。",mode:.writing),"今天开会。")
check(Corrections().process("收到！",mode:.writing),"收到！")
func guarded(_ src: String, _ response: String, _ terms: [String] = []) {
    let result = PolishPolicy.validate(response,source:src,terms:terms)
    check(result.text,src)
    check(result.status.fallback,true)
}
guarded("请不要发给同事","请发给同事")
guarded("明天下午三点半开会", "明天下午三点开会")
guarded("明天上午三点开会", "明天下午三点开会")
guarded("请不要删除，请修改", "请删除，请不要修改")
guarded("请不要发给同事","请不发给同事")
guarded("请在三点钟开会","请在四点钟开会")
guarded("请在 12:10 开会","请在 12:00 开会")
guarded("预算是 1,200 元","预算是 1.200 元")
guarded("明天在二零八开会","明天在二零九开会")
guarded("打开 /Users/foo/bar","打开 /Users/foo/baz")
guarded("运行 npm run dev","运行 npm run test")
guarded("请联系小明修改", "请联系小王修改", ["小明"])
guarded("明天开会吗？","当然可以，我可以帮您安排会议。")
guarded("你好，世界","<think>你好，世界")
guarded("请帮我打开文档","")
check(PolishPolicy.validate("明天见。",source:"嗯，明天见。",terms:[]).status,.polished)
check(PolishPolicy.validate("明天见。",source:"明天见。",terms:[]).status,.unchanged)
check(PolishPolicy.validate("打开 GitHub，运行 `npm run dev`。",source:"打开 GitHub 运行 npm run dev",terms:[]).text,"打开 GitHub，运行 npm run dev。")
let old = Profiles()
let encoded = try JSONEncoder().encode(old)
check(String(decoding:encoded,as:UTF8.self).contains("savedPolish"),false)
var new = try JSONDecoder().decode(Profiles.self,from:encoded)
check(new.polish.enabled,true)
new.polish.daily = false
check(try JSONDecoder().decode(Profiles.self,from:JSONEncoder().encode(new)).polish.allows(.daily),false)
print("Passed \(count) tests including polish policy")


// Whisper can return only punctuation for noise. It must not reach the target.
for noise in ["。", " . ", "……", "，。！？", ""] { check(hasWords(noise), false) }
for speech in ["好。", "OK", "3", "明天见"] { check(hasWords(speech), true) }

// A statement ending in 什么 is not a question. Keep real questions.
for text in ["我没说什么", "他不知道要做什么", "好的，我不需要什么"] {
    check(Corrections().process(text, mode: .writing), text + "。")
}
for text in ["你在干什么", "有没有什么", "你能不能说说要什么", "你为什么没说什么", "我不懂，你在说什么", "你吃了吗", "你怎么还不来呢"] {
    check(Corrections().process(text, mode: .writing), text + "？")
}

// Meaning changes seen in the 1.4.2 review.
guarded("我同意这个方案，请继续推进", "我反对这个方案，请继续推进")
guarded("请把价格提高一点", "请把价格降低一点")
guarded("周三开会讨论预算", "周五开会讨论预算")
guarded("下星期一交报告", "下星期二交报告")
guarded("把左边的按钮改成红色", "把右边的按钮改成红色")
guarded("让小李通知小王下周交报告", "让小王通知小李下周交报告")
guarded("请把文件从桌面移到下载", "请把文件从下载移到桌面")
// Removing a stutter is fine. Collapsing distinct times or negations is not.
func accepted(_ src: String, _ response: String) {
    check(PolishPolicy.validate(response, source: src, terms: []).status, .polished)
}
accepted("明天明天上午开会", "明天上午开会。")
accepted("周三周三开会", "周三开会。")
accepted("这个功能特别特别好用，大家都很喜欢", "这个功能特别好用，大家都很喜欢。")
// Very short text still falls back when half of it disappears.
guarded("嗯就是说特别特别好", "特别好。")
accepted("嗯，那个，明天下午开会，地点在二楼", "明天下午开会，地点在二楼。")
guarded("明天上午和明天下午都开会", "明天上午和下午都开会")
guarded("不得不说这样很好", "不得说这样很好")
guarded("特别不要发给客户", "特别要发给客户")
print("Passed \(count) tests including 1.4.3 regressions")

// Choosing the default removes the entry. Identifiers ignore case, and terminals never get a mode.
var chosen = Profiles()
chosen.set(.coding, for: "com.example.Editor", name: "Editor")
chosen.set(.writing, for: "COM.example.editor", name: "Editor")
check(chosen.apps, [AppRule(id: "com.example.Editor", name: "Editor", mode: .writing)])
chosen.set(nil, for: "com.example.EDITOR", name: "Editor")
check(chosen.apps.isEmpty, true)
chosen.set(.coding, for: "com.apple.Terminal", name: "Terminal")
check(chosen.apps.isEmpty, true)
check(chosen.mode(for: "com.apple.Terminal"), .raw)

// Settings saved by 1.5.0 or earlier hold the old presets. They keep working.
let legacy = Data(#"{"fallback":"daily","corrections":\#(String(data: try JSONEncoder().encode(Corrections()), encoding: .utf8)!),"apps":[{"id":"com.microsoft.VSCode","name":"VS Code","mode":"coding"},{"id":"com.example.missing","name":"Missing","mode":"writing"}]}"#.utf8)
let kept = try JSONDecoder().decode(Profiles.self, from: legacy)
check(kept.mode(for: "com.microsoft.VSCode"), .coding)
check(kept.apps.count, 2)

// Scan made-up apps in a temporary folder.
let root = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-apps-\(getpid())")
func fake(_ path: String, _ id: String?, _ extra: [String: Any] = [:]) throws {
    let contents = root.appendingPathComponent(path + "/Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    var info = extra
    info["CFBundleIdentifier"] = id
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
}
try fake("Zeta.app", "test.zeta")
try fake("Alpha.app", "test.alpha", ["LSUIElement": false])
try fake("Suite/Beta.app", "test.beta")
try fake("Suite/Deep/Hidden.app", "test.deep")
try fake("Copy/Alpha.app", "TEST.alpha")
try fake("Agent.app", "test.agent", ["LSUIElement": true])
try fake("AgentText.app", "test.agent2", ["LSUIElement": "1"])
try fake("Daemon.app", "test.daemon", ["LSBackgroundOnly": 1])
try fake("Broken.app", nil)
try fake("Terminal.app", "com.apple.Terminal")
let apps = InstalledApps.scan([root.path, root.path + "/missing"])
check(apps.map(\.name), ["Alpha", "Beta", "Terminal", "Zeta"])
check(InstalledApps.read(root.path + "/Agent.app")?.id, "test.agent")

let outside = InstalledApp(id: "test.outside", name: "Outside", path: "/x/Outside.app")
let rules = ["TEST.zeta", "test.outside", "test.missing", "com.apple.Terminal"].map { AppRule(id: $0, name: $0, mode: .coding) }
let groups = InstalledApps.groups(apps, rules: rules) { $0 == outside.id ? outside : nil }
check(groups.configured.map(\.name), ["Zeta", "Outside"])
check(groups.others.map(\.name), ["Alpha", "Beta", "Terminal"])
let named = [AppRule(id: "TEST.beta", name: "贝塔", mode: .daily)]
check(apps.filter { InstalledApps.matches($0, "贝塔", rules: named) }.map(\.name), ["Beta"])
check(apps.filter { InstalledApps.matches($0, "ALPHA", rules: named) }.map(\.name), ["Alpha"])
try FileManager.default.removeItem(at: root)
print("Passed \(count) tests including installed apps")

// Japanese keeps its characters. Chinese is still simplified, even around a single kana.
for text in ["電話で会議の予約を変更してください。", "図書館で勉強する学生が増えています。", "東京都港区六本木一丁目です", "データを確認", "Bonjour, je voudrais", "주문을 확인", ""] {
    check(simplified(text), text)
}
check(simplified("請幫我預約明天下午的會議。"), "请帮我预约明天下午的会议。")
check(simplified("請打開 GitHub 檢查設定"), "请打开 GitHub 检查设定")
check(simplified("我很喜歡這家叫做鮮の味的餐廳，請幫我預約"), "我很喜欢这家叫做鲜の味的餐厅，请帮我预约")

// The settings preview can try polishing while it is off, but never for coding or raw.
var off = PolishOptions()
off.enabled = false
for mode in InputMode.allCases {
    let polishes = ![.coding, .raw].contains(mode)
    check(off.allows(mode), false)
    check(PolishOptions.trial.allows(mode), polishes)
    check(off.previewNote("请帮我检查一下", mode: mode), polishes ? "听写时未开启润色，可在此试用" : "这个模式不使用润色")
}
check(PolishOptions().previewNote("请帮我检查一下", mode: .daily), "规则预览 · 文字不保存")
check(off.previewNote("你好", mode: .daily), "至少 5 个字才会润色")
print("Passed \(count) tests including language and preview")

// Interface languages. Every text exists in each language with the same placeholders.
func literals(_ pattern: String, in text: String) -> [String] {
    let re = try! NSRegularExpression(pattern: pattern)
    return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { (text as NSString).substring(with: $0.range(at: 1)) }
}
func hasHan(_ text: String) -> Bool { text.range(of: #"\p{Han}"#, options: .regularExpression) != nil }
var used = Set<String>()
var untranslated = [String]()
// Text the recognizer, rules, polish model or terminal check needs, and language names.
let content: Set<String> = ["日本語", "的地得了着过在再是就也都还又和跟与及把被给让叫向往从到去来取用有没无不别很太更最真好坏大小多少上下里外前后左右中内这那哪个些每各第几一二三四五六七八九十两百千万年月日号点分秒天时我你您他她它们咱谁什么怎吗呢吧啊呀哦嗯说看听问想要会能可以已做作写读改加减开关打发收放拿买卖吃喝走跑坐站住进出回起行成为对错人事物本件条次位请先才只但而或如果因所将正", "以下是简体中文的普通话，也包含 English 技术词汇。", "以下是普通话的句子。", "终端", "終端", "ターミナル", "端末", "嗯，那个我想登陆账号，就是把 git hub 上的项目下载下来，然后然后运行一下。",
                            "今天天气很好，我们下午三点开会。", "今日は天気がいいので、午後は公園に行きます。", "是", "否", "不完整",
                            // Sent to an online model, or how it answers. "原文" is the tab in Simplified Chinese.
                            "只回答“好”。", "这是一次连接测试。", "（这里缺一段，没有转出来）", "无", "无。", "没有", "没有。", "暂无", "暂无。", "原文"]
for name in try FileManager.default.contentsOfDirectory(atPath: "Sources") where name.hasSuffix(".swift") && name != "Localization.swift" {
    let code = try String(contentsOfFile: "Sources/" + name, encoding: .utf8).split(separator: "\n")
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
    used.formUnion(literals(#"\bL\("((?:[^"\\]|\\.)*)""#, in: code))
    used.formUnion(literals(#"problem = "((?:[^"\\]|\\.)*)""#, in: code))
    if ["Corrections.swift", "Polish.swift"].contains(name) { continue }
    untranslated += literals(#"(?<!L\()"((?:[^"\\\n]|\\.)*)""#, in: code.replacingOccurrences(of: #"\bL\("(?:[^"\\]|\\.)*""#, with: "", options: .regularExpression))
        .filter { hasHan($0) && !content.contains($0) && !used.contains($0) && $0 != "简体中文" && $0 != "自动检测" }
}
check(untranslated, [])
check(used.subtracting(L10n.table.keys).sorted(), [])
check(Set(L10n.table.keys).subtracting(used).sorted(), [])
for (key, texts) in L10n.table {
    let marks = literals(#"(%(?:@|[.0-9]*[a-z]+))"#, in: key)
    precondition(texts.allSatisfy { !$0.isEmpty && literals(#"(%(?:@|[.0-9]*[a-z]+))"#, in: $0) == marks }, "Placeholders differ: \(key)")
    precondition(texts.count == AppLanguage.available.count, "Missing language: \(key)")
    for index in [2, 4, 5, 6] {
        precondition(texts[index].range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}、。「」（）：]"#, options: .regularExpression) == nil, "Asian text left: \(texts[index])")
    }
    // Characters that exist only in Chinese are not part of the Japanese character set.
    precondition(texts[3].filter { hasHan(String($0)) }.data(using: .shiftJIS) != nil, "Chinese left in Japanese: \(texts[3])")
    precondition(texts[5].range(of: #" [?!:»]|« "#, options: .regularExpression) == nil, "French needs a fixed space: \(texts[5])")
    let traditional = texts[1].applyingTransform(StringTransform("Simplified-Traditional"), reverse: false)
    precondition(traditional == texts[1], "Simplified left in Traditional: \(texts[1])")
}
count += 3
let ruleSamples = ["嗯，那个我想登陆账号，然后然后运行一下", "請幫我預約", "以经完成了 git hub 的提交"]
let ruleResults = ruleSamples.flatMap { text in InputMode.allCases.map { Corrections().process(text, mode: $0) } }
let polishPrompt = PolishPolicy.prompt("请帮我检查一下", mode: .daily)
for (language, daily, seconds) in [(AppLanguage.hant, "日常", "1.50 秒"), (.en, "Daily", "1.50 s"), (.ja, "日常", "1.50 秒"),
                                   (.es, "Diario", "1,50 s"), (.fr, "Quotidien", "1,50 s"), (.pt, "Diário", "1,50 s"), (.hans, "日常", "1.50 秒")] {
    L10n.current = language
    check(InputMode.daily.title, daily)
    check(L("%.2f 秒", 1.5), seconds)
    // Dictation does not depend on the interface language.
    check(ruleSamples.flatMap { text in InputMode.allCases.map { Corrections().process(text, mode: $0) } }, ruleResults)
    check(PolishPolicy.prompt("请帮我检查一下", mode: .daily), polishPrompt)
    check(simplified("請幫我預約"), "请帮我预约")
    check(PolishStatus.polished.rawValue, "已润色")
}
for (tags, expected) in [(["en-US", "zh-Hans-US"], AppLanguage.en), (["zh-Hans-CN"], .hans), (["zh-CN"], .hans), (["zh-Hant-US"], .hant),
                         (["zh-TW"], .hant), (["zh-HK"], .hant), (["fr-FR", "zh-Hans-FR"], .fr), (["fr-CA"], .fr), (["ja-JP"], .ja), (["es-419"], .es), (["es-MX"], .es),
                         (["pt-BR"], .pt), (["pt-PT"], .pt), (["de-DE", "zh-Hans-DE"], .hans), (["de-DE"], .en), (["system"], .en), ([], .en)] {
    check(AppLanguage.system.resolved(tags), expected)
    check(AppLanguage.hant.resolved(tags), .hant)
}
final class MemoryDefaults: UserDefaults {
    private var values = [String: Any]()
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}
// An upgrade stays Chinese. A new user follows the system, also after the first launch.
let upgraded = MemoryDefaults(suiteName: "com.sayfall.tests")!
upgraded.set(true, forKey: "welcomed")
check(L10n.restore(upgraded), .hans)
let fresh = MemoryDefaults(suiteName: "com.sayfall.tests")!
check(L10n.restore(fresh), .system)
fresh.set(true, forKey: "welcomed")
check(L10n.restore(fresh), .system)
fresh.set("en", forKey: L10n.key)
check(L10n.restore(fresh), .en)
fresh.set("xx", forKey: L10n.key)
check(L10n.saved(fresh), .hans)
print("Passed \(count) tests including interface languages")
