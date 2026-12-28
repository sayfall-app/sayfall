import SwiftUI
import AppKit

// The production settings window and menu with default data. Reads no user vocabulary, saves nothing,
// starts no microphone. Windows stay off screen and never take focus. Run through render.sh.
var checks = 0
func check(_ ok: Bool, line: UInt = #line) {
    precondition(ok, "Settings check failed at line \(line)")
    checks += 1
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.applicationIconImage = NSImage(contentsOfFile: "Assets/AppIcon.icns")

final class MemoryDefaults: UserDefaults {
    var values = [String: Any]()
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
}
// Stand-in model folders with empty files of the right length. The real library is never touched.
let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-models-\(getpid())")
defer { try? FileManager.default.removeItem(at: sandbox) }
TranscriptStore.folder = sandbox.appendingPathComponent("transcripts")
// The real keys are never touched.
final class MemoryKeys: KeyStore {
    var keys: [OnlineService: String] = [:]
    func has(_ service: OnlineService) -> Bool { keys[service] != nil }
    func read(_ service: OnlineService) -> String? { keys[service] }
    func save(_ key: String, _ service: OnlineService) -> Bool { keys[service] = key; return true }
    func remove(_ service: OnlineService) -> Bool { keys[service] = nil; return true }
}
OnlineSettings.makeKeys = { MemoryKeys() }
func place(_ url: URL, _ size: Int64) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    precondition(FileManager.default.createFile(atPath: url.path, contents: nil))
    let handle = try FileHandle(forWritingTo: url)
    try handle.truncate(atOffset: UInt64(size))
    try handle.close()
}
ModelFile.shared = sandbox.appendingPathComponent("shared")
ModelFile.own = sandbox.appendingPathComponent("own")

// A new user without a model. The spoken language decides which one is offered.
let fresh = MemoryDefaults(suiteName: "com.sayfall.tests")!
InputControls.store = fresh
check(["zh-Hans-CN", "en-US", "ja-JP", "es-MX", "fr-FR", "pt-BR", "de-DE"].map { InputControls.spoken([$0]) } == [0, 2, 3, 4, 5, 6, 1])
check((0..<7).map { InputControls.recommended($0) } == [.qwen, .whisper, .qwen, .whisper, .whisper, .whisper, .whisper])
check(InputControls.languageOrder.sorted() == Array(InputControls.languages.indices))
do {
    let starter = InputControls()
    check(!starter.model.available && starter.language == InputControls.spoken())
    starter.startWelcome()
    starter.language = 4
    try place(ModelFile.qwen.ownURL, ModelFile.qwen.size)
    starter.models.refresh()
    starter.refresh()
    check(starter.model == .qwen && starter.welcome)
    try place(ModelFile.whisper.ownURL, ModelFile.whisper.size)
    starter.models.refresh()
    starter.endWelcome()
    check(!starter.welcome && starter.model == .whisper)
    check(starter.transcribeModel == .whisper && fresh.values["transcribeModel"] == nil)
    check(fresh.values["model"] as? String == "whisper" && fresh.values["language"] as? Int == 4 && fresh.bool(forKey: "welcomed"))
    // Deleting the model in use falls back to the other one and keeps the saved choice.
    starter.models.remove(.whisper)
    check(starter.model == .qwen && fresh.values["model"] as? String == "whisper")
    starter.models.remove(.qwen)
    check(!starter.model.available)
    // The first model may also be one the user brought. Finishing the welcome page keeps it.
    let own = OwnModel(name: "Big ASR.gguf"), other = OwnModel(name: "ggml-small.bin")
    for model in [own, other] { try place(model.url, 2_000_000) }
    starter.startWelcome()
    starter.refresh()
    check(starter.models.added == [own, other] && starter.model == .own(own))
    starter.choose(.own(own))
    try place(ModelFile.whisper.ownURL, ModelFile.whisper.size)
    starter.refresh()
    starter.endWelcome()
    check(starter.model == .own(own) || fresh.values["model"] as? String == "own:Big ASR.gguf")
    starter.choose(.own(other))
    check(fresh.values["model"] as? String == "own:ggml-small.bin" && InputControls().model == .own(other))
    // Removing one that is not in use changes nothing else. Removing the one in use moves to the recommended model.
    var changes = 0
    starter.onModelChange = { changes += 1 }
    starter.remove(own)
    check(starter.model == .own(other) && changes == 0 && starter.models.added == [other])
    starter.locked = true
    starter.remove(other)
    check(starter.models.added == [other])
    starter.locked = false
    starter.remove(other)
    check(starter.model == .whisper && fresh.values["model"] as? String == "whisper" && changes == 1 && starter.models.added.isEmpty)
    // The last model of all.
    starter.models.remove(.whisper)
    try place(own.url, 2_000_000)
    starter.refresh()
    starter.choose(.own(own))
    check(starter.model == .own(own))
    starter.remove(own)
    check(!starter.model.available && starter.model == .whisper)
    let menu = NSMenu()
    App().menuNeedsUpdate(menu)
    check(menu.items[0].title == "⚠︎ 需要下载语音模型…")
    check(menu.items.first { $0.title == "智能润色" }?.isEnabled == false)
}
// An upgrade keeps Chinese and Qwen, whatever the system language is.
let upgraded = MemoryDefaults(suiteName: "com.sayfall.tests")!
upgraded.set(true, forKey: "welcomed")
InputControls.store = upgraded
for file in ModelFile.allCases { try place(file.sharedURL, file.size) }
check(InputControls().language == 0 && InputControls().model == .qwen && !InputControls().welcome)

