import Carbon.HIToolbox
import SwiftUI
import AVFoundation
import ServiceManagement

final class InputControls: ObservableObject {
    enum Page: Int, CaseIterable {
        case general, keys, audio, transcripts, writing, apps, models, help
        var name: String { [L("通用"), L("快捷键"), L("录音与识别"), L("转录与总结"), L("文字处理"), L("应用模式"), L("模型"), L("权限与帮助")][rawValue] }
        var icon: String {
            ["gearshape", "keyboard", "mic", "waveform", "text.badge.checkmark", "square.grid.2x2", "shippingbox", "checkmark.shield"][rawValue]
        }
    }
    /// Replaced in tests.
    static var store = UserDefaults.standard
    private let defaults = InputControls.store
    let models = ModelStore()
    let trial = ModelTrial()
    let notes = NotesModel(InputControls.store)
    let transcribe = TranscribeModel()
    let online = OnlineSettings(InputControls.store)
    private(set) lazy var summaries = SummaryModel(online, transcribe)
    static var languages: [(String, String)] { [(L("简体中文"), "zh"), (L("自动检测"), "auto"), ("English", "en"),
        ("日本語", "ja"), ("Español", "es"), ("Français", "fr"), ("Português", "pt")] }
    /// Stored as an index, so new languages go to the end. Shown with automatic detection last.
    static let languageOrder = [0, 2, 3, 4, 5, 6, 1]
    /// Qwen is stronger in Chinese and equal in English, Whisper is safer in the other languages.
    static func recommended(_ language: Int) -> SpeechModel { [0, 2].contains(language) ? .qwen : .whisper }
    var recommended: SpeechModel { Self.recommended(language) }
    /// What a new user probably speaks, from the system languages.
    static func spoken(_ preferred: [String] = Locale.preferredLanguages) -> Int {
        let code = preferred.first.flatMap { Locale.Language(identifier: $0).languageCode?.identifier }
        return languages.firstIndex { $0.1 == code } ?? 1
    }
    /// Text on the menu, settings and capsule only. Dictation does not read it.
    @Published var interface = L10n.saved(InputControls.store) {
        didSet {
            guard interface != oldValue else { return }
            L10n.current = interface.resolved()
            // These hold finished sentences in the previous language.
            keyStatus = ""
            noteKeyStatus = ""
            audioStatus = ""
            loginError = ""
            refresh()
            onLanguageChange?()
        }
    }
    var onLanguageChange: (() -> Void)?
    @Published var page: Page = .general {
        didSet { if page != oldValue { endInteraction() } }
    }
    @Published var smart = InputControls.store.bool(forKey: "smartGesture") {
        didSet { defaults.set(smart, forKey: "smartGesture") }
    }
    @Published var doubleTap = InputControls.store.object(forKey: "doubleTap") as? Bool ?? true {
        didSet { defaults.set(doubleTap, forKey: "doubleTap") }
    }
    @Published var uid = InputControls.store.string(forKey: "inputDeviceUID") ?? "" {
        didSet { stopMeter(); defaults.set(uid, forKey: "inputDeviceUID") }
    }
    @Published var devices = [AudioInput]()
    @Published var defaultInputName: String?
    @Published var locked = false
    @Published var key: DictationKey?
    @Published var keyStatus = ""
    /// The longest single recording. Takes effect with the next one.
    static let minuteChoices = 2...5
    @Published var minutes: Int = {
        let saved = InputControls.store.integer(forKey: "recordingMinutes")
        return minuteChoices.contains(saved) ? saved : minuteChoices.lowerBound
    }() {
        didSet { defaults.set(minutes, forKey: "recordingMinutes") }
    }
    @Published var otherSound = OtherSoundChoice(rawValue: InputControls.store.integer(forKey: "otherSound")) ?? .keep {
        didSet { defaults.set(otherSound.rawValue, forKey: "otherSound"); checkSound() }
    }
    @Published private(set) var soundAdjustable = true
    var soundDevices: SoundDevices = SystemSound()
    private func checkSound() {
        let can = OtherSound.adjustable(otherSound, soundDevices)
        if soundAdjustable != can { soundAdjustable = can }
    }
    /// Whisper dropped words in long Chinese speech. For the languages it is recommended for, there is nothing better.
    var suggestsQwen: Bool { service(for: .dictation) == nil && model.usesWhisper && ["zh", "auto", "en"].contains(Self.languages[language].1) }
    @Published var audioStatus = ""
    @Published var loginStatus = SMAppService.mainApp.status
    @Published var loginError = ""
    @Published var noteKey: DictationKey?
    @Published var noteKeyStatus = ""
    /// What the button for a note in the menu and in the window does now. `blocked`: a dictation is under way.
    enum NoteActivity { case idle, recording, busy, blocked }
    @Published var noteActivity = NoteActivity.idle
    /// Which shortcut the next key press replaces.
    @Published private(set) var capturingUse: RecordingUse?
    var capturing: Bool { capturingUse != nil }
    @Published private(set) var testing = false
    @Published private(set) var level = 0.0
    private var localEvent: Any?
    private var meter: Microphone?
    private var tick: Timer?
    var applyKey: ((RecordingUse, DictationKey) -> Bool)?
    /// Only used while notes are on.
    @Published var dockIcon = InputControls.store.object(forKey: "dockIcon") as? Bool ?? true {
        didSet { defaults.set(dockIcon, forKey: "dockIcon"); onDockChange?() }
    }
    /// An open window can always be found again. Otherwise the icon is for people who keep notes.
    var windowOpen = false { didSet { if windowOpen != oldValue { onDockChange?() } } }
    var showsDock: Bool { windowOpen || notes.enabled && dockIcon }
    var onDockChange: (() -> Void)?
    /// Explains notes and turns them on if the user agrees.
    var offerNotes: (() -> Void)?
    private func say(_ text: String, about use: RecordingUse) {
        if use == .note { noteKeyStatus = text } else { keyStatus = text }
    }

