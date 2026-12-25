import SwiftUI
import AVFoundation

let accentBlue = Color(red: 0.09, green: 0.32, blue: 0.82)

func fileSize(_ bytes: Int64) -> String {
    bytes >= 1_000_000_000 ? L("%.2f GB", Double(bytes) / 1e9) : L("%@ MB", String(bytes / 1_000_000))
}

private struct Ready: View {
    let text: String
    var body: some View { Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
}
private struct Problem: View {
    let problem: ModelProblem
    var body: some View {
        Label(problem.text, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }
}
private func note(_ text: String) -> some View {
    Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
}

private extension ModelFile {
    var purpose: String {
        switch self {
        case .qwen: return L("适合中文和英语，速度快。")
        case .whisper: return L("适合日语、西班牙语、法语、葡萄牙语等语言。")
        case .polish: return L("整理中文语句和标点。不下载也能听写。")
        }
    }
    /// The user picks a file they already have. It is checked and copied.
    func choose(_ models: ModelStore) {
        let panel = NSOpenPanel()
        panel.message = L("选择已下载的 %@", name)
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        models.adopt(self, from: url)
    }
}

extension InputControls {
    /// Any speech model file. One of the two the app offers takes its usual place, everything else is tried first.
    func pickModel() {
        let panel = NSOpenPanel()
        panel.message = L("选择语音模型文件")
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        take(url)
    }
    func take(_ url: URL) {
        let size = ModelDownload.length(url.resolvingSymlinksInPath())
        if let known = SpeechModel.builtIn.compactMap(\.file).first(where: { $0.size == size && $0.name == url.lastPathComponent }),
           known.installed == nil, !models.state(known).busy { models.adopt(known, from: url); return }
        trial.start(url, language: Self.languages[language].1)
    }
}

/// From the chosen file to the result, in one sheet.
struct TrialPanel: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var trial: ModelTrial
    static let supported = URL(string: "https://github.com/handy-computer/transcribe.cpp")!

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch trial.phase {
            case .idle: EmptyView()
            case .running(let url):
                head("waveform", .secondary, L("正在试用这个模型"), L("用一句系统语音试着识别，全程在这台 Mac 上进行。"))
                row(url)
                wait(L("正在载入模型，大文件可能需要半分钟。"))
                buttons { cancel }
            case .copying(let url):
                head("doc.on.doc", .secondary, L("正在复制…"), L("原文件不动。"))
                row(url)
                wait(L("在另一个磁盘上的大文件需要更久。"))
            case .passed(let url, let result):
                if result.close { head("checkmark.circle.fill", .green, L("可以使用"), L("它听懂了测试语音。")) }
                else { head("exclamationmark.triangle.fill", .orange, L("识别结果和原话差别较大"), L("它可能不适合你说的语言。你仍然可以添加。")) }
                Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 8) {
                    pair(L("文件"), url.deletingPathExtension().lastPathComponent)
                    pair(L("原话"), result.said)
                    pair(L("识别结果"), result.heard)
                    pair(L("用时"), L("%.1f 秒", result.seconds))
                }
                note(L("文件会复制到应用数据文件夹，原文件不动。Sayfall 无法确认文件来源，请只添加你信任的模型。")).font(.callout)
                buttons {
                    cancel
                    Button(L("只添加")) { trial.add { _ in controls.models.refresh() } }
                    Button(L("添加并使用")) { trial.add { controls.models.refresh(); controls.choose(.own($0)) } }
                        .buttonStyle(.borderedProminent).tint(accentBlue).keyboardShortcut(.defaultAction).disabled(controls.locked)
                }
            case .failed(let url, let problem):
                head("exclamationmark.triangle.fill", .orange, L("没有添加这个文件"), problem.text)
                row(url)
                if problem.needsConversion { note(L("请找同一个模型的转换版，文件名通常以 .gguf 结尾。Whisper 用 ggml 开头的 .bin 文件。")) }
                buttons(leading: Link(L("查看支持的模型"), destination: Self.supported).multilineTextAlignment(.leading)) {
                    cancel
                    Button(L("选择其他文件…")) { trial.cancel(); DispatchQueue.main.async { controls.pickModel() } }
                        .buttonStyle(.borderedProminent).tint(accentBlue).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(22).frame(width: 470, alignment: .leading)
    }
    private var cancel: some View { Button(L("取消")) { trial.cancel() }.keyboardShortcut(.cancelAction) }
    private func head(_ icon: String, _ color: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 24)).foregroundStyle(color).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                note(text)
            }
        }
    }
    private func row(_ url: URL) -> some View {
        HStack {
            Image(systemName: "doc").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(fileSize(ModelDownload.length(url.resolvingSymlinksInPath()))).foregroundStyle(.secondary)
        }.padding(10).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
    }
    private func wait(_ text: String) -> some View { HStack(spacing: 8) { ProgressView().controlSize(.small); note(text) } }
    private func pair(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).lineLimit(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func buttons<Content: View>(leading: some View = EmptyView(), @ViewBuilder _ content: () -> Content) -> some View {
        HStack { leading; Spacer(minLength: 0); content() }.controlSize(.large).padding(.top, 4)
    }
}