// Files keep the model they had when dictation changes, and the other way round. Both choices last.
do {
    let one = InputControls()
    check(one.transcribeModel == .qwen && upgraded.values["transcribeModel"] == nil)
    one.choose(.whisper)
    check(one.model == .whisper && one.transcribeModel == .qwen && InputControls().transcribeModel == .qwen && InputControls().model == .whisper)
    one.chooseTranscribe(.whisper)
    one.choose(.qwen)
    check(one.model == .qwen && one.transcribeModel == .whisper && InputControls().transcribeModel == .whisper)
    // A model that is gone is left without changing the choice, and one that is removed gives the choice back.
    let own = OwnModel(name: "Files.gguf")
    try place(own.url, 2_000_000)
    one.refresh()
    var changes = 0
    one.onModelChange = { changes += 1 }
    one.chooseTranscribe(.own(own))
    check(one.transcribeModel == .own(own) && one.model == .qwen && changes == 0)
    try FileManager.default.removeItem(at: own.url)
    one.refresh()
    check(one.transcribeModel == .qwen && upgraded.values["transcribeModel"] as? String == "own:Files.gguf")
    try place(own.url, 2_000_000)
    one.refresh()
    check(one.transcribeModel == .own(own))
    one.remove(own)
    check(one.transcribeModel == .qwen && upgraded.values["transcribeModel"] == nil && changes == 0)
    one.chooseTranscribe(.own(own))
    check(one.transcribeModel == .qwen)
    upgraded.values["transcribeModel"] = "nonsense"
    check(InputControls().transcribeModel == .qwen)
    for key in ["transcribeModel", "model"] { upgraded.values[key] = nil }
}

let preferences = InputPreferences(file: nil)
preferences.value.polish.enabled.toggle()
check(preferences.warning == nil)
preferences.value = Profiles()
// Only apps that ship with macOS, so screenshots do not show what else is installed.
InstalledApps.folders = ["/System/Applications"]
preferences.value.set(.writing, for: "com.apple.Notes", name: "备忘录")
preferences.value.set(.coding, for: "com.example.missing", name: "未安装")
let system = InstalledApps.scan()
check(system.contains { $0.id == "com.apple.Notes" } && system.contains { $0.id == "com.apple.Terminal" })
check(InstalledApps.groups(system, rules: preferences.value.apps).configured.map(\.id) == ["com.apple.Notes"])

// A saved file still round-trips, and a damaged one is kept.
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-\(getpid())")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }
let file = folder.appendingPathComponent("input.json")
let stored = InputPreferences(file: file)
stored.value.fixedMode = .writing
check(InputPreferences(file: file).value.fixedMode == .writing)
// Asking about corrected words is on, also with settings from before it existed, and stays off once turned off.
check(stored.value.offersEntries && InputPreferences(file: file).value.offersEntries)
check(try !String(contentsOf: file, encoding: .utf8).contains("savedOffers"))
stored.value.offersEntries = false
check(!InputPreferences(file: file).value.offersEntries && InputPreferences(file: file).value.fixedMode == .writing)
try Data("damaged".utf8).write(to: file)
let damaged = InputPreferences(file: file)
check(damaged.warning != nil)
damaged.value.fixedMode = .raw
check(try String(contentsOf: file, encoding: .utf8) == "damaged")