    // A missing model falls back to an installed one without changing the saved choice.
    @Published private(set) var model: SpeechModel = {
        let saved = SpeechModel(rawValue: InputControls.store.string(forKey: "model") ?? "") ?? .qwen
        return saved.available ? saved : SpeechModel.all.first { $0.available } ?? saved
    }()
    var onModelChange: (() -> Void)?
    /// What files are transcribed with. The same as for dictation until one of the two is changed.
    @Published private(set) var transcribeModel = SpeechModel.qwen
    private var transcribeChoice = SpeechModel(rawValue: InputControls.store.string(forKey: "transcribeModel") ?? "")
    /// The same for notes.
    @Published private(set) var noteModel = SpeechModel.qwen
    private var noteChoice = SpeechModel(rawValue: InputControls.store.string(forKey: "noteModel") ?? "")
    func model(for use: RecordingUse) -> SpeechModel { use == .note ? noteModel : model }
    /// nil: on this Mac.
    func service(for use: RecordingUse) -> OnlineService? { online.service(use.hearing) }
    func canHear(_ use: RecordingUse) -> Bool { service(for: use) != nil || model(for: use).available }
    func choose(_ service: OnlineService?, for use: RecordingUse) {
        guard !locked else { return }
        online.listen(service, for: use.hearing)
        // Until it is needed again, the model on this Mac takes no memory.
        if service != nil { onModelChange?() }
    }
    @Published var language: Int = {
        let store = InputControls.store
        // Before 1.7 only Chinese was preset. Those users keep it.
        if store.object(forKey: "language") == nil, !store.bool(forKey: "welcomed") { return spoken() }
        let saved = store.integer(forKey: "language")
        return languages.indices.contains(saved) ? saved : 0
    }() {
        didSet { defaults.set(language, forKey: "language") }
    }
    @Published private(set) var microphoneAccess = AVCaptureDevice.authorizationStatus(for: .audio)
    @Published private(set) var trusted = AXIsProcessTrusted()
    var ready: Bool { microphoneAccess == .authorized && trusted }

    /// First launch without any recognition model.
    @Published private(set) var welcome = false
    var onWelcomeEnd: (() -> Void)?

    init() {
        models.onReady = { [weak self] in self?.modelReady($0) }
        models.onRemove = { [weak self] _ in
            self?.onModelChange?()
            self?.findModel()
        }
        settle()
    }
    func startWelcome() { welcome = true }
    func endWelcome() {
        // Someone who brought a model wants that one.
        if model.file != nil || !model.available, recommended.available { choose(recommended) }
        welcome = false
        markWelcomed()
        onWelcomeEnd?()
    }
    func markWelcomed() {
        defaults.set(language, forKey: "language")
        defaults.set(true, forKey: "welcomed")
    }
    private func modelReady(_ file: ModelFile) {
        guard let ready = SpeechModel.builtIn.first(where: { $0.file == file }) else { return }
        if welcome ? ready == recommended && (model.file != nil || !model.available) : !model.available { choose(ready) }
        findModel()
    }
    /// Leave a model that is gone for one that is there. The saved choice stays.
    func findModel() {
        defer { settle() }
        guard !locked, !model.available, let next = replacement(for: model) else { return }
        model = next
        onModelChange?()
    }

