import SwiftUI

/// Which model does a job. Lists only those that can be used now.
struct SpeechMenu: View {
    @ObservedObject var models: ModelStore
    let model: SpeechModel
    let choose: (SpeechModel) -> Void
    let manage: () -> Void
    /// The services with a key, and the one in use.
    var services: [OnlineService] = []
    var service: OnlineService?
    var ask: (OnlineService) -> Void = { _ in }
    /// Behind a question mark.
    var note: String?
    @State private var explains = false
    var body: some View {
        let name = service?.speechTitle ?? (model.available ? model.title : L("%@（未找到）", model.title))
        LabeledContent {
            Menu(name) {
                if services.isEmpty { local } else {
                    Section(L("本机")) { local }
                    Section(L("第三方")) { ForEach(services) { one in modelChoice(one.speechTitle, one == service) { ask(one) } } }
                }
                Divider()
                Button(L("管理模型…"), action: manage)
            }.fixedSize().accessibilityLabel(L("识别模型") + ", " + name)
        } label: {
            HStack(spacing: 6) {
                Text(L("识别模型"))
                if let note {
                    Button { explains = true } label: { Image(systemName: "questionmark.circle") }
                        .buttonStyle(.borderless).help(L("保存什么？")).accessibilityLabel(L("保存什么？"))
                        .popover(isPresented: $explains) { Text(note).frame(width: 300, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(16) }
                }
            }
        }
    }
    private var local: some View {
        ForEach((SpeechModel.builtIn + models.added.map(SpeechModel.own)).filter(\.available), id: \.rawValue) { one in modelChoice(one.title, service == nil && one == model) { choose(one) } }
    }
}
/// A menu of toggles shows the check mark of the system.
func modelChoice(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
    Toggle(title, isOn: Binding(get: { on }, set: { _ in action() }))
}

/// What dictation and notes are recognized with, each by itself.
struct ListeningSections: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var models: ModelStore
    @ObservedObject var online: OnlineSettings
    @ObservedObject var notes: NotesModel
    struct Question { let use: RecordingUse; let service: OnlineService }
    /// Before the first recording goes to it.
    @State var asking: Question?

