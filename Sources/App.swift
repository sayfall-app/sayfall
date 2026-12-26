import SwiftUI
import AppKit
import AVFoundation
import Carbon.HIToolbox

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let defaults = UserDefaults.standard
    private let worker = DispatchQueue(label: "com.sayfall.speech", qos: .userInitiated)
    private let recognizer = Recognizer()
    private let hud = HUD()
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
    private let hotKeys = HotKeys()
    private var gesture = RecordingGesture()
    private let controls = InputControls()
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
    private var keyName: String { hotKeys.current?.name ?? L("菜单栏的听写按钮") }

    private lazy var sound = SoundKeeper(defaults)

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = sound // Takes back what a crash may have left behind.
        L10n.current = L10n.restore(defaults).resolved()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        menu.delegate = self
        updateIcon()
        applyLanguage()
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
        hotKeys.onKey = { [weak self] down, time in self?.keyEvent(down, time: time) }
        hotKeys.onEscape = { [weak self] in self?.cancel() }
        controls.applyKey = { [weak self] key in self?.register(key) ?? false }
        let preferred = DictationKey.saved(defaults)
        if hotKeys.listen() {
            if !register(preferred) {
                for key in DictationKey.presets where key != preferred {
                    if register(key, save: false) { break }
                }
                controls.keyStatus = L("首选快捷键已被占用，当前为 %@", keyName)
            }
        }
        if !defaults.bool(forKey: "welcomed"), !controls.model.available {
            controls.startWelcome()
            openSettings(.models)
        } else if hotKeys.current == nil || !defaults.bool(forKey: "welcomed") || AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            controls.markWelcomed()
            openSettings(hotKeys.current == nil ? .keys : .help)
        } else if !controls.model.available { openSettings(.models)
        } else { hud.show(L("听写已就绪") + "  ·  " + keyName, duration: 2) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controls.refreshAccess()
        openSettings(!controls.model.available ? .models : controls.ready ? controls.page : .help)
        return true
    }

    private func register(_ key: DictationKey, save: Bool = true) -> Bool {
        guard !busy, microphone == nil, hotKeys.bind(key) else {
            controls.keyStatus = L("无法注册此组合，请换一个快捷键。")
            return false
        }
        gesture = RecordingGesture()
        controls.key = key
        controls.keyStatus = ""
        if save {
            defaults.set(["code": key.code, "flags": key.flags], forKey: "dictationKey")
            if let index = DictationKey.presets.firstIndex(of: key) { defaults.set(index, forKey: "shortcut") }
        }
        return true
    }

    private func keyEvent(_ down: Bool, time: TimeInterval) {
        activity.shortcut(down: down)
        if !down {
            performAction(gesture.release(at: time, doubleTap: controls.doubleTap))
            return
        }
        if controls.capturing || controls.testing || busy {
            gesture.suppressUntilRelease(at: time)
            if controls.capturing { controls.endCapture() }
            return
        }
        performAction(gesture.press(at: time, smart: controls.smart, doubleTap: controls.doubleTap))
    }

    private func updateIcon() {
        controls.locked = busy || microphone != nil
        item.button?.image = menuBarIcon(busy ? .busy : microphone == nil ? .idle : .recording)
        item.button?.contentTintColor = microphone == nil ? nil : .systemRed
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
        if !controls.model.available { _ = add(L("⚠︎ 需要下载语音模型…"), #selector(showModels)) }
        if !controls.ready {
            _ = add(controls.microphoneAccess == .authorized ? L("⚠︎ 需要开启辅助功能…") : L("⚠︎ 需要开启麦克风…"), #selector(showHelp))
        }
        if preferences.warning != nil { _ = add(L("⚠︎ 设置存储异常，请检查 input.json"), enabled: false) }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }

        let dictate = add(busy ? L("正在识别…") : microphone == nil ? L("开始听写") : L("停止并识别"), #selector(toggle), enabled: !busy)
        if microphone != nil { _ = add(L("取消本次录音"), #selector(cancel)) }
        _ = add(Self.copyTitle(stale: stale && !last.isEmpty), #selector(copyLast), enabled: idle && !last.isEmpty)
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
        align([(dictate, hotKeys.current?.name ?? ""), (modes, fixed == nil ? L("自动") + " · " + mode.title : mode.title)])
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
        installEditMenu()
    }

    // LSUIElement apps do not get a standard Edit menu automatically.
    private func installEditMenu() {
        let main = NSMenu()
        let edit = NSMenu(title: L("编辑"))
        main.addItem(withTitle: L("编辑"), action: nil, keyEquivalent: "").submenu = edit
        for (label, action, key) in [(L("撤销"), "undo:", "z"), (L("重做"), "redo:", "Z"),
                                     (L("剪切"), "cut:", "x"), (L("复制"), "copy:", "c"),
                                     (L("粘贴"), "paste:", "v"), (L("全选"), "selectAll:", "a")] {
            edit.addItem(withTitle: label, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        NSApp.mainMenu = main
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
        performAction(gesture.menu())
    }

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
        guard controls.model.available else {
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
        let target = Destination()
        activity = InputActivity(holding: gesture.keyDown)
        guard !target.secure else { discard(L("密码框中已停用听写")); return }
        let mode = preferences.value.mode(for: target.bundleID, terminalField: target.terminalField)
        let settings = preferences.value
        let mic = Microphone()
        let escape = hotKeys.armEscape()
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
        sound.begin(controls.otherSound)
        destination = target
        recordingMode = mode
        recordingSettings = settings
        updateIcon()
        let instruction: String
        if case .held = gesture.phase { instruction = L("松开后输入") }
        else { instruction = L("再按 %@ 结束", keyName) }
        let length = TimeInterval(controls.minutes * 60)
        search = TargetSearch(target.focus, at: ProcessInfo.processInfo.systemUptime)
        hud.record(mode: mode, target: target, searching: search != nil, escape: escape,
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
        recognize(samples, rate: rate, into: destination, clipboard: clipboard,
                  message: L("录音中断，正在识别已录下的部分…"), partial: true)
    }

    private func unrecognized() {
        stale = true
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
        recognize(samples, rate: rate, into: destination, clipboard: clipboard,
                  message: timeUp ? L("时间到，正在本机识别…") : L("正在本机识别…"), partial: false)
    }

    /// `partial`: the recording broke off, so the text is copied and never pasted.
    private func recognize(_ samples: [Float], rate: Double, into destination: Destination, clipboard: Int,
                           message: String, partial: Bool) {
        sound.end()
        self.microphone = nil
        self.destination = nil
        busy = true
        updateIcon()
        hud.show(message)
        let selected = controls.model
        let lang = InputControls.languages[controls.language].1
        let mode = recordingMode
        let settings = recordingSettings
        let engine = polisher
        worker.async { [self] in
            let result = Result {
                let raw = try recognizer.transcribe(samples, rate: rate, language: lang, model: selected)
                let corrected = settings.corrections.process(raw, mode: mode)
                if recognizer.incomplete {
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
                    beforePolish = corrected
                    polishStatus = polished.status
                    let text = polished.text
                    lastRaw = raw
                    last = text
                    stale = false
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
                    insertAfterRelease(text, into: destination, clipboard: clipboard,
                                       undisturbed: { [weak self] in self?.undisturbed ?? false }) { [self] outcome in
                        busy = false
                        updateIcon()
                        if let notice = outcome.notice(fallback: fallback, app: destination.bundleID) { hud.show(notice.text, duration: notice.duration) }
                        else { hud.dismiss() }
                    }
                case .failure(let error):
                    stale = true
                    busy = false
                    updateIcon()
                    guard !partial else { unrecognized(); return }
                    hud.show(error.localizedDescription, duration: 4)
                }
            }
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        controls.endInteraction()
        hotKeys.disarmEscape()
        sound.finish()
        _ = microphone?.stop()
        worker.sync { recognizer.unload(); polisher.unload() }
    }
}