    /// A missing model falls back here too, without changing the saved choice.
    private func settle() {
        func found(_ choice: SpeechModel?) -> SpeechModel {
            let wanted = choice ?? model
            return wanted.available ? wanted : model.available ? model : SpeechModel.all.first(where: \.available) ?? wanted
        }
        let (files, notes) = (found(transcribeChoice), found(noteChoice))
        if transcribeModel != files { transcribeModel = files }
        if noteModel != notes { noteModel = notes }
    }
    func chooseNote(_ next: SpeechModel) {
        guard !locked, next.available else { return }
        noteChoice = next
        defaults.set(next.rawValue, forKey: "noteModel")
        settle()
    }
    func chooseTranscribe(_ next: SpeechModel) {
        guard next.available else { return }
        transcribeChoice = next
        defaults.set(next.rawValue, forKey: "transcribeModel")
        settle()
    }

    /// What takes over when a model is gone. The recommended one first.
    func replacement(for gone: SpeechModel) -> SpeechModel? {
        ([recommended] + SpeechModel.all).first { $0 != gone && $0.available }
    }
    /// The user removed a model on purpose, so unlike above the saved choice moves on too.
    func remove(_ own: OwnModel) {
        guard !locked else { return }
        let used = model == .own(own), next = replacement(for: .own(own))
        if used, let next { choose(next) }
        models.remove(own)
        if used, next == nil {
            model = recommended
            defaults.set(model.rawValue, forKey: "model")
            onModelChange?()
        }
        if transcribeChoice == .own(own) {
            transcribeChoice = nil
            defaults.removeObject(forKey: "transcribeModel")
        }
        if noteChoice == .own(own) {
            noteChoice = nil
            defaults.removeObject(forKey: "noteModel")
        }
        settle()
    }

    func choose(_ next: SpeechModel) {
        guard !locked, next.available, next != model else { return }
        // Files and notes stay with the model they had. Only dictation changes.
        if transcribeChoice == nil, !welcome, model.available { chooseTranscribe(model) }
        if noteChoice == nil, !welcome, model.available { chooseNote(model) }
        model = next
        defaults.set(next.rawValue, forKey: "model")
        settle()
        onModelChange?()
    }

    func refreshAccess() {
        let access = AVCaptureDevice.authorizationStatus(for: .audio)
        if access != microphoneAccess { microphoneAccess = access }
        let trust = AXIsProcessTrusted()
        if trust != trusted { trusted = trust }
    }

    func refresh() {
        refreshAccess()
        models.refresh()
        findModel()
        checkSound()
        let list = AudioInput.devices()
        if devices != list { devices = list }
        let defaultID = AudioInput.current("")
        let name = list.first { $0.device == defaultID }?.displayName
        if name != defaultInputName { defaultInputName = name }
        let current = SMAppService.mainApp.status
        if loginStatus != current { loginStatus = current }
    }

    func setLogin(_ enabled: Bool) {
        loginError = ""
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = L("无法更改登录项，请检查应用安装位置与系统设置。") + "\n" + error.localizedDescription
        }
        loginStatus = SMAppService.mainApp.status
    }

    func capture(_ use: RecordingUse = .dictation) {
        guard !locked, !capturing, !testing else { return }
        say("", about: use)
        capturingUse = use
        localEvent = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.capturing else { return event }
            if event.keyCode == kVK_Escape { self.endCapture(); return nil }
            guard !event.isARepeat else { return nil }
            let next = DictationKey.from(event)
            guard next.valid else {
                self.say(L("请选择包含 ⌃、⌥ 或 ⌘ 的组合，保留 Esc 和 ⌘V。"), about: use)
                return nil
            }
            self.endCapture()
            _ = self.applyKey?(use, next)
            return nil
        }
    }

    func endCapture() {
        if let localEvent { NSEvent.removeMonitor(localEvent) }
        localEvent = nil
        if let use = capturingUse { say("", about: use) }
        capturingUse = nil
    }

    func test() {
        guard !locked, !testing, !capturing else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            audioStatus = L("请先在“权限与帮助”中开启麦克风。")
            return
        }
        let mic = Microphone()
        do {
            try mic.start(uid: uid, meterOnly: true) { [weak self, weak mic] in
                guard let self, let mic, self.meter === mic else { return }
                self.stopMeter()
                self.refresh()
                self.audioStatus = L("输入设备已断开或更改，请重新选择。")
            }
        } catch { audioStatus = error.localizedDescription; return }
        audioStatus = ""
        meter = mic
        testing = true
        let timer = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in
            guard let self, let meter = self.meter else { return }
            let db = 20 * log10(max(0.00001, Double(meter.readPeak())))
            self.level = max(self.level * 0.7, min(1, (db + 60) / 60))
        }
        tick = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stopMeter() {
        tick?.invalidate()
        tick = nil
        _ = meter?.stop()
        meter = nil
        level = 0
        testing = false
        audioStatus = ""
    }
    func endInteraction() {
        if capturing { endCapture() }
        if testing { stopMeter() }
    }
}

