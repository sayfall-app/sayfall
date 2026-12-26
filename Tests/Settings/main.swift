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
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
}
// Stand-in model folders with empty files of the right length. The real library is never touched.
let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-models-\(getpid())")
defer { try? FileManager.default.removeItem(at: sandbox) }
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
check(titles == ["开始听写", "复制上次结果", "输入模式", "智能润色", "设置…", "退出 Sayfall"])
check(menu.items.first { $0.title.hasPrefix("输入模式") }?.submenu?.numberOfItems == 6)
check(menu.items.first { $0.title == "复制上次结果" }?.isEnabled == false)
check(App.copyTitle(stale: false) == "复制上次结果" && App.copyTitle(stale: true) == "复制更早的结果（刚才没有识别出来）")
for (language, expected) in [(AppLanguage.hant, ["開始聽寫", "拷貝上次結果", "輸入模式", "智慧潤飾", "設定…", "結束 Sayfall"]),
                             (.en, ["Start Dictation", "Copy Last Result", "Mode", "Polish Text", "Settings…", "Quit Sayfall"]),
                             (.ja, ["音声入力を開始", "前回の結果をコピー", "入力モード", "文章の校正", "設定…", "Sayfall を終了"]),
                             (.es, ["Iniciar dictado", "Copiar último resultado", "Modo", "Pulir texto", "Ajustes…", "Salir de Sayfall"]),
                             (.fr, ["Démarrer la dictée", "Copier le dernier résultat", "Mode", "Retoucher le texte", "Réglages…", "Quitter Sayfall"]),
                             (.pt, ["Iniciar ditado", "Copiar último resultado", "Modo", "Refinar texto", "Ajustes…", "Encerrar Sayfall"])] {
    L10n.current = language
    App().menuNeedsUpdate(menu)
    var titles = menu.items.filter { !$0.isSeparatorItem }.map { $0.title.components(separatedBy: "\t")[0] }
    if titles.first?.hasPrefix("⚠︎") == true { titles.removeFirst() }
    check(titles == expected)
}
L10n.current = .hans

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