/// One checklist instead of a wizard. Steps can be finished in any order.
struct WelcomePane: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var models: ModelStore
    private var file: ModelFile { controls.recommended.file ?? .qwen }
    private var usable: Bool { controls.model.available }
    private var own: Bool { controls.model.file == nil && usable }
    private var microphone: Bool { controls.microphoneAccess == .authorized }

    var body: some View {
        let done = usable && microphone
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(done ? L("准备好了") : L("欢迎使用 Sayfall")).font(.title.bold())
                    note(done ? L("点进输入框，按 %@ 开始说话，再按一次填入文字。", controls.key?.name ?? L("菜单栏的听写按钮"))
                              : L("说话就能输入文字。完成下面几步就可以开始。"))
                }
            }.padding(.bottom, 18)
            VStack(spacing: 0) {
                step(1, L("下载语音模型"), done: own || models.state(file) == .ready) {
                    HStack {
                        note(L("你主要说什么语言？"))
                        Picker(L("你主要说什么语言？"), selection: $controls.language) {
                            ForEach(InputControls.languageOrder, id: \.self) {
                                Text($0 == 1 ? L("其他语言") : InputControls.languages[$0].0).tag($0)
                            }
                        }.labelsHidden().fixedSize().disabled(models.state(file).busy)
                    }
                    model
                }
                Divider().padding(.leading, 58)
                step(2, L("允许使用麦克风"), done: microphone) {
                    row(L("只在听写或测试时收音，录音不写入磁盘。")) {
                        if microphone { Ready(text: L("已开启")) } else { Button(L("开启…"), action: requestMicrophone) }
                    }
                }
                Divider().padding(.leading, 58)
                step(3, L("允许自动粘贴（可选）"), done: controls.trusted) {
                    row(L("需要“辅助功能”权限。不开启时，说完后自己按 ⌘V。")) {
                        if controls.trusted { Ready(text: L("已开启")) } else { Button(L("开启…"), action: requestAccessibility) }
                    }
                }
            }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.1)))
            Spacer(minLength: 10)
            HStack {
                Label(L("只在你点“下载”后联网。听写始终在这台 Mac 上进行。"), systemImage: "lock.shield")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if !done { Button(L("稍后")) { controls.endWelcome() } }
                Button(L("开始使用")) { controls.endWelcome() }
                    .buttonStyle(.borderedProminent).tint(accentBlue).disabled(!done)
            }.controlSize(.large)
        }.padding(.horizontal, 44).padding(.top, 24).padding(.bottom, 22)
    }

    private func step<Content: View>(_ number: Int, _ title: String, done: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(done ? Color.green : accentBlue)
                if done { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                else { Text("\(number)").font(.system(size: 14, weight: .semibold)) }
            }.foregroundStyle(.white).frame(width: 28, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) { Text(title).font(.headline); content() }
        }.padding(.horizontal, 16).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func row<Content: View>(_ text: String, @ViewBuilder _ trailing: () -> Content) -> some View {
        HStack { note(text); Spacer(); trailing() }
    }

    @ViewBuilder private var model: some View {
        if own { row(L("%@，文件已就绪。", controls.model.title)) { Ready(text: L("已就绪")) } } else { offered }
    }
    @ViewBuilder private var offered: some View {
        switch models.state(file) {
        case .ready: row(L("%@，文件已就绪。", file.title)) { Ready(text: L("已就绪")) }
        case .checking: row(L("正在校验…")) { ProgressView().controlSize(.small) }
        case .loading(let bytes):
            ProgressView(value: Double(bytes), total: Double(file.size)).tint(.blue)
            row(fileSize(bytes) + " / " + fileSize(file.size) + " · " + L("可以先完成后面两步")) {
                Button(L("取消")) { models.cancel(file) }
            }
        case .partial(let bytes, let problem):
            if let problem { Problem(problem: problem) }
            row(file.title + " · " + fileSize(bytes) + " / " + fileSize(file.size)) { start(L("继续下载")) }
            links
        case .missing(let problem):
            if let problem { Problem(problem: problem) }
            row(file.title + " · " + fileSize(file.size) + " · " + file.purpose) { start(L("下载")) }
            links
        }
    }
    private func start(_ title: String) -> some View {
        Button(title) { models.download(file) }.buttonStyle(.borderedProminent).tint(accentBlue)
    }
    private var links: some View {
        HStack(spacing: 14) {
            Text(L("来自 %@", models.source(file).host)).foregroundStyle(.secondary)
            Button(L("打开下载网页")) { NSWorkspace.shared.open(models.source(file).page) }.buttonStyle(.link)
            Button(L("选择已有文件…")) { controls.pickModel() }.buttonStyle(.link)
        }.font(.callout)
    }
}