struct SettingsShell: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var preferences: InputPreferences
    @ObservedObject private var models: ModelStore
    @ObservedObject private var trial: ModelTrial
    @ObservedObject private var notes: NotesModel
    let preview: PreviewHandler

    init(controls: InputControls, preferences: InputPreferences, preview: @escaping PreviewHandler) {
        self.controls = controls
        self.preferences = preferences
        self.models = controls.models
        self.trial = controls.trial
        self.notes = controls.notes
        self.preview = preview
    }

    var body: some View {
        Group {
            if controls.welcome { WelcomePane(controls: controls, models: models) } else { settings }
        }
        .id(controls.interface)
        .frame(width: 780, height: 560)
        .sheet(isPresented: Binding(get: { trial.phase != .idle }, set: { if !$0 { trial.cancel() } })) {
            TrialPanel(controls: controls, trial: trial)
        }
        .onDisappear { controls.endInteraction() }
    }

    private var settings: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(InputControls.Page.allCases, id: \.rawValue, content: tab)
                Spacer()
            }
            .padding(10).frame(width: 212).background(Color.primary.opacity(0.045))
            Divider()
            Group {
                switch controls.page {
                case .general: Form { general }.formStyle(.grouped)
                case .keys: Form { keys }.formStyle(.grouped)
                case .audio: Form { audio }.formStyle(.grouped)
                case .writing: WritingSettings(preferences: preferences, polishReady: models.state(.polish) == .ready,
                                                      openModels: { controls.page = .models }, runPreview: preview)
                case .models: ModelsPane(controls: controls, models: models, online: controls.online, polishes: preferences.value.polish.enabled)
                case .transcripts: TranscriptsPane(controls: controls, models: models, online: controls.online)
                case .apps: ApplicationPane(config: $preferences.value).padding(20)
                case .help: Form { help }.formStyle(.grouped)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func tab(_ page: InputControls.Page) -> some View {
        let selected = page == controls.page
        let missing = page == .models && !SpeechModel.all.contains(where: \.available) && !controls.canHear(.dictation)
        let attention = missing || page == .help && !controls.ready
        return Button { controls.page = page } label: {
            HStack(spacing: 8) {
                Image(systemName: page.icon).frame(width: 20)
                Text(page.name).lineLimit(1)
                Spacer(minLength: 0)
                if attention { Circle().fill(.orange).frame(width: 8, height: 8) }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 9).frame(height: 32)
            .background(selected ? selectedSetting : .clear,
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(page.name + (attention ? ", " + (missing ? L("需要下载语音模型") : L("需要开启权限")) : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var general: some View {
        Section {
            Picker(L("界面语言"), selection: $controls.interface) {
                Text(L("跟随系统")).tag(AppLanguage.system)
                Divider()
                ForEach(AppLanguage.available, id: \.rawValue) { Text($0.ownName).tag($0) }
            }.disabled(controls.locked)
            Text(L("只改变菜单、设置和浮窗的文字，不影响听写。")).foregroundStyle(.secondary)
        }
        Section(L("启动")) {
            Toggle(L("登录时启动 Sayfall"), isOn: Binding(get: {
                controls.loginStatus == .enabled || controls.loginStatus == .requiresApproval
            }, set: controls.setLogin))
            Text(L("登录后在菜单栏待机，仅在开始听写或测试麦克风时采集音频。")).foregroundStyle(.secondary)
            if controls.loginStatus == .requiresApproval {
                Text(L("等待系统批准，请在“登录项”中允许 Sayfall。")).foregroundStyle(.orange)
            }
            if !controls.loginError.isEmpty { Text(controls.loginError).foregroundStyle(.orange) }
            Button(L("打开系统登录项设置…")) { SMAppService.openSystemSettingsLoginItems() }
        }
        Section(L("笔记")) {
            Toggle(L("使用笔记"), isOn: Binding(get: { notes.enabled }, set: { on in
                if on { controls.offerNotes?() } else { notes.disable() }
            }))
            if notes.enabled, let folder = notes.folder {
                LabeledContent(L("保存位置")) {
                    Text(NotesModel.shown(folder)).lineLimit(1).truncationMode(.middle).help(folder.path)
                    Button(L("更改…")) { changeNotesFolder(notes) }
                }
                Toggle(L("在程序坞中显示图标"), isOn: $controls.dockIcon)
                Text(L("点图标打开 Sayfall。关掉这项后，只在窗口开着时显示图标。")).foregroundStyle(.secondary)
                Text(L("停用笔记不会删除已有的文档。")).foregroundStyle(.secondary)
            } else {
                Text(L("说完存进当天的文档，不粘贴到其他应用。")).foregroundStyle(.secondary)
            }
        }.disabled(controls.locked)
        Section(L("本地处理")) {
            Text(controls.service(for: .dictation).map { L("听写的录音发给 %@ 识别，润色在这台 Mac 上运行。录音不写入磁盘。", $0.name) } ?? L("听写的识别和润色均在这台 Mac 上运行。录音不写入磁盘。"))
            Text(L("自动粘贴会临时使用剪贴板。请在发送或执行命令前核对文字。")).foregroundStyle(.secondary)
        }
    }

    private func shortcut(_ title: String, _ use: RecordingUse, _ key: DictationKey?, _ preset: DictationKey) -> some View {
        let recording = controls.capturingUse == use
        return LabeledContent(title) {
            Text(recording ? L("请按组合键…") : key?.name ?? L("未注册")).font(.headline)
            Button(recording ? L("取消录制") : L("重新录制")) {
                if recording { controls.endCapture() } else { controls.capture(use) }
            }.disabled(controls.capturing && !recording)
            Button(L("恢复默认")) { _ = controls.applyKey?(use, preset) }.disabled(controls.capturing)
        }
    }

    @ViewBuilder private var keys: some View {
        Section(L("全局快捷键")) {
            shortcut(L("听写快捷键"), .dictation, controls.key, DictationKey.presets[0])
            if !controls.keyStatus.isEmpty { Text(controls.keyStatus).foregroundStyle(.orange) }
            if notes.enabled {
                shortcut(L("笔记快捷键"), .note, controls.noteKey, DictationKey.note)
                if !controls.noteKeyStatus.isEmpty { Text(controls.noteKeyStatus).foregroundStyle(.orange) }
            }
            Text(controls.capturing ? L("按 Esc 放弃。建议使用两个修饰键加字母或空格。") : L("录音期间按 Esc 取消，不会提交本次内容。"))
                .foregroundStyle(.secondary)
        }.disabled(controls.locked)
        Section(L("录音方式")) {
            Picker(L("触发方式"), selection: $controls.smart) {
                Text(L("经典模式")).tag(false)
                Text(L("智能模式")).tag(true)
            }.pickerStyle(.segmented)
            if controls.smart {
                Text(L("按住说话，松开后识别。轻点一次不会输入文字。"))
                Toggle(L("双击进入持续录音"), isOn: $controls.doubleTap)
                if controls.doubleTap { Text(L("快速按两次，松手后继续录音。再按一次结束。")).foregroundStyle(.secondary) }
            } else {
                Text(L("按一次开始录音，再按一次停止并识别。"))
            }
        }.disabled(controls.locked || controls.capturing)
        if controls.locked { Text(L("听写结束后可以更改快捷键。")) }
    }

    @ViewBuilder private var audio: some View {
        Section(L("麦克风")) {
            Picker(L("输入设备"), selection: $controls.uid) {
                Text(L("跟随系统默认")).tag("")
                ForEach(controls.devices) { device in Text(device.displayName).tag(device.id) }
                if !controls.uid.isEmpty && !controls.devices.contains(where: { $0.id == controls.uid }) {
                    Text(L("已选设备未连接")).tag(controls.uid)
                }
            }
            if controls.uid.isEmpty, let name = controls.defaultInputName {
                Text(L("当前系统输入") + " · " + name).foregroundStyle(.secondary)
            }
            Text(L("只影响 Sayfall，不更改其他应用的音频设置。")).foregroundStyle(.secondary)
        }.disabled(controls.locked)
        Section(L("测试输入")) {
            HStack {
                Text(L("输入电平"))
                ProgressView(value: controls.level).tint(.blue)
                Button(controls.testing ? L("停止测试") : L("测试麦克风")) {
                    if controls.testing { controls.stopMeter() } else { controls.test() }
                }.disabled(controls.locked)
            }
            Text(L("测试期间仅显示电平，不识别、不粘贴。离开此页或关闭窗口即停止。")).foregroundStyle(.secondary)
            if !controls.audioStatus.isEmpty { Text(controls.audioStatus).foregroundStyle(.orange) }
            if controls.microphoneAccess != .authorized { Button(L("前往“权限与帮助”")) { controls.page = .help } }
        }
        Section(L("录音")) {
            Picker(L("单次最长录音"), selection: $controls.minutes) {
                ForEach(InputControls.minuteChoices, id: \.self) { Text(L("%@ 分钟", String($0))).tag($0) }
            }
            Text(L("最后 30 秒显示剩余时间，到时自动停止并识别。")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if controls.minutes > 3 {
                Text(controls.suggestsQwen
                     ? L("录音越长，等待越久。5 分钟的录音可能要等十几秒，超过 600 字时不做智能润色。长录音建议使用 Qwen3-ASR。")
                     : L("录音越长，等待越久。5 分钟的录音可能要等十几秒，超过 600 字时不做智能润色。"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Picker(L("录音时其他声音"), selection: $controls.otherSound) {
                Text(L("不改变")).tag(OtherSoundChoice.keep)
                Text(L("降低")).tag(OtherSoundChoice.lower)
                Text(L("静音")).tag(OtherSoundChoice.mute)
            }
            if !controls.soundAdjustable {
                Text(L("当前输出设备不能由系统调节音量，这项设置暂时不起作用。"))
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else if controls.otherSound != .keep {
                Text(controls.otherSound == .lower
                     ? L("录音时把系统音量降到原来的五分之一，结束后恢复。通话和会议的声音也会变小。")
                     : L("录音时关闭系统声音，结束后恢复。通话和会议的声音也会听不到。"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.disabled(controls.locked)
        ListeningSections(controls: controls, models: models, online: controls.online, notes: notes)
    }

    /// The build number tells versions apart that were never published.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String else { return L("版本 %@", L("开发版")) }
        guard let build = info?["CFBundleVersion"] as? String else { return L("版本 %@", version) }
        return L("版本 %@（%@）", version, build)
    }

    @ViewBuilder private var help: some View {
        Section {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sayfall").font(.title2.bold())
                    Text(L("本地语音输入") + "  ·  " + Self.version)
                        .foregroundStyle(.secondary)
                }
            }
        }
        Section(L("权限")) {
            permission(L("麦克风"), L("用于听写和麦克风测试。"), controls.microphoneAccess == .authorized) {
                requestMicrophone()
            }
            permission(L("辅助功能"), L("用于自动粘贴。未开启时请手动按 ⌘V。"), controls.trusted) {
                requestAccessibility()
            }
            if !controls.trusted {
                Text(L("更新后仍显示未开启时，请在系统设置的列表中移除 Sayfall，再用“+”重新添加。"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            LabeledContent(L("列表里没有 Sayfall？")) {
                Button(L("在访达中显示")) { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
            }
        }
        Section(L("怎么用")) {
            let key = controls.key?.name ?? L("菜单栏的听写按钮")
            Text(controls.smart && controls.key != nil ? L("点进输入框，按住 %@ 说话，松开后输入。", key)
                                                       : L("点进输入框，按 %@ 开始说话，再按一次填入文字。", key))
                .fixedSize(horizontal: false, vertical: true)
            Text(L("不会自动按回车。浮窗可以拖动，双击恢复自动位置。")).foregroundStyle(.secondary)
        }
    }

    private func permission(_ name: String, _ detail: String, _ enabled: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
            Spacer()
            if enabled { Label(L("已开启"), systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            else { Button(L("开启…"), action: action).buttonStyle(.borderedProminent).accessibilityLabel(L("开启%@", name)) }
        }
    }
}

func requestMicrophone() {
    if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
    } else { openPrivacySettings("Microphone") }
}

func requestAccessibility() {
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    openPrivacySettings("Accessibility")
}

private func openPrivacySettings(_ service: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + service) {
        NSWorkspace.shared.open(url)
    }
}
