import SwiftUI
import AppKit
import Combine
import AVFoundation
import Carbon.HIToolbox

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let defaults = UserDefaults.standard
    private let worker = DispatchQueue(label: "com.sayfall.speech", qos: .userInitiated)
    private let recognizer = Recognizer()
    let hud = HUD()
    private let menu = NSMenu()
    private var item: NSStatusItem!
    private var settingsWindow: NSWindow?
    private let preferences = InputPreferences()
    private var recordingMode: InputMode = .raw
    private lazy var polisher = PolishEngine(queue: worker)
    private var recordingSettings = Profiles()
    private var beforePolish = ""
    private var polishStatus: PolishStatus?
    private var lastRaw = ""
    private var lastMode = InputMode.daily
    private let edits = EditWatcher()
    private var offersChange: AnyCancellable?
    /// What the capsule is asking about, or has just added.
    private var lesson: Lesson?
    private var declined = Set<String>()
    private var termWindow: NSWindow?
    private let hotKeys = HotKeys()
    private var gesture = SharedGesture()
    let controls = InputControls()
    private var notes: NotesModel { controls.notes }
    private var transcribe: TranscribeModel { controls.transcribe }
    lazy var mainWindow = MainWindow(controls: controls)
    /// When the piece of a transcription that is on the queue began.
    private var pieceStart: TimeInterval?
    /// Where the note being recorded or recognized goes. nil during a dictation.
    struct NotePlan { var folder: URL; var started: Date }
    private var notePlan: NotePlan?
    /// One recording and what is to happen with its text.
    struct Take {
        let samples: [Float], rate: Double
        let mode: InputMode, settings: Profiles
        let note: NotePlan?
        /// The recording broke off.
        let partial: Bool
        var again = false
        var use: RecordingUse { note == nil ? .dictation : .note }
    }
    /// Not recognized by the service nor on this Mac. In memory until it is tried again, the next recording or the end of the app.
    private(set) var kept: Take?
    /// Why the service cannot be used until the user does something.
    private struct Trouble { let use: RecordingUse; let service: OnlineService; let problem: OnlineProblem; let changes: Int }
    private var trouble: Trouble?
    private var refreshTimer: Timer?
    private var microphone: Microphone?
    private var destination: Destination?
    private var search: TargetSearch?
    private var activity = InputActivity(holding: false)
    private var searchTimer: Timer?
    private var busy = false
    private var timer: Timer?
    private var last = ""
    /// The latest recording gave no text, so `last` is from an earlier one.
    private var stale = false
    static func copyTitle(stale: Bool) -> String { stale ? L("复制更早的结果（刚才没有识别出来）") : L("复制上次结果") }
    private var keyName: String { hotKeys.key(for: .dictation)?.name ?? L("菜单栏的听写按钮") }

    private lazy var sound = SoundKeeper(defaults)

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = sound // Takes back what a crash may have left behind.
        L10n.current = L10n.restore(defaults).resolved()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        menu.delegate = self
        updateIcon()
        applyLanguage()
        controls.onDockChange = { [weak self] in self?.updateDock() }
        updateDock()
        controls.onLanguageChange = { [weak self] in
            guard let self else { return }
            self.defaults.set(self.controls.interface.rawValue, forKey: L10n.key)
            self.applyLanguage()
        }
        controls.onWelcomeEnd = { [weak self] in
            guard let self else { return }
            self.settingsWindow?.close()
            if self.controls.model.available { self.hud.show(L("听写已就绪") + "  ·  " + self.keyName, duration: 3) }
        }
        controls.models.onRemove = { [weak self, worker, recognizer, polisher] _ in
            worker.async { recognizer.unload(); polisher.unload() }
            self?.controls.findModel()
        }
        controls.onModelChange = { [worker, recognizer] in worker.async { recognizer.unload() } }
        hotKeys.onKey = { [weak self] use, down, time in self?.keyEvent(use, down, time: time) }
        hotKeys.onEscape = { [weak self] in self?.cancel() }
        hud.capsule.onButton = { [weak self] in self?.answer($0) }
        offersChange = preferences.$value.map { $0.offersEntries && $0.corrections.useDictionary }.removeDuplicates()
            .sink { [weak self] on in if !on { self?.edits.stop() } }
        controls.applyKey = { [weak self] use, key in
            guard let self else { return false }
            return use == .note ? self.registerNote(key) : self.register(key)
        }
        controls.offerNotes = { [weak self] in self?.mainWindow.offer {} }
        mainWindow.onRecord = { [weak self] in self?.toggleNote() }
        mainWindow.onSettings = { [weak self] in self?.openSettings($0) }
        connectTranscriptions()
        notes.onEnabled = { [weak self] on in self?.notesChanged(on) }
        let preferred = DictationKey.saved(defaults)
        if hotKeys.listen() {
            if !register(preferred) {
                for key in DictationKey.presets where key != preferred {
                    if register(key, save: false) { break }
                }
                controls.keyStatus = L("首选快捷键已被占用，当前为 %@", keyName)
            }
            if notes.enabled { _ = registerNote(DictationKey.savedNote(defaults), save: false) }
        }
        if !defaults.bool(forKey: "welcomed"), !controls.canHear(.dictation) {
            controls.startWelcome()
            openSettings(.models)
        } else if hotKeys.key(for: .dictation) == nil || !defaults.bool(forKey: "welcomed") || AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            controls.markWelcomed()
            openSettings(hotKeys.key(for: .dictation) == nil ? .keys : .help)
        } else if !controls.canHear(.dictation) { openSettings(.models)
        } else { hud.show(L("听写已就绪") + "  ·  " + keyName, duration: 2) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controls.refreshAccess()
        // Notes and transcriptions need no access to other apps, so nothing else is asked for here.
        if controls.canHear(.dictation) || mainWindow.window?.isVisible == true { mainWindow.show() } else { openSettings(.models) }
        return false
    }

    /// Transcriptions share the engine and its queue with dictation, one piece at a time.
    private func connectTranscriptions() {
        transcribe.host = .init(recognize: { [weak self] audio, model, done in
            guard let self else { return done(.stopped) }
            self.pieceStart = ProcessInfo.processInfo.systemUptime
            TranscribeModel.recognize(audio, model, self.recognizer, self.worker) { [weak self] heard in
                self?.pieceStart = nil
                done(heard)
            }
        }, cancel: { [recognizer] in recognizer.stopBackground() }, model: { [controls] in controls.transcribeModel },
           rules: { [preferences] in preferences.value.corrections }, add: { [preferences] in preferences.add($0) },
           online: { [controls] in controls.online.listener }, key: { [controls] in controls.online.withKey($0, $1) },
           send: { [controls] audio, service, key, done in
               let task = controls.online.client.hear(audio, service, key: key, done: done)
               return { task.cancel() }
           }, keys: { [controls] in controls.online.changes })
    }
    /// The user has finished speaking. A piece usually ends by itself in a moment. One that takes longer has to give way.
    private func hurryPiece() {
        guard let start = pieceStart else { return }
        let left = max(0, start + 1.5 - ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + left) { [weak self] in
            guard let self, self.pieceStart == start, self.busy else { return }
            self.recognizer.stopBackground()
        }
    }

    /// The icon is there while the window is open, and always for people who keep notes and want it.
    func updateDock() {
        let policy: NSApplication.ActivationPolicy = controls.showsDock ? .regular : .accessory
        installMainMenu()
        guard NSApp.activationPolicy() != policy else { return }
        let front = NSApp.isActive ? NSApp.keyWindow : nil
        NSApp.setActivationPolicy(policy)
        // Leaving the Dock deactivates the app, also while the user is in its settings.
        guard policy == .accessory, let front else { return }
        DispatchQueue.main.async {
            guard front.isVisible else { return }
            NSApp.activate(ignoringOtherApps: true)
            front.makeKeyAndOrderFront(nil)
        }
    }

    private func register(_ key: DictationKey, save: Bool = true) -> Bool {
        guard !busy, microphone == nil, hotKeys.bind(key, for: .dictation) else {
            controls.keyStatus = L("无法注册此组合，请换一个快捷键。")
            return false
        }
        gesture = SharedGesture()
        controls.key = key
        controls.keyStatus = ""
        if save {
            defaults.set(["code": key.code, "flags": key.flags], forKey: "dictationKey")
            if let index = DictationKey.presets.firstIndex(of: key) { defaults.set(index, forKey: "shortcut") }
        }
        return true
    }

    /// Notes can be recorded from the menu and the window without a shortcut.
    private func registerNote(_ key: DictationKey, save: Bool = true) -> Bool {
        guard !busy, microphone == nil, hotKeys.bind(key, for: .note) else {
            controls.noteKeyStatus = L("无法注册 %@，请换一个快捷键。也可以从菜单或笔记窗口开始。", key.name)
            return false
        }
        gesture = SharedGesture()
        controls.noteKey = key
        controls.noteKeyStatus = ""
        if save { defaults.set(["code": key.code, "flags": key.flags], forKey: "noteKey") }
        return true
    }

    private func notesChanged(_ on: Bool) {
        defer { updateDock() }
        if on {
            if !registerNote(DictationKey.savedNote(defaults), save: false) { hud.show(controls.noteKeyStatus, duration: 5) }
        } else {
            hotKeys.unbind(.note)
            controls.noteKey = nil
            controls.noteKeyStatus = ""
            mainWindow.leaveNotes()
        }
    }

    private func keyEvent(_ use: RecordingUse, _ down: Bool, time: TimeInterval) {
        if use == gesture.use || !gesture.recording { activity.shortcut(down: down) }
        if !down {
            performAction(gesture.release(use, at: time, doubleTap: controls.doubleTap))
            return
        }
        if controls.capturing || controls.testing || busy {
            gesture.suppressUntilRelease(use, at: time)
            if controls.capturing { controls.endCapture() }
            return
        }
        performAction(gesture.press(use, at: time, smart: controls.smart, doubleTap: controls.doubleTap))
    }

    private func updateIcon() {
        controls.locked = busy || microphone != nil
        transcribe.held = controls.locked
        if busy { hurryPiece() }
        controls.noteActivity = !controls.locked ? .idle : notePlan == nil ? .blocked : busy ? .busy : .recording
        item?.button?.image = menuBarIcon(busy ? .busy : microphone == nil ? .idle : .recording)
        item?.button?.contentTintColor = microphone == nil ? nil : .systemRed
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        controls.refreshAccess()
        let idle = !busy && microphone == nil
        func add(_ title: String, _ action: Selector? = nil, key: String = "", enabled: Bool = true) -> NSMenuItem {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            entry.isEnabled = enabled
            return entry
        }
        controls.models.refresh()
        controls.findModel()
        if !controls.canHear(.dictation) { _ = add(L("⚠︎ 需要下载语音模型…"), #selector(showModels)) }
        if let trouble, controls.service(for: trouble.use) == trouble.service, controls.online.changes == trouble.changes {
            _ = add("⚠︎ " + trouble.problem.brief(trouble.service) + "…", #selector(showModels))
        }
        if !controls.ready {
            _ = add(controls.microphoneAccess == .authorized ? L("⚠︎ 需要开启辅助功能…") : L("⚠︎ 需要开启麦克风…"), #selector(showHelp))
        }
        if preferences.warning != nil { _ = add(L("⚠︎ 设置存储异常，请检查 input.json"), enabled: false) }
        if !notes.drafts.isEmpty { _ = add(L("⚠︎ 有 %@ 条笔记没存上…", String(notes.drafts.count)), #selector(openNotes)) }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }

        let noting = notePlan != nil
        let dictate = add(noting ? L("开始听写") : busy ? L("正在识别…") : microphone == nil ? L("开始听写") : L("停止并识别"),
                          #selector(toggle), enabled: !busy && !noting)
        if microphone != nil, !noting { _ = add(L("取消本次录音"), #selector(cancel)) }
        if kept != nil { _ = add(L("重试刚才的录音"), #selector(retry), enabled: idle) }
        _ = add(Self.copyTitle(stale: stale && !last.isEmpty), #selector(copyLast), enabled: idle && !last.isEmpty)
        _ = add(L("改正上次结果…"), #selector(correctLast), enabled: idle && !last.isEmpty)
        let versions = NSMenu()
        versions.autoenablesItems = false
        if !lastRaw.isEmpty && lastRaw != last {
            versions.addItem(withTitle: L("上次原文"), action: #selector(copyOriginal), keyEquivalent: "").target = self
        }
        if beforePolish != last && beforePolish != lastRaw {
            versions.addItem(withTitle: L("润色前的文字"), action: #selector(copyBeforePolish), keyEquivalent: "").target = self
        }
        if versions.numberOfItems > 0 { add(L("复制其他版本"), enabled: idle).submenu = versions }
        menu.addItem(.separator())

        var rows = [(item: NSMenuItem, value: String)]()
        if notes.enabled {
            let record = add(!noting ? L("记一条笔记") : busy ? L("正在识别…") : L("停止并保存"), #selector(toggleNote), enabled: idle || noting && !busy)
            rows.append((record, hotKeys.key(for: .note)?.name ?? ""))
            if microphone != nil, noting { rows.append((add(L("取消本次录音"), #selector(cancel)), "Esc")) }
        }
        _ = add(L("打开 Sayfall…"), #selector(openHome))
        _ = add(L("打开笔记…"), #selector(openNotes))
        _ = add(L("转录音频…"), #selector(openTranscribe))
        menu.addItem(.separator())

        let front = NSWorkspace.shared.frontmostApplication
        let mode = preferences.value.mode(for: front?.bundleIdentifier)
        let fixed = preferences.value.fixedMode
        let modes = add(L("输入模式"), enabled: idle)
        let list = NSMenu()
        list.autoenablesItems = false
        for (tag, name) in ([L("按应用自动切换")] + InputMode.allCases.map(\.title)).enumerated() {
            let option = list.addItem(withTitle: name, action: #selector(changeMode), keyEquivalent: "")
            option.tag = tag
            option.target = self
            option.state = tag == (fixed.flatMap { InputMode.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 0) ? .on : .off
        }
        modes.submenu = list
        let polish = add(L("智能润色"), #selector(togglePolish), enabled: idle && PolishEngine.available)
        polish.state = PolishEngine.available && preferences.value.polish.enabled ? .on : .off
        polish.toolTip = polishStatus.map { L("上次听写") + " · " + $0.label }
        menu.addItem(.separator())

        _ = add(L("设置…"), #selector(showSettings), key: ",")
        _ = add(L("退出 Sayfall"), #selector(quit), key: "q")
        // Not a key equivalent: the global shortcut must not fire a second time while the menu is open.
        align([(dictate, hotKeys.key(for: .dictation)?.name ?? "")] + rows + [(modes, fixed == nil ? L("自动") + " · " + mode.title : mode.title)])
    }

    /// Show a value at the right edge of a menu item, like a system shortcut.
    private func align(_ rows: [(item: NSMenuItem, value: String)]) {
        let font = NSFont.menuFont(ofSize: 0)
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        let edge = ceil(max(150, rows.map { width($0.item.title) + 28 + width($0.value) }.max() ?? 0))
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: edge)]
        for (item, value) in rows where !value.isEmpty {
            item.setAccessibilityLabel(item.title + ", " + value)
            item.attributedTitle = NSAttributedString(string: item.title + "\t" + value,
                                                      attributes: [.font: font, .paragraphStyle: style])
        }
    }

    @objc private func changeMode(_ sender: NSMenuItem) {
        preferences.value.fixedMode = sender.tag == 0 ? nil : InputMode.allCases[sender.tag - 1]
        let fixed = preferences.value.fixedMode
        hud.show(fixed.map { L("已选择“%@”模式 · 终端保持原文", $0.title) } ?? L("已恢复按应用切换"), duration: 2)
    }

    /// The menu and settings page rebuild themselves. These keep their text until it is replaced.
    private func applyLanguage() {
        item.button?.toolTip = "Sayfall · " + L("本地语音输入")
        settingsWindow?.title = L("Sayfall 设置")
        installMainMenu()
    }

    // LSUIElement apps do not get a standard Edit menu automatically.
    private func installMainMenu() {
        let menu = mainMenu(dock: controls.showsDock)
        NSApp.mainMenu = menu
        NSApp.windowsMenu = controls.showsDock ? menu.items.last?.submenu : nil
    }

    /// `dock`: the whole menu bar of an app in the Dock. Otherwise only the shortcuts for editing text.
    func mainMenu(dock: Bool) -> NSMenu {
        let main = NSMenu()
        func add(_ title: String) -> NSMenu {
            let menu = NSMenu(title: title)
            main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
            return menu
        }
        if dock {
            let app = add("Sayfall")
            app.addItem(withTitle: L("设置…"), action: #selector(showSettings), keyEquivalent: ",").target = self
            app.addItem(.separator())
            app.addItem(withTitle: L("隐藏 Sayfall"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            app.addItem(.separator())
            app.addItem(withTitle: L("退出 Sayfall"), action: #selector(quit), keyEquivalent: "q").target = self
            let file = add(L("文件"))
            file.addItem(withTitle: L("打开笔记…"), action: #selector(openNotes), keyEquivalent: "").target = self
            file.addItem(withTitle: L("转录音频…"), action: #selector(openTranscribe), keyEquivalent: "").target = self
            file.addItem(withTitle: L("关闭窗口"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        }
        let edit = NSMenu(title: L("编辑"))
        main.addItem(withTitle: L("编辑"), action: nil, keyEquivalent: "").submenu = edit
        for (label, action, key) in [(L("撤销"), "undo:", "z"), (L("重做"), "redo:", "Z"),
                                     (L("剪切"), "cut:", "x"), (L("复制"), "copy:", "c"),
                                     (L("粘贴"), "paste:", "v"), (L("全选"), "selectAll:", "a")] {
            edit.addItem(withTitle: label, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        if dock {
            let window = add(L("窗口"))
            window.addItem(withTitle: L("最小化"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        }
        return main
    }

    @objc private func showSettings() { openSettings(controls.page) }
    @objc private func showModels() { openSettings(.models) }
    @objc private func showHelp() { openSettings(.help) }

    private func openSettings(_ page: InputControls.Page) {
        controls.page = page
        controls.refresh()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.controls.refresh()
        }
        if settingsWindow == nil {
            let view = NSHostingView(rootView: SettingsShell(controls: controls, preferences: preferences) { [worker, polisher] input, mode, config, done in
                worker.async {
                    let start = ProcessInfo.processInfo.systemUptime
                    let result = polisher.polish(input, mode: mode, settings: config)
                    let seconds = ProcessInfo.processInfo.systemUptime - start
                    DispatchQueue.main.async { done(result, seconds) }
                }
            })
            let panel = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable],
                                 backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            panel.title = L("Sayfall 设置")
            panel.contentView = view
            panel.setContentSize(view.fittingSize)
            panel.center()
            settingsWindow = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        refreshTimer?.invalidate()
        controls.endInteraction()
    }

    func windowDidResignKey(_ notification: Notification) { controls.endInteraction() }
    func windowWillMiniaturize(_ notification: Notification) { controls.endInteraction() }

    @objc private func togglePolish() {
        preferences.value.polish.enabled.toggle()
        if !preferences.value.polish.enabled { worker.async { [polisher] in polisher.unload() } }
    }

    @objc private func copyBeforePolish() {
        hud.show(copyText(beforePolish) ? L("已复制润色前的文字") : L("复制失败"), duration: 1)
    }

    @objc private func copyOriginal() {
        hud.show(copyText(lastRaw) ? L("已复制原文") : L("复制失败"), duration: 1)
    }

    @objc private func copyLast() {
        hud.show(copyText(last) ? L("已复制") : L("复制失败"), duration: 1)
    }

    @objc private func toggle() {
        guard !busy else { return }
        controls.endInteraction()
        performAction(gesture.menu(.dictation))
    }

    @objc private func toggleNote() {
        guard !busy, notes.enabled else { return }
        controls.endInteraction()
        performAction(gesture.menu(.note))
    }

    /// The first time explains what is stored and where.
    @objc private func openNotes() { mainWindow.show(.notes) }
    @objc private func openHome() { mainWindow.show(.home) }
    @objc private func openTranscribe() { mainWindow.show(.transcribe) }

    private func performAction(_ action: RecordingGesture.Action) {
        switch action {
        case .none: break
        case .start: startRecording()
        case .discard: discard(nil)
        case .submit: finish()
        }
    }

    private func startRecording() {
        controls.findModel()
        guard controls.canHear(gesture.use) else {
            controls.models.refresh()
            let loading = ModelFile.allCases.first { $0 != .polish && controls.models.state($0).busy }
            guard let loading else {
                discard(L("请先下载语音模型"))
                openSettings(.models)
                return
            }
            // A download is under way, so leave the user where they are.
            if case .loading(let bytes) = controls.models.state(loading) {
                discard(L("语音模型下载中，%@", "\(bytes * 100 / loading.size)%"))
            } else { discard(L("正在校验语音模型…")) }
            return
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            _ = gesture.cancel()
            openSettings(.help)
            return
        }
        let use = gesture.use
        let plan = use == .note ? notes.folder.map { NotePlan(folder: $0, started: Date()) } : nil
        guard use == .dictation || plan != nil else { _ = gesture.cancel(); return }
        let target = Destination()
        activity = InputActivity(holding: gesture.keyDown)
        guard !target.secure else { discard(use == .note ? L("密码框中不能记录") : L("密码框中已停用听写")); return }
        edits.stop()
        lesson = nil
        // A note does not go into the app in front, so its mode does not matter.
        let mode = plan != nil ? .writing : preferences.value.mode(for: target.bundleID, terminalField: target.terminalField)
        let settings = preferences.value
        let mic = Microphone()
        let escape = hotKeys.armEscape(for: use)
        do {
            let live = { [weak self, weak mic] in
                guard let self, let mic, self.microphone === mic else { return }
                self.sound.again()
            }
            try mic.start(uid: controls.uid, live: live) { [weak self, weak mic] in
                guard let self, let mic, self.microphone === mic else { return }
                self.interrupted()
            }
        } catch { discard(error.localizedDescription); return }
        microphone = mic
        kept = nil
        sound.begin(controls.otherSound)
        destination = target
        notePlan = plan
        recordingMode = mode
        recordingSettings = settings
        updateIcon()
        let instruction: String
        if case .held = gesture.phase { instruction = plan == nil ? L("松开后输入") : L("松开后保存") }
        else { instruction = L("再按 %@ 结束", plan == nil ? keyName : hotKeys.key(for: .note)?.name ?? L("菜单栏的“停止并保存”")) }
        let length = TimeInterval(controls.minutes * 60)
        search = plan != nil ? nil : TargetSearch(target.focus, at: ProcessInfo.processInfo.systemUptime)
        hud.record(mode: mode, note: plan != nil, target: target, searching: search != nil, escape: escape,
                   instruction: instruction, limit: length) { [weak mic] in mic?.readPeak() }
        if search != nil {
            let retry = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.lookForTarget() }
            searchTimer = retry
            RunLoop.main.add(retry, forMode: .common)
        }
        let limit = Timer(timeInterval: length, repeats: false) { [weak self, weak mic] _ in
            guard let self, let mic, self.microphone === mic else { return }
            if self.gesture.stop() == .submit { self.finish(timeUp: true) }
        }
        timer = limit
        RunLoop.main.add(limit, forMode: .common)
    }

    private func lookForTarget() {
        guard let search, microphone != nil else { endSearch(); return }
        let current = Destination()
        switch search.check(current.focus, at: ProcessInfo.processInfo.systemUptime) {
        case .waiting: return
        case .found:
            endSearch()
            destination = current
            // A terminal inside an editor may only be recognizable now. It must stay raw text.
            recordingMode = recordingSettings.mode(for: current.bundleID, terminalField: current.terminalField)
            hud.found(current, mode: recordingMode)
        case .missing:
            endSearch()
            let attempt = destination?.focus.allowsAttempt(at: current.focus) == true && undisturbed
            hud.hint(attempt ? L("未找到输入框，将尝试粘贴") : L("未找到输入框，结束后需手动粘贴"))
        case .secure: discard(L("密码框中已停用听写"))
        }
    }

    /// Password fields that an app does not mark usually still turn on secure input.
    private var undisturbed: Bool { activity.undisturbed && !IsSecureEventInputEnabled() }

    private func endSearch() {
        searchTimer?.invalidate()
        searchTimer = nil
        search = nil
    }

    @objc private func cancel() {
        guard microphone != nil else { return }
        discard(L("已取消录音"))
    }

    /// The microphone failed. Recognize what was recorded until then, if there is any speech.
    private func interrupted() {
        guard let microphone, let destination else { return }
        let clipboard = PasteBuffer.shared.stamp
        let (samples, rate) = release(microphone, salvage: true)
        guard Double(samples.count) > rate * 0.5, audible(samples) else { unrecognized(); return }
        _ = gesture.cancel()
        endSearch()
        hotKeys.disarmEscape()
        timer?.invalidate()
        let take = Take(samples: samples, rate: rate, mode: recordingMode, settings: recordingSettings, note: notePlan, partial: true)
        let message = L("录音中断，正在识别已录下的部分…")
        if let notePlan { recognize(take, note: notePlan, message: message) }
        else { recognize(take, into: destination, clipboard: clipboard, message: message) }
    }

    private func unrecognized() {
        if notePlan == nil { stale = true }
        discard(L("录音已中断，这段没有识别，请检查麦克风后重说"), duration: 4)
    }

    private func discard(_ message: String?, duration: TimeInterval = 2) {
        // A short tap drops the samples but keeps the double-tap deadline.
        if message != nil { _ = gesture.cancel() }
        endSearch()
        hotKeys.disarmEscape()
        timer?.invalidate()
        if let microphone { _ = release(microphone) }
        sound.end()
        microphone = nil
        destination = nil
        notePlan = nil
        updateIcon()
        if let message { hud.show(message, duration: duration) }
        else { hud.hideNow() }
    }

    /// Hands over the recording at once. The microphone of a headset is closed a moment later, after the sound is back.
    private func release(_ microphone: Microphone, salvage: Bool = false) -> ([Float], Double) {
        guard microphone.bluetooth else { return microphone.stop(salvage: salvage) }
        let recording = microphone.stop(salvage: salvage, closes: false)
        sound.end { microphone.closeAll() }
        return recording
    }

    private func finish(timeUp: Bool = false) {
        if search != nil { lookForTarget() } // A short phrase can end before the next retry.
        endSearch()
        guard let microphone, let destination else { return }
        hotKeys.disarmEscape()
        timer?.invalidate()
        guard microphone.connected else { interrupted(); return }
        let clipboard = PasteBuffer.shared.stamp
        let (samples, rate) = release(microphone)
        let take = Take(samples: samples, rate: rate, mode: recordingMode, settings: recordingSettings, note: notePlan, partial: false)
        let message = progress(take.use, timeUp: timeUp)
        if let notePlan { recognize(take, note: notePlan, message: message) }
        else { recognize(take, into: destination, clipboard: clipboard, message: message) }
    }

    private func progress(_ use: RecordingUse, timeUp: Bool = false) -> String {
        guard let service = controls.service(for: use) else { return timeUp ? L("时间到，正在本机识别…") : L("正在本机识别…") }
        return timeUp ? L("时间到，正在用 %@ 识别…", service.name) : L("正在用 %@ 识别…", service.name)
    }

    /// With the service the user chose. Without one, or if it gives no text, on this Mac.
    /// `then` runs on the queue of the engine.
    private func hear(_ take: Take, then: @escaping (Result<(text: String, incomplete: Bool), Error>) -> Void) {
        let model = controls.model(for: take.use), lang = InputControls.languages[controls.language].1
        let service = controls.service(for: take.use), online = controls.online
        func here() {
            worker.async { [self] in
                let result = Result { (text: try recognizer.transcribe(take.samples, rate: take.rate, language: lang, model: model), incomplete: recognizer.incomplete) }
                guard service != nil || take.again, case .failure(let error) = result, !(error is NoWords) else { then(result); return }
                DispatchQueue.main.async { [self] in kept = take }
                then(.failure(DictationError(L("没有识别出来，可在菜单里重试"))))
            }
        }
        guard let service else { here(); return }
        let changes = online.changes
        OnlineDictation(seconds: Double(take.samples.count) / take.rate, prepare: {
            let audio = try mono16k(take.samples, rate: take.rate)
            guard audible(audio) else { throw NoWords() }
            return audio
        }, key: { online.withKey(service, $0) }, send: { audio, key, done in
            let task = online.client.hear(audio, service, key: key, done: done)
            return { task.cancel() }
        }) { [self] result in
            switch result {
            case .success(let text):
                trouble = nil
                worker.async { then(.success((text: text, incomplete: false))) }
            case .failure(let problem as OnlineProblem):
                trouble = problem.lasts ? Trouble(use: take.use, service: service, problem: problem, changes: changes) : nil
                guard model.available else {
                    kept = take
                    worker.async { then(.failure(DictationError(L("%@，可在菜单里重试", problem.brief(service))))) }
                    return
                }
                hud.show(L("%@，改用本机识别…", problem.brief(service)))
                here()
            case .failure(let error): worker.async { then(.failure(error)) }
            }
        }
    }

    /// The text can only be copied: whatever was in front then may not be there any more.
    @objc private func retry() {
        guard !busy, microphone == nil, var take = kept else { return }
        controls.findModel()
        guard controls.canHear(take.use) else { openSettings(.models); return }
        kept = nil
        take.again = true
        if let note = take.note {
            notePlan = note
            recognize(take, note: note, message: progress(.note))
        } else {
            recognize(take, into: nil, clipboard: PasteBuffer.shared.stamp, message: progress(.dictation))
        }
    }

    /// A note shares the microphone, the engine and the dictionary with dictation, nothing else:
    /// no paste, no clipboard, no polishing, and the last result stays that of the last dictation.
    func recognize(_ take: Take, note plan: NotePlan, message: String) {
        sound.end()
        microphone = nil
        destination = nil
        busy = true
        updateIcon()
        hud.show(message)
        hear(take) { [self] heard in
            let result = heard.map { (text: take.settings.corrections.process($0.text, mode: .writing), incomplete: take.partial || $0.incomplete) }
            DispatchQueue.main.async { [self] in
                notePlan = nil
                busy = false
                updateIcon()
                switch result {
                case .success(let heard): save(heard.text, incomplete: heard.incomplete, folder: plan.folder, started: plan.started)
                case .failure(let error): hud.show(take.partial && kept == nil ? L("录音已中断，这段没有识别，请检查麦克风后重说") : error.localizedDescription, duration: 4)
                }
            }
        }
    }

    func save(_ text: String, incomplete: Bool, folder: URL, started: Date) {
        guard !text.isEmpty else { hud.show(L("没有听清，这次没有文字，请再说一次"), duration: 4); return }
        notes.add(text, incomplete: incomplete, folder: folder, started: started) { [weak self] failure in
            // The next recording may have begun. The menu still shows what was not saved.
            guard let self, self.microphone == nil, !self.busy else { return }
            if failure != nil { self.hud.show(L("没有存上，可在笔记里重试"), duration: 4) }
            else { self.hud.show(incomplete ? L("已记下，内容不完整") : L("已记下"), duration: incomplete ? 3 : 1.2) }
        }
    }

    /// The result of a dictation, for the menu and for correcting it.
    func remember(raw: String, corrected: String, polished: PolishResult, mode: InputMode) {
        beforePolish = corrected
        polishStatus = polished.status
        lastRaw = raw
        last = polished.text
        lastMode = mode
        stale = false
    }

    /// A recording that broke off is copied and never pasted. Without a destination the text is only copied too.
    func recognize(_ take: Take, into destination: Destination?, clipboard: Int, message: String) {
        sound.end()
        self.microphone = nil
        self.destination = nil
        busy = true
        updateIcon()
        hud.show(message)
        let mode = take.mode, settings = take.settings, partial = take.partial
        let engine = polisher
        hear(take) { [self] heard in
            let result = heard.map { heard in
                let raw = heard.text
                let corrected = settings.corrections.process(raw, mode: mode)
                if heard.incomplete {
                    return (raw, corrected, PolishResult(text: corrected, status: .skipped), true)
                }
                if settings.polish.allows(mode), (5...600).contains(corrected.count), PolishEngine.available,
                   PolishPolicy.prompt(corrected, mode: mode) != nil {
                    DispatchQueue.main.async { [self] in hud.show(L("正在本机润色…")) }
                }
                let polished = engine.polish(corrected, mode: mode, settings: settings)
                return (raw, corrected, polished, false)
            }
            DispatchQueue.main.async { [self] in
                switch result {
                case .success(let pair):
                    let (raw, corrected, polished, incomplete) = pair
                    let text = polished.text
                    remember(raw: raw, corrected: corrected, polished: polished, mode: mode)
                    let fallback = polished.status.fallback && polished.status != .unavailable
                    if partial {
                        busy = false
                        updateIcon()
                        if let notice = copyPartial(text, clipboard: clipboard).notice(fallback: fallback) { hud.show(notice.text, duration: notice.duration) }
                        return
                    }
                    // Keep the partial text retrievable, but never paste it as if it were complete.
                    guard !incomplete else {
                        busy = false
                        updateIcon()
                        hud.show(L("识别不完整，未粘贴，请从菜单复制上次结果"), duration: 4)
                        return
                    }
                    guard let destination else {
                        busy = false
                        updateIcon()
                        if let notice = (copyText(text) ? PasteOutcome.copied : .copyFailed).notice(fallback: fallback) { hud.show(notice.text, duration: notice.duration) }
                        return
                    }
                    insertAfterRelease(text, into: destination, clipboard: clipboard,
                                       undisturbed: { [weak self] in self?.undisturbed ?? false }) { [self] outcome in
                        busy = false
                        updateIcon()
                        if let notice = outcome.notice(fallback: fallback, app: destination.bundleID) { hud.show(notice.text, duration: notice.duration) }
                        else { hud.dismiss() }
                        if case .sent = outcome { follow(destination, raw: raw, text: text, mode: mode) }
                    }
                case .failure(let error):
                    stale = true
                    busy = false
                    updateIcon()
                    guard !partial || kept != nil else { unrecognized(); return }
                    hud.show(error.localizedDescription, duration: 4)
                }
            }
        }
    }

    // MARK: Learning from corrections

    /// After a paste into a known field: watch whether the user corrects a misheard term there.
    private func follow(_ target: Destination, raw: String, text: String, mode: InputMode) {
        let value = preferences.value
        guard value.offersEntries, value.corrections.useDictionary, mode != .raw else { return }
        edits.watch(target.focus, text: text) { [weak self] edited in
            guard let self, self.microphone == nil, !self.busy, self.preferences.value.offersEntries else { return }
            let found = Learning.offer(raw: raw, pasted: text, edited: edited, mode: mode,
                                       rules: self.preferences.value.corrections, skipping: self.declined)
            guard found != self.lesson else { return }
            guard let found else { self.lesson = nil; self.hud.dismiss(); return }
            let near = self.lesson == nil ? target : nil
            self.lesson = found
            self.hud.show(CapsuleOffer(heard: found.phrase.heard, written: found.phrase.written, replaced: found.replaced),
                          near: near, duration: 10) { [weak self] in self?.decline(found) }
        }
    }

    /// Not again until Sayfall is started the next time. Kept in memory only.
    private func decline(_ asked: Lesson) {
        guard lesson == asked else { return }
        declined.insert(asked.key)
        lesson = nil
        edits.stop()
    }

    private func answer(_ button: CapsuleOffer.Button) {
        guard let lesson else { hud.dismiss(); return }
        switch button {
        case .close:
            hud.dismiss()
            decline(lesson)
        case .edit:
            hud.dismiss()
            decline(lesson)
            editTerm(lesson.phrase)
        case .add:
            edits.stop()
            guard preferences.value.corrections.learn(lesson) else {
                self.lesson = nil
                hud.show(L("没有加入，词库已有变化"), duration: 3)
                return
            }
            hud.show(CapsuleOffer(heard: lesson.phrase.heard, written: lesson.phrase.written, done: true),
                     near: nil, duration: 4) { [weak self] in if self?.lesson == lesson { self?.lesson = nil } }
        case .undo:
            preferences.value.corrections.phrases.removeAll { $0 == lesson.phrase }
            declined.insert(lesson.key)
            self.lesson = nil
            hud.show(L("已撤销"), duration: 1)
        }
    }

    private func editTerm(_ phrase: Phrase) {
        let rules = Binding(get: { [preferences] in preferences.value.corrections },
                            set: { [preferences] in preferences.value.corrections = $0 })
        let editing = rules.wrappedValue.phrases.contains { $0.id == phrase.id }
        openTermWindow(editing ? L("编辑词条") : L("添加词条"),
                       PhraseEditor(phrase: phrase, rules: rules, onClose: { [weak self] in self?.termWindow?.close() }))
    }

    @objc private func correctLast() {
        openTermWindow(L("改正上次结果"), CorrectionView(raw: lastRaw, pasted: last, mode: lastMode, preferences: preferences,
            copy: { [weak self] in self?.hud.show(copyText($0) ? L("已复制") : L("复制失败"), duration: 1) },
            close: { [weak self] in self?.termWindow?.close() }))
    }

    private func openTermWindow(_ title: String, _ view: some View) {
        termWindow?.close()
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = title
        window.contentView = host
        window.setContentSize(host.fittingSize)
        window.center()
        termWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// What is not in a file lives in memory only. Tries to save it first, then asks.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let recording = notePlan != nil
        guard notes.unsaved || recording || transcribe.active != nil || !transcribe.unsaved.isEmpty || !controls.summaries.unsaved.isEmpty else {
            transcribe.shutdown {}
            return .terminateNow
        }
        notes.settle { [self] in
            transcribe.shutdown { [self] in
                let note = notes.unsaved || recording
                let summary = controls.summaries.unsaved.keys.first
                guard note || summary != nil || !transcribe.unsaved.isEmpty else { sender.reply(toApplicationShouldTerminate: true); return }
                let alert = NSAlert()
                alert.messageText = note ? L("还有笔记没有存上") : L("还有转录的文字没有存上")
                alert.informativeText = L("现在退出，这些内容会丢失。")
                alert.addButton(withTitle: note ? L("返回笔记") : L("返回转录"))
                alert.addButton(withTitle: L("仍然退出")).hasDestructiveAction = true
                NSApp.activate(ignoringOtherApps: true)
                let quit = alert.runModal() == .alertSecondButtonReturn
                sender.reply(toApplicationShouldTerminate: quit)
                guard !quit else { return }
                transcribe.reopen()
                if !note { transcribe.selected = transcribe.unsaved.first ?? summary }
                mainWindow.show(note ? .notes : .transcribe)
            }
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        controls.endInteraction()
        hotKeys.disarmEscape()
        sound.finish()
        _ = microphone?.stop()
        recognizer.stopBackground()
        // Saves that were already on their way are finished. Anything later is not written.
        transcribe.store.queue.sync {}
        worker.sync { recognizer.unload(); polisher.unload() }
    }
}