// The recording length: two minutes unless chosen, never outside the choices, saved at once.
do {
    let usual = InputControls.store, own = MemoryDefaults(suiteName: "com.sayfall.length")!
    defer { InputControls.store = usual }
    InputControls.store = own
    check(InputControls().minutes == 2)
    for (saved, wanted) in [(3, 3), (5, 5), (1, 2), (6, 2), (-4, 2)] {
        own.values["recordingMinutes"] = saved
        check(InputControls().minutes == wanted)
    }
    let chosen = InputControls()
    chosen.minutes = 4
    check(own.values["recordingMinutes"] as? Int == 4 && InputControls().minutes == 4)
}

// An entry from a transcript is written first. If that fails, it is not used either.
do {
    let place = folder.appendingPathComponent("add.json"), one = InputPreferences(file: place), phrase = Phrase(heard: "林月", written: "林悦")
    check(one.add(phrase) && InputPreferences(file: place).value.corrections.phrases.first == phrase && one.value.corrections.phrases.first == phrase)
    let before = one.value.corrections.phrases.count
    check(!damaged.add(phrase) && !damaged.value.corrections.phrases.contains(phrase))
    try FileManager.default.removeItem(at: place)
    try FileManager.default.createDirectory(at: place.appendingPathComponent("x"), withIntermediateDirectories: true)
    check(!one.add(Phrase(heard: "甲乙", written: "丙")) && one.value.corrections.phrases.count == before)
}

// Other sound while recording: unchanged unless chosen, saved at once, and honest about the output device.
do {
    struct Output: SoundDevices {
        var level: Float?
        func standard() -> String? { "x" }
        func volume(_ uid: String) -> Float? { level }
        func muted(_ uid: String) -> Bool? { nil }
        func setVolume(_ uid: String, _ value: Float) { fatalError("The settings must not change the volume") }
        func setMuted(_ uid: String, _ value: Bool) { fatalError("The settings must not change the volume") }
    }
    let usual = InputControls.store, own = MemoryDefaults(suiteName: "com.sayfall.sound")!
    defer { InputControls.store = usual }
    InputControls.store = own
    let first = InputControls()
    check(first.otherSound == .keep && first.soundAdjustable)
    first.soundDevices = Output(level: nil)
    first.otherSound = .lower
    check(!first.soundAdjustable && own.values["otherSound"] as? Int == 1)
    first.soundDevices = Output(level: 0.5)
    first.otherSound = .mute
    check(first.soundAdjustable && InputControls().otherSound == .mute)
    own.values["otherSound"] = 9
    check(InputControls().otherSound == .keep)
}

// The menu bar icon, drawn over blue. Every state keeps the cap, and a cutout shows the menu bar, not a hole.
do {
    func pixels(_ state: MenuBarState) -> (Double, Double) -> NSColor {
        let icon = menuBarIcon(state)
        check(icon.isTemplate && icon.size == NSSize(width: 21, height: 16))
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 84, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = icon.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1).set()
        NSRect(origin: .zero, size: icon.size).fill()
        icon.draw(in: NSRect(origin: .zero, size: icon.size))
        NSGraphicsContext.restoreGraphicsState()
        return { x, y in bitmap.colorAt(x: Int(x * 4), y: Int(y * 4))! }
    }
    func filled(_ color: NSColor) -> Bool { color.alphaComponent > 0.99 && color.blueComponent < 0.05 }
    func open(_ color: NSColor) -> Bool { color.alphaComponent > 0.99 && color.blueComponent > 0.95 }
    let idle = pixels(.idle), recording = pixels(.recording), busy = pixels(.busy)
    for icon in [idle, recording, busy] { check(filled(icon(10.5, 0.6)) && filled(icon(19.4, 8)) && filled(icon(1.6, 8)) && open(icon(0.3, 0.3))) }
    let quote = (6.9, 10.0), cursor = (15.25, 5.0), above = (9.5, 3.0), dot = (10.5, 8.0)
    check(filled(idle(quote.0, quote.1)) && filled(idle(cursor.0, cursor.1)) && open(idle(above.0, above.1)))
    check(open(recording(quote.0, quote.1)) && open(recording(cursor.0, cursor.1)) && filled(recording(above.0, above.1)))
    check(filled(busy(dot.0, dot.1)) && open(busy(quote.0, quote.1)) && open(busy(cursor.0, cursor.1)) && open(busy(above.0, above.1)))
}