struct ModelsPane: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var models: ModelStore
    @State private var removing: ModelFile?
    @State private var leaving: OwnModel?

    var body: some View {
        let shared = ModelFile.allCases.filter { $0.installed == $0.sharedURL }
        Form {
            Section(L("语音识别（至少需要一个）")) {
                Picker(L("你主要说什么语言？"), selection: $controls.language) {
                    ForEach(InputControls.languageOrder, id: \.self) {
                        Text($0 == 1 ? L("其他语言") : InputControls.languages[$0].0).tag($0)
                    }
                }.disabled(controls.locked)
                item(.qwen)
                item(.whisper)
                ForEach(models.added, id: \.name, content: item)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Button { controls.pickModel() } label: { Label(L("添加自己的模型…"), systemImage: "plus") }
                            .buttonStyle(.link).disabled(controls.locked)
                        note(L("可以用 Whisper 的 .bin 文件，或受支持的 .gguf 文件。")).font(.callout)
                    }
                    Spacer()
                    Button { NSWorkspace.shared.open(TrialPanel.supported) } label: { Image(systemName: "questionmark.circle") }
                        .buttonStyle(.borderless).help(L("查看支持的模型")).accessibilityLabel(L("查看支持的模型"))
                }
            }
            Section(L("智能润色（可选）")) { item(.polish) }
            Section(L("下载与保存")) {
                if shared.count < ModelFile.allCases.count {
                    LabeledContent(L("保存位置")) {
                        HStack {
                            Text(L("应用数据文件夹")).foregroundStyle(.secondary)
                            Button(L("在访达中显示")) {
                                try? FileManager.default.createDirectory(at: ModelFile.own, withIntermediateDirectories: true)
                                NSWorkspace.shared.open(ModelFile.own)
                            }
                        }
                    }
                    note(L("只在你点“下载”后联网，从 %@ 下载并自动校验。", ModelFile.hosts))
                }
                if !shared.isEmpty {
                    LabeledContent(L("共享模型库")) {
                        HStack {
                            Text((ModelFile.shared.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary)
                            Button(L("在访达中显示")) { NSWorkspace.shared.open(ModelFile.shared) }
                        }
                    }
                    note(L("这些文件与其他应用共用，Sayfall 不会移动或删除它们。"))
                }
            }
        }.formStyle(.grouped)
        .alert(L("删除 %@？", removing?.title ?? ""), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(L("删除"), role: .destructive) { if let removing { models.remove(removing) }; removing = nil }
            Button(L("取消"), role: .cancel) { removing = nil }
        } message: { Text(L("只删除应用自己下载的文件。需要时可以重新下载。")) }
        .alert(L("移除 %@？", leaving?.title ?? ""), isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } })) {
            Button(L("移除"), role: .destructive) { if let leaving { controls.remove(leaving) }; leaving = nil }
            Button(L("取消"), role: .cancel) { leaving = nil }
        } message: {
            let next = leaving.flatMap { controls.model == .own($0) ? controls.replacement(for: .own($0)) : nil }
            Text(L("只删除应用里的副本，你原来的文件不受影响。") + (next.map { "\n" + L("移除后改用 %@。", $0.title) } ?? ""))
        }
    }

    private func item(_ model: OwnModel) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(model.title).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text(L("自行添加")).font(.caption.weight(.semibold)).foregroundStyle(.secondary).fixedSize()
                        .padding(.horizontal, 6).padding(.vertical, 1).background(Color.secondary.opacity(0.16), in: Capsule())
                }
                note(L("你添加的文件，识别效果未经 Sayfall 测试。"))
                size(fileSize(model.size) + " · " + (model.format == .ggml ? "Whisper" : "GGUF"))
            }
            Spacer(minLength: 8)
            use(.own(model))
            Menu {
                Button(L("在访达中显示")) { NSWorkspace.shared.activateFileViewerSelecting([model.url]) }
                Divider()
                Button(L("移除这个模型…")) { leaving = model }.disabled(controls.locked)
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("更多操作"))
        }
    }
    @ViewBuilder private func use(_ model: SpeechModel) -> some View {
        if controls.model == model { Ready(text: L("使用中")) }
        else { Button(L("使用")) { controls.choose(model) }.disabled(controls.locked) }
    }

    private func item(_ file: ModelFile) -> some View {
        let state = models.state(file)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(file.title).font(.headline)
                    if file == controls.recommended.file {
                        Text(L("推荐")).font(.caption.weight(.semibold)).foregroundStyle(.blue)
                            .padding(.horizontal, 6).padding(.vertical, 1).background(.blue.opacity(0.16), in: Capsule())
                    }
                }
                note(file.purpose)
                switch state {
                case .loading(let bytes):
                    ProgressView(value: Double(bytes), total: Double(file.size)).tint(.blue)
                    size(fileSize(bytes) + " / " + fileSize(file.size) + " · " + L("来自 %@", models.source(file).host))
                case .partial(let bytes, let problem):
                    if let problem { Problem(problem: problem).font(.callout) }
                    size(fileSize(bytes) + " / " + fileSize(file.size))
                case .missing(let problem?): Problem(problem: problem).font(.callout)
                default: size(fileSize(file.size) + " · " + file.license)
                }
            }
            Spacer(minLength: 8)
            switch state {
            case .missing(let problem): Button(problem == nil ? L("下载") : L("重新下载")) { models.download(file) }
            case .partial: Button(L("继续下载")) { models.download(file) }
            case .loading: Button(L("取消")) { models.cancel(file) }
            case .checking: ProgressView().controlSize(.small); Text(L("正在校验…")).foregroundStyle(.secondary)
            case .ready:
                if let model = SpeechModel.builtIn.first(where: { $0.file == file }) { use(model) } else { Ready(text: L("已下载")) }
            }
            if !state.busy, file.installed != file.sharedURL {
                Menu {
                    Button(L("打开下载网页")) { NSWorkspace.shared.open(models.source(file).page) }
                    if state != .ready { Button(L("选择已有文件…")) { file.choose(models) } }
                    if models.removable(file) {
                        Divider()
                        Button(L("删除下载的文件…")) { removing = file }.disabled(controls.locked)
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("更多操作"))
            }
        }
    }
    private func size(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(.secondary).monospacedDigit() }
}