    var body: some View {
        Section(L("听写")) {
            menu(.dictation, choose: controls.choose)
            language(.dictation)
        }.disabled(controls.locked)
        .alert(asking.map { $0.use == .note ? L("用 %@ 识别笔记？", $0.service.name) : L("用 %@ 识别听写？", $0.service.name) } ?? "",
               isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { question in
            Button(L("使用 %@", question.service.name)) { controls.choose(question.service, for: question.use) }.keyboardShortcut(.defaultAction)
            Button(L("取消"), role: .cancel) {}
        } message: { question in
            Text((question.use == .note ? L("以后每条笔记的录音都会发给 %@，按时长收费。", question.service.name) : L("以后每次听写的录音都会发给 %@，按时长收费。", question.service.name))
                 + sentenceGap + L("连不上时改用本机识别。"))
        }
        if notes.enabled {
            Section(L("笔记")) {
                menu(.note, choose: controls.chooseNote)
                // One language for both, so it is shown once.
                if !chooses(.dictation), chooses(.note) { language(.note) }
            }.disabled(controls.locked)
        }
    }
    private func menu(_ use: RecordingUse, choose: @escaping (SpeechModel) -> Void) -> some View {
        SpeechMenu(models: models, model: controls.model(for: use), choose: { controls.choose(nil, for: use); choose($0) }, manage: { controls.page = .models },
                   services: OnlineService.allCases.filter(online.ready.contains), service: online.service(use.hearing), ask: { service in
            if online.explained(service, for: use.hearing) { controls.choose(service, for: use) } else { asking = Question(use: use, service: service) }
        })
    }
    private func chooses(_ use: RecordingUse) -> Bool { online.service(use.hearing) == nil && controls.model(for: use).usesWhisper }
    @ViewBuilder private func language(_ use: RecordingUse) -> some View {
        if chooses(use) {
            Picker(L("识别语言"), selection: $controls.language) {
                ForEach(InputControls.languageOrder, id: \.self) { Text(InputControls.languages[$0].0).tag($0) }
            }
        } else {
            LabeledContent(L("识别语言"), value: L("自动检测"))
            if online.service(use.hearing) == nil {
                Text(L("中文统一输出为简体，其他语言保持原样。使用 Whisper 时可以指定语言。"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
extension RecordingUse { var hearing: Hearing { self == .note ? .note : .dictation } }

/// Between the items of a list in the interface.
private var listGap: String { [.hans, .hant, .ja].contains(L10n.current) ? "、" : ", " }
/// What a model works for, on the page with the models.
func usedFor(_ jobs: [String]) -> String { jobs.isEmpty ? L("没有使用") : L("%@在用", jobs.joined(separator: listGap)) }

/// What files are transcribed with, and what writes their summaries.
struct TranscriptsPane: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var models: ModelStore
    @ObservedObject var online: OnlineSettings
    @State private var naming: OnlineService?
    /// Before the first file goes to it.
    @State var asking: OnlineService?

    var body: some View {
        Form {
            Section(L("音频转录")) {
                SpeechMenu(models: models, model: controls.transcribeModel, choose: { online.listen(nil); controls.chooseTranscribe($0) }, manage: manage,
                           services: OnlineService.allCases.filter(online.ready.contains), service: online.listener, ask: { if online.explained($0) { online.listen($0) } else { asking = $0 } },
                           note: online.listener.map { L("音频会分段上传到 %@ 转录，不改动原文件。文字会留在列表里，直到你删除。应用不复制音频，只记住它的位置。系统备份里可能还有已删除的文字。", $0.name) } ?? L("在这台 Mac 上转录，音频不上传，也不改动原文件。文字会留在列表里，直到你删除。不复制音频，只记住它的位置。系统备份里可能还有已删除的文字。"))
            }
            Section(L("AI 总结")) {
                LabeledContent(L("总结模型")) {
                    Menu(online.writer?.fullTitle ?? L("不使用")) {
                        ForEach(OnlineService.allCases.filter(online.ready.contains)) { service in
                            choices(service)
                            Divider()
                        }
                        modelChoice(L("不使用"), online.writer == nil) { online.choose(nil) }
                        Divider()
                        Button(L("管理模型…"), action: manage)
                    }.fixedSize().accessibilityLabel(L("总结模型") + ", " + (online.writer?.fullTitle ?? L("不使用")))
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $naming) { NameSheet(online: online, service: $0) }
        .alert(L("用 %@ 转录音频？", asking?.name ?? ""), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { service in
            Button(L("使用 %@", service.name)) { online.listen(service) }.keyboardShortcut(.defaultAction)
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("以后新加的音频会分段上传到 %@，按时长收费。", $0.name) + sentenceGap + L("录音里可能有别人的话，请先确认可以分享。")) }
    }
    private func manage() { controls.page = .models }
    @ViewBuilder private func choices(_ service: OnlineService) -> some View {
        ForEach(service.models, id: \.self) { one in
            let model = OnlineModel(service, one)
            modelChoice(model.fullTitle, online.writer == model) { online.choose(model) }
        }
        if let own = online.writer, own.service == service, !own.known { modelChoice(own.fullTitle, true) {} }
        Button(service.name + " · " + L("其他模型…")) { naming = service }
    }
}

/// A service of others and its key, on the page with the models.
struct ServiceRow: View {
    @ObservedObject var online: OnlineSettings
    let service: OnlineService
    @State private var editing = false
    @State private var testing = false
    @State private var removing = false
    @State private var failed = false
    let keepsNotes: Bool
    private var hearing: [String] {
        (online.services[.dictation] == service ? [L("听写")] : []) + (keepsNotes && online.services[.note] == service ? [L("笔记")] : [])
            + (online.services[.files] == service ? [L("音频转录")] : [])
    }

    var body: some View {
        let ready = online.ready.contains(service), trial = online.trials[service], hears = hearing
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(service.name)
                Group {
                    switch trial {
                    case .running?: Text(L("正在测试…")).foregroundStyle(.secondary)
                    case .fine?: Text(L("连接正常")).foregroundStyle(.green)
                    case .failed(let problem)?: Text(problem.says(service)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    case nil: Text(ready ? L("密钥已保存") : L("还没有密钥")).foregroundStyle(.secondary)
                    }
                }.font(.callout)
            }
            Spacer(minLength: 8)
            if ready {
                Text(usedFor(hears + (online.writer?.service == service ? [L("AI 总结")] : []))).font(.callout).foregroundStyle(.secondary)
                Menu {
                    Button(L("测试连接…")) { testing = true }.disabled(trial == .running)
                    Button(L("更换密钥…")) { editing = true }
                    Divider()
                    Button(L("移除密钥…")) { removing = true }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("更多操作"))
            } else { Button(L("设置…")) { editing = true } }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(service.name)
        .sheet(isPresented: $editing) { KeySheet(online: online, service: service) }
        .alert(L("测试 %@ 的连接？", service.name), isPresented: $testing) {
            Button(L("测试")) { online.test(service) }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("会向 %@ 发送一句固定的话，可能收取很少的费用。不发送你的任何内容。", service.host)) }
        .alert(L("移除 %@ 的密钥？", service.name), isPresented: $removing) {
            Button(L("移除"), role: .destructive) { failed = !online.remove(service) }
            Button(L("取消"), role: .cancel) {}
        } message: { Text((hearing.isEmpty ? "" : L("%@会改用本机模型。", hearing.joined(separator: listGap)) + sentenceGap) + (online.summary?.service == service ? L("AI 总结会改为不使用。已有的总结不会删除。") : L("已有的总结不会删除。"))) }
        .alert(L("没有移除，请再试一次。"), isPresented: $failed) { Button(L("好")) {} }
    }
}

/// Between two sentences of the interface.
var sentenceGap: String { [.hans, .hant, .ja].contains(L10n.current) ? "" : " " }
/// What the service does with the text, as far as it says.
func onlineNote(_ service: OnlineService) -> String {
    service == .openai ? L("OpenAI 写明接口内容默认不用于训练，最多保留 30 天。") : L("DeepSeek 的数据存在中国境内，没有说明接口内容是否用于训练。")
}

struct KeySheet: View {
    @ObservedObject var online: OnlineSettings
    let service: OnlineService
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var failed = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("设置 %@", service.name)).font(.headline)
            HStack {
                Text(L("API 密钥"))
                SecureField(L("粘贴密钥"), text: $key).textFieldStyle(.roundedBorder).focused($typing)
            }
            if failed { Text(L("没有存上。请检查密钥是否完整，再试一次。")).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            Text(L("密钥存在这台 Mac 的文件里，没有加密。保存不会发送任何内容，费用由你的 %@ 账号承担。", service.name) + sentenceGap + onlineNote(service) + sentenceGap + L("录音里可能有别人的话，请先确认可以分享。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Link(L("创建密钥"), destination: service.keysPage)
                Link(L("怎样处理数据"), destination: service.dataPage)
                if let page = service.regionsPage { Link(L("支持的地区"), destination: page) }
            }.font(.callout)
            HStack {
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存")) { if online.save(key, service) { key = ""; dismiss() } else { failed = true } }
                    .buttonStyle(.borderedProminent).tint(blue).keyboardShortcut(.defaultAction).disabled(OnlineSettings.clean(key) == nil)
            }
        }
        .padding(20).frame(width: 440).onAppear { typing = true }
    }
}

private struct NameSheet: View {
    @ObservedObject var online: OnlineSettings
    let service: OnlineService
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var typing: Bool

    var body: some View {
        let clean = OnlineModel.clean(name)
        VStack(alignment: .leading, spacing: 12) {
            Text(L("%@ 的其他模型", service.name)).font(.headline)
            TextField(L("模型名称"), text: $name).textFieldStyle(.roundedBorder).focused($typing)
            Text(L("按服务商文档里的名称填写。")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("使用")) { if let clean { online.choose(OnlineModel(service, clean)); dismiss() } }
                    .buttonStyle(.borderedProminent).tint(blue).keyboardShortcut(.defaultAction).disabled(clean == nil)
            }
        }
        .padding(20).frame(width: 400).onAppear { typing = true }
    }
}