// The idle menu. An App that was never launched has no shortcut and no previous result.
let menu = NSMenu()
App().menuNeedsUpdate(menu)
var titles = menu.items.filter { !$0.isSeparatorItem }.map { $0.title.components(separatedBy: "\t")[0] }
if titles.first?.hasPrefix("⚠︎") == true { titles.removeFirst() }
check(titles == ["开始听写", "复制上次结果", "改正上次结果…", "打开 Sayfall…", "打开笔记…", "转录音频…", "输入模式", "智能润色", "设置…", "退出 Sayfall"])
check(menu.items.first { $0.title.hasPrefix("输入模式") }?.submenu?.numberOfItems == 6)
check(menu.items.first { $0.title == "复制上次结果" }?.isEnabled == false)
check(menu.items.first { $0.title == "改正上次结果…" }?.isEnabled == false)
check(App.copyTitle(stale: false) == "复制上次结果" && App.copyTitle(stale: true) == "复制更早的结果（刚才没有识别出来）")
for (language, expected) in [(AppLanguage.hant, ["開始聽寫", "拷貝上次結果", "改正上次結果…", "打開 Sayfall…", "打開筆記…", "轉錄音訊…", "輸入模式", "智慧潤飾", "設定…", "結束 Sayfall"]),
                             (.en, ["Start Dictation", "Copy Last Result", "Correct Last Result…", "Open Sayfall…", "Open Notes…", "Transcribe Audio…", "Mode", "Polish Text", "Settings…", "Quit Sayfall"]),
                             (.ja, ["音声入力を開始", "前回の結果をコピー", "前回の結果を直す…", "Sayfall を開く…", "メモを開く…", "音声の文字起こし…", "入力モード", "文章の校正", "設定…", "Sayfall を終了"]),
                             (.es, ["Iniciar dictado", "Copiar último resultado", "Corregir último resultado…", "Abrir Sayfall…", "Abrir Notas…", "Transcribir audio…", "Modo", "Pulir texto", "Ajustes…", "Salir de Sayfall"]),
                             (.fr, ["Démarrer la dictée", "Copier le dernier résultat", "Corriger le dernier résultat…", "Ouvrir Sayfall…", "Ouvrir Notes…", "Transcrire l’audio…", "Mode", "Retoucher le texte", "Réglages…", "Quitter Sayfall"]),
                             (.pt, ["Iniciar ditado", "Copiar último resultado", "Corrigir último resultado…", "Abrir Sayfall…", "Abrir Notas…", "Transcrever áudio…", "Modo", "Refinar texto", "Ajustes…", "Encerrar Sayfall"])] {
    L10n.current = language
    App().menuNeedsUpdate(menu)
    var titles = menu.items.filter { !$0.isSeparatorItem }.map { $0.title.components(separatedBy: "\t")[0] }
    if titles.first?.hasPrefix("⚠︎") == true { titles.removeFirst() }
    check(titles == expected)
}
L10n.current = .hans

// Notes never touch the last dictation, whatever happens to them, and their files stay in the test folder.
do {
    let usual = InputControls.store, own = MemoryDefaults(suiteName: "com.sayfall.notes")!
    defer { InputControls.store = usual }
    InputControls.store = own
    let app = App(), place = folder.appendingPathComponent("notes"), clipboard = NSPasteboard.general.changeCount
    app.hud.panel.alphaValue = 0
    app.hud.hintPanel.alphaValue = 0
    let notes = app.controls.notes
    func rows() -> [NSMenuItem] { app.menuNeedsUpdate(menu); return menu.items }
    func row(_ title: String) -> NSMenuItem? { rows().first { $0.title.components(separatedBy: "\t")[0] == title } }
    func settled() { for _ in 0..<4 { NoteFiles.shared.queue.sync {}; RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) } }
    check(row("记一条笔记") == nil && !app.controls.showsDock && !notes.enabled && !FileManager.default.fileExists(atPath: place.path))
    app.remember(raw: "听写甲", corrected: "听写甲。", polished: PolishResult(text: "听写甲。", status: .skipped), mode: .daily)
    notes.onEnabled = nil
    check(notes.enable(place) && row("记一条笔记")?.isEnabled == true)
    // The Dock icon comes with notes and can be turned off. The choice is kept.
    check(app.controls.showsDock)
    app.controls.dockIcon = false
    check(!app.controls.showsDock && own.object(forKey: "dockIcon") as? Bool == false && !InputControls().dockIcon)
    app.controls.dockIcon = true
    check(app.controls.showsDock)
    // The menu bar of the Dock app. Every command reaches something, and no shortcut is used twice.
    for language in AppLanguage.allCases {
        L10n.current = language
        let full = app.mainMenu(dock: true), plain = app.mainMenu(dock: false)
        check(full.items.map(\.title) == ["Sayfall", L("文件"), L("编辑"), L("窗口")] && plain.items.map(\.title) == [L("编辑")])
        let commands = full.items.flatMap { $0.submenu!.items }.filter { !$0.isSeparatorItem }
        let keys = commands.map(\.keyEquivalent).filter { !$0.isEmpty }
        check(Set(keys).count == keys.count && Set(["q", ",", "h", "w", "m", "c", "v"]).isSubset(of: keys))
        check(commands.allSatisfy { $0.action != nil && ($0.target == nil || $0.target!.responds(to: $0.action!)) })
    }
    L10n.current = .hans
    // Once in the real Dock, without taking the focus.
    if CommandLine.arguments.contains("--notes"), !CommandLine.arguments.contains("--second") {
        app.updateDock()
        check(NSApp.activationPolicy() == .regular && !NSApp.isActive && NSApp.mainMenu?.numberOfItems == 4)
        app.controls.dockIcon = false
        app.updateDock()
        check(NSApp.activationPolicy() == .accessory && !NSApp.isActive && NSApp.mainMenu?.numberOfItems == 1)
        app.controls.dockIcon = true
    }
    let copy = { row("复制上次结果")?.isEnabled == true && row("改正上次结果…")?.isEnabled == true }
    check(copy())
    app.save("笔记乙", incomplete: false, folder: place, started: Date())
    settled()
    check(copy() && notes.drafts.isEmpty)
    app.save("", incomplete: false, folder: place, started: Date())
    app.save("没写完", incomplete: true, folder: place, started: Date())
    app.save("存不上", incomplete: false, folder: folder.appendingPathComponent("nowhere"), started: Date())
    settled()
    // A service that fails without a model on this Mac: the recording stays in memory and can be tried again.
    do {
        let folders = (ModelFile.shared, ModelFile.own)
        defer { (ModelFile.shared, ModelFile.own) = folders; app.controls.models.refresh() }
        (ModelFile.shared, ModelFile.own) = (sandbox.appendingPathComponent("none"), sandbox.appendingPathComponent("nothing"))
        app.controls.models.refresh()
        let online = app.controls.online, usual = OnlineClient.speechAddress, tone = (0..<16_000).map { Float($0 % 40 < 20 ? 0.2 : -0.2) }
        defer { OnlineClient.speechAddress = usual; app.controls.choose(nil, for: .note); app.controls.choose(nil, for: .dictation); _ = online.remove(.openai) }
        OnlineClient.speechAddress = { _ in URL(string: "http://127.0.0.1:1/")! }
        check(online.save("test-key-only", .openai) && !app.controls.model.available && !app.controls.canHear(.note) && rows().contains { $0.title == L("⚠︎ 需要下载语音模型…") })
        app.controls.choose(.openai, for: .note)
        check(app.controls.canHear(.note) && !app.controls.canHear(.dictation) && app.controls.service(for: .dictation) == nil)
        app.controls.choose(.openai, for: .dictation)
        check(!rows().contains { $0.title == L("⚠︎ 需要下载语音模型…") } && row("重试刚才的录音") == nil)
        func wait() { let end = Date(timeIntervalSinceNow: 5); while app.controls.locked, Date() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) } }
        let plan = App.NotePlan(folder: place, started: Date())
        app.recognize(App.Take(samples: tone, rate: 16_000, mode: .writing, settings: Profiles(), note: plan, partial: false), note: plan, message: "")
        check(app.controls.locked)
        wait()
        check(app.kept?.use == .note && row("重试刚才的录音")?.isEnabled == true && copy() && !rows().contains { $0.title.contains("OpenAI") })
        let again = row("重试刚才的录音")!
        _ = again.target!.perform(again.action!)
        check(app.kept == nil && app.controls.locked)
        wait()
        check(app.kept?.again == true)
        // The same for dictation, which keeps the earlier result.
        app.recognize(App.Take(samples: tone, rate: 16_000, mode: .daily, settings: Profiles(), note: nil, partial: false), into: nil, clipboard: 0, message: "")
        wait()
        check(app.kept?.use == .dictation && row("复制更早的结果（刚才没有识别出来）") != nil && NSPasteboard.general.changeCount == clipboard)
        app.remember(raw: "听写甲", corrected: "听写甲。", polished: PolishResult(text: "听写甲。", status: .skipped), mode: .daily)
    }
    check(copy() && notes.drafts.count == 1 && rows().contains { $0.title == "⚠︎ 有 1 条笔记没存上…" })
    let text = try String(contentsOf: NoteFiles.url(place, NoteDate.day(Date())), encoding: .utf8)
    check(text.contains("笔记乙") && text.contains(" · 不完整") && !text.contains("听写甲") && !text.contains("存不上"))
    check(NSPasteboard.general.changeCount == clipboard)
    app.hud.hideNow()
}
do { // Markdown: what is formatted, and what stays as typed.
    typealias M = NoteMarkdown
    check(M.blocks("# 一\n文字\n\n\n- 二\n  - 三\n10. 四\n#不是\n```\n# 码\n```\n~~~\n没完") ==
          [.heading(1, "一"), .text("文字"), .space, .bullet(0, "二"), .bullet(1, "三"), .number(0, "10.", "四"), .text("#不是"), .code("```\n# 码\n```"), .code("~~~\n没完")])
    func shown(_ text: String) -> String { String(M.inline(text).characters) }
    check(shown("**粗**和*斜*") == "粗和斜" && M.inline("**粗**").runs.first?.inlinePresentationIntent == .stronglyEmphasized)
    check(shown("`a*b*` ~~删~~ ``x`y``") == "a*b* 删 x`y" && M.inline("~~删~~").runs.first?.strikethroughStyle == .single)
    for text in ["`没完 ~一~ 3~5 ~~~三~~~ <b>x</b> &amp; 5 * 3 * 2", "![图](https://example.com/a.png)", "a_b_c", "  缩进"] { check(shown(text) == text) }
    func links(_ text: String) -> [String] { M.inline(text).runs.compactMap { $0.link?.absoluteString } }
    check(links("[甲](https://example.com/?a=1&b=2)") == ["https://example.com/?a=1&b=2"])
    check(links("[甲](file:///etc/hosts) [乙](javascript:alert) [丙](x-apple:y)").isEmpty)
    let marked = M.marked(M.inline("**反**馈，反馈"), "反馈")
    check(marked.runs.filter { $0.backgroundColor != nil }.map { String(marked[$0.range].characters) }.joined() == "反馈反馈")
}

typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Capture.self)
func save(_ images: [CGImage], dark: Bool, name: String) throws {
    let w = images[0].width, h = images[0].height, gap = 24
    let sheet = CGContext(data: nil, width: 2 * (w + gap) + gap, height: (images.count + 1) / 2 * (h + gap) + gap, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    sheet.setFillColor(gray: dark ? 0.32 : 0.78, alpha: 1)
    sheet.fill(CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
    for (i, image) in images.enumerated() {
        sheet.draw(image, in: CGRect(x: gap + i % 2 * (w + gap), y: sheet.height - (i / 2 + 1) * (h + gap), width: w, height: h))
    }
    try NSBitmapImageRep(cgImage: sheet.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: ".build/\(name).png"))
}
let controls = InputControls()
controls.key = DictationKey.presets[0]
if CommandLine.arguments.contains("--notes") {
    try notesPictures()
    print("Passed \(checks) settings, menu and notes checks")
    exit(0)
}
if CommandLine.arguments.contains("--transcribe") {
    try transcribePictures()
    print("Passed \(checks) settings, menu and transcription checks")
    exit(0)
}
let firstLaunch = CommandLine.arguments.contains("--models")
// render.sh runs the languages in two halves side by side.
let half = CommandLine.arguments.contains("--second") ? 1 : 0
func mine<T>(_ all: [T]) -> [T] { all.indices.filter { $0 % 2 == half }.map { all[$0] } }
for (dark, language, name) in firstLaunch ? [] : mine([(false, AppLanguage.hans, "light"), (true, .hans, "dark"), (false, .hant, "zh-Hant"), (true, .en, "en"),
                                                                       (false, .ja, "ja"), (true, .es, "es"), (true, .fr, "fr"), (false, .pt, "pt")]) {
    controls.page = .general
    preferences.value.polish.enabled = !dark || language == .en
    let host = NSHostingView(rootView: SettingsShell(controls: controls, preferences: preferences) { _, _, _, _ in })
    let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = host
    window.setContentSize(host.fittingSize)
    check(host.fittingSize == NSSize(width: 780, height: 560))
    window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
    window.orderFrontRegardless()
    // Switching must redraw the open window.
    func picture() -> Data { NSBitmapImageRep(cgImage: capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue()).tiffRepresentation! }
    controls.interface = language == .hans ? .en : .hans
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    let before = picture()
    controls.interface = language
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    check(L10n.current == language && picture() != before)
    window.title = L("Sayfall 设置")
    var images = [CGImage]()
    for page in InputControls.Page.allCases {
        controls.page = page
        RunLoop.main.run(until: Date(timeIntervalSinceNow: page == .apps ? 2 : 0.5))
        check(host.fittingSize == NSSize(width: 780, height: 560))
        images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
    }
    // Online models: two keys, a model of the user's own, and the page for a key.
    do {
        controls.page = .models
        for service in OnlineService.allCases { check(controls.online.save("test-key-only", service)) }
        controls.online.choose(OnlineModel(.openai, "gpt-6-luna"))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
        controls.page = .transcripts
        controls.online.choose(OnlineModel(.deepseek, "deepseek-flash"))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        // Files may go to a service. The first time it is explained, and nothing changes before the user agrees.
        do {
            check(OnlineService.allCases.map(\.speechTitle) == ["OpenAI · gpt-transcribe", "DeepSeek ASR"])
            let shell = window.contentView
            window.contentView = NSHostingView(rootView: TranscriptsPane(controls: controls, models: controls.models, online: controls.online, asking: .openai).frame(width: 780, height: 560))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.8))
            check(controls.online.listener == nil && window.attachedSheet != nil)
            images.append(capture(.null, 8, UInt32(window.attachedSheet!.windowNumber), 1 | 8)!.takeRetainedValue())
            window.endSheet(window.attachedSheet!)
            window.contentView = shell
            // The same for dictation and notes, each by itself.
            for use in RecordingUse.allCases {
                window.contentView = NSHostingView(rootView: Form { ListeningSections(controls: controls, models: controls.models, online: controls.online, notes: controls.notes, asking: .init(use: use, service: .openai)) }.formStyle(.grouped).frame(width: 780, height: 560))
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.8))
                check(controls.service(for: use) == nil && window.attachedSheet != nil)
                images.append(capture(.null, 8, UInt32(window.attachedSheet!.windowNumber), 1 | 8)!.takeRetainedValue())
                window.endSheet(window.attachedSheet!)
            }
            window.contentView = shell
            controls.choose(.openai, for: .dictation)
            check(controls.service(for: .dictation) == .openai && controls.service(for: .note) == nil && controls.online.listener == nil)
            // On its page this is below the fold.
            let asks = controls.notes.onEnabled
            controls.notes.onEnabled = nil
            check(controls.notes.enable(sandbox.appendingPathComponent("listening")))
            window.contentView = NSHostingView(rootView: Form { ListeningSections(controls: controls, models: controls.models, online: controls.online, notes: controls.notes) }.formStyle(.grouped).frame(width: 780, height: 560))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
            images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
            window.contentView = shell
            controls.notes.disable()
            controls.notes.onEnabled = asks
            let local = controls.transcribeModel
            controls.online.listen(.openai)
            check(controls.online.listener == .openai && controls.transcribeModel == local && controls.model == local)
            controls.page = .models
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
            images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
            controls.page = .transcripts
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        }
        images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
        for service in OnlineService.allCases {
            let sheet = NSHostingView(rootView: KeySheet(online: controls.online, service: service).background(Color(nsColor: .windowBackgroundColor)))
            check(sheet.fittingSize.width == 440 && sheet.fittingSize.height < 330)
            window.contentView = NSHostingView(rootView: KeySheet(online: controls.online, service: service).background(Color(nsColor: .windowBackgroundColor)).frame(width: 780, height: 560))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
            images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
        }
        for service in OnlineService.allCases { check(controls.online.remove(service)) }
        check(controls.online.summary == nil && controls.online.speech == nil)
    }
    // Adding several entries at once, and what the import would change.
    do {
        let lines = "麦克布克，MacBook\n飞格玛，Figma\n派森，Python 3\n给特哈布，GitHub\n只有一半\n" + (1...30).map { "虚构词\($0)，Term \($0)" }.joined(separator: "\n")
        for reviewing in [false, true] {
            let sheet = NSHostingView(rootView: ImportSheet(preview: lines, reviewing: reviewing, rules: .constant(Corrections())).frame(width: 780, height: 560))
            check(NSHostingView(rootView: ImportSheet(preview: lines, reviewing: reviewing, rules: .constant(Corrections()))).fittingSize.height <= 540)
            window.contentView = sheet
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
            images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
        }
    }
    // Correcting the last result: before, with a new entry, and with one that replaces an existing entry.
    do {
        let own = InputPreferences(file: nil)
        own.value.corrections.phrases = [Phrase(heard: "麦克布克", written: "Macbook")]
        let raw = "用麦克布克打开塞佛的设置"
        for edited in [nil, "用 MacBook 打开赛佛的设置"] as [String?] {
            let view = CorrectionView(raw: raw, pasted: "用Macbook打开塞佛的设置", mode: .daily, preferences: own, edited: edited, copy: { _ in }, close: {})
            check(NSHostingView(rootView: view).fittingSize.height <= 560)
            window.contentView = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)).frame(width: 780, height: 560))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
            images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
        }
    }
    // The other two text processing tabs, for the added languages.
    if language != .hans {
        for tab in 1...2 {
            window.contentView = NSHostingView(rootView: WritingSettings(preferences: preferences, tab: tab).frame(width: 568, height: 560).padding(.horizontal, 106))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
            images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
        }
    }
    window.orderOut(nil)
    check(preferences.value.apps.count == 2)
    try save(images, dark: dark, name: "settings-\(name)")
}

// First launch and downloads, in every language. Progress is set by hand, nothing is downloaded.
for file in ModelFile.allCases { try FileManager.default.removeItem(at: file.sharedURL) }
for (dark, language, name) in !firstLaunch ? [] : mine([(false, AppLanguage.hans, "zh-Hans"), (false, .hant, "zh-Hant"), (true, .en, "en"),
                                                                        (false, .ja, "ja"), (true, .es, "es"), (true, .fr, "fr"), (false, .pt, "pt")]) {
    InputControls.store = MemoryDefaults(suiteName: "com.sayfall.tests")!
    let controls = InputControls()
    controls.key = DictationKey.presets[0]
    controls.interface = language == .hans ? .en : .hans
    controls.interface = language
    ModelFile.mainland = language == .hans
    controls.language = [AppLanguage.hans, .hant].contains(language) ? 0 : language == .ja ? 3 : 4
    let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = L("Sayfall 设置")
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let host = NSHostingView(rootView: SettingsShell(controls: controls, preferences: preferences) { _, _, _, _ in })
    window.contentView = host
    window.setContentSize(NSSize(width: 780, height: 560))
    window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
    window.orderFrontRegardless()
    var images = [CGImage]()
    func take() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        check(host.fittingSize == NSSize(width: 780, height: 560))
        images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
    }
    let speech = controls.recommended.file!
    controls.startWelcome()
    take()
    controls.models.states[speech] = .loading(speech.size * 42 / 100)
    take()
    controls.models.states[speech] = .partial(speech.size * 42 / 100, .offline)
    take()
    try place(speech.ownURL, speech.size)
    controls.models.states[speech] = .ready
    take()
    controls.endWelcome()
    controls.page = .models
    controls.models.states[.polish] = .loading(384_000_000)
    controls.models.states[speech == .qwen ? .whisper : .qwen] = .missing(.checksum)
    take()
    try FileManager.default.removeItem(at: speech.ownURL)
    for file in ModelFile.allCases { try place(file.sharedURL, file.size); controls.models.states[file] = .ready }
    take()
    check(!controls.models.removable(.qwen))
    // A model the user added, in use, and every step of adding one.
    let own = OwnModel(name: "Qwen3-ASR-1.7B-Q8_0.gguf")
    try place(own.url, 2_490_000_000)
    controls.models.refresh()
    controls.choose(.own(own))
    take()
    let picked = [sandbox.appendingPathComponent("SenseVoice-Small-Q8_0.gguf"), sandbox.appendingPathComponent("model.safetensors")]
    for file in picked { try place(file, 1_880_000_000) }
    let writer = try FileHandle(forWritingTo: picked[0]); try writer.write(contentsOf: Data("GGUF".utf8)); try writer.close()
    let (said, _) = ModelTrial.sentence(InputControls.languages[controls.language].1)
    for heard in [nil, said, "Thank you.", ""] as [String?] {
        ModelTrial.runner = { _, _, done in
            if let heard { done(.success(TrialResult(said: said, heard: heard, seconds: 0.7))) }
            return {}
        }
        controls.trial.start(heard == "" ? picked[1] : picked[0], language: "zh")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let panel = NSHostingView(rootView: TrialPanel(controls: controls, trial: controls.trial).id(heard)
            .background(Color(nsColor: .windowBackgroundColor)).frame(width: 780, height: 560))
        check(panel.fittingSize.height <= 560)
        window.contentView = panel
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
        controls.trial.cancel()
    }
    controls.remove(own)
    check(controls.model == .own(own) ? false : controls.models.added.isEmpty)
    for file in ModelFile.allCases { try FileManager.default.removeItem(at: file.sharedURL) }
    window.orderOut(nil)
    try save(images, dark: dark, name: "models-\(name)")
}
print("Passed \(checks) settings and menu checks")
