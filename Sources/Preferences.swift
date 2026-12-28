import SwiftUI
import UniformTypeIdentifiers

final class InputPreferences: ObservableObject {
    static let location = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sayfall/input.json")
    @Published private var problem: String?
    var warning: String? { problem.map { L($0) } }
    @Published var value: Profiles {
        didSet {
            guard !corrupt, let file else { return }
            do { try value.write(to: file); problem = nil }
            catch { problem = "设置仅本次生效，无法保存到 input.json" }
        }
    }
    private var corrupt = false

    private let file: URL?

    /// Without a file, defaults are used and nothing is saved. For previews and tests.
    init(file: URL? = InputPreferences.location) {
        self.file = file
        guard let file else { value = Profiles(); return }
        do { value = try Profiles.load(from: file) }
        catch {
            value = Profiles()
            corrupt = true
            problem = "input.json 无法读取，已保留原文件。本次修改不会保存。"
        }
    }

    /// Writes first, so an entry that did not reach the file is not used either.
    func add(_ phrase: Phrase) -> Bool {
        guard !corrupt, let file else { return false }
        var next = value
        next.corrections.phrases.insert(phrase, at: 0)
        do { try next.write(to: file) } catch { return false }
        value = next
        return true
    }
}

private struct ModeSelector: View {
    @Binding var mode: InputMode
    var body: some View {
        Picker(L("输入模式"), selection: $mode) {
            ForEach(InputMode.allCases) { item in Text(item.title).tag(item) }
        }.labelsHidden().frame(width: 118)
    }
}

struct PhraseEditor: View {
    @State var phrase: Phrase
    @Binding var rules: Corrections
    /// Keeps the result instead of writing it to the dictionary.
    var onSave: ((Phrase) -> Void)?
    /// In a window of its own there is no sheet to dismiss.
    var onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Bool

    var body: some View {
        let editing = rules.phrases.contains { $0.id == phrase.id }
        let cleaned = Phrase(id: phrase.id, heard: singleLine(phrase.heard),
                             written: singleLine(phrase.written), enabled: phrase.enabled)
        let full = !editing && rules.phrases.count >= Vocabulary.limit
        let error = rules.problem(cleaned) ?? (full ? L("词库最多 %@ 条，请先删除一些词条。", String(Vocabulary.limit)) : nil)
        VStack(alignment: .leading, spacing: 16) {
            Text(editing ? L("编辑词条") : L("添加词条")).font(.title2.bold())
            VStack(alignment: .leading) {
                Text(L("识别到的文字")).font(.headline)
                TextField(L("例如，麦克布克"), text: $phrase.heard).focused($focus)
            }
            VStack(alignment: .leading) {
                Text(L("替换为")).font(.headline)
                TextField(L("例如，MacBook"), text: $phrase.written)
            }
            Text(error ?? L("英文匹配忽略大小写，替换时保留你填写的格式。"))
                .font(.callout).foregroundStyle(error == nil ? Color.secondary : Color.orange)
            HStack {
                Toggle(L("启用"), isOn: $phrase.enabled)
                Spacer()
                Button(L("取消")) { close() }.keyboardShortcut(.cancelAction)
                Button(L("保存")) {
                    if let onSave { onSave(cleaned) }
                    else if let i = rules.phrases.firstIndex(where: { $0.id == cleaned.id }) {
                        rules.phrases[i] = cleaned
                    } else { rules.phrases.insert(cleaned, at: 0) }
                    close()
                }.disabled(error != nil).keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder).padding(24).frame(width: 410)
        .onAppear { focus = true }
    }

    private func close() { if let onClose { onClose() } else { dismiss() } }
}

private struct DictionaryPane: View {
    @Binding var rules: Corrections
    @Binding var offers: Bool
    @State private var editor: Phrase?
    @State private var deleting: Phrase?
    @State private var query = ""
    @State private var request: ImportRequest?
    @State private var result: ImportResult?
    @State private var problem: String?
    // Building thousands of rows makes every change slow, and nobody scrolls that far.
    private static let page = 200
    @State private var shown = DictionaryPane.page

    private func importFile() {
        switch VocabularyFiles.open() {
        case .success(let text)?: request = ImportRequest(file: text)
        case .failure(let error)?: problem = error.localizedDescription
        case nil: break
        }
    }

    var body: some View {
        let results = rules.phrases.filter { query.isEmpty || $0.heard.localizedCaseInsensitiveContains(query)
            || $0.written.localizedCaseInsensitiveContains(query) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle(L("启用词库"), isOn: $rules.useDictionary).toggleStyle(.switch)
                Spacer()
                TextField(L("查找词条"), text: $query).textFieldStyle(.roundedBorder).frame(width: 158)
                Button { query = ""; editor = Phrase(heard: "", written: "") } label: {
                    Label(L("添加词条"), systemImage: "plus")
                }.buttonStyle(.borderedProminent)
                Menu {
                    Button(L("批量添加…"), systemImage: "text.badge.plus") { request = ImportRequest() }
                    Button(L("从文件导入…"), systemImage: "square.and.arrow.down") { importFile() }
                    Divider()
                    Button(L("导出词库…"), systemImage: "square.and.arrow.up") { problem = VocabularyFiles.save(rules.phrases) }
                        .disabled(rules.phrases.isEmpty)
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuIndicator(.hidden).fixedSize().accessibilityLabel(L("更多词库操作")).help(L("更多词库操作"))
                    .sheet(item: $request) { request in ImportSheet(request: request, rules: $rules) { result = $0; query = "" } }
            }
            VStack(alignment: .leading, spacing: 4) {
                Toggle(L("改正听错的词后，询问是否加入词库"), isOn: $offers).toggleStyle(.switch).disabled(!rules.useDictionary)
                Text(L("粘贴后一分钟内，只读取听写的那一段和前后少量文字，在本机比对，不保存。密码框和终端不读取。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                // Only while the import is still the latest change. Undoing it later would drop newer edits.
                if let result, result.after == rules.phrases {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
                    Text(result.text)
                    Button(L("撤销")) { rules.phrases = result.before; self.result = nil }.buttonStyle(.link)
                } else {
                    Text(L("长词优先，用户词条优先于内置纠错。原文模式跳过全部替换。")).foregroundStyle(.secondary)
                }
                Spacer()
                Text(L("共 %@ 条", String(results.count))).foregroundStyle(.secondary).fixedSize()
            }
            List {
                ForEach(results.prefix(shown)) { phrase in
                    HStack(spacing: 14) {
                        Toggle(L("启用此词条"), isOn: Binding(get: { phrase.enabled }, set: { enabled in
                            if let i = rules.phrases.firstIndex(where: { $0.id == phrase.id }) {
                                rules.phrases[i].enabled = enabled
                            }
                        })).labelsHidden()
                        Text(phrase.heard).frame(maxWidth: .infinity, alignment: .leading).help(phrase.heard)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Text(phrase.written).fontWeight(.medium).frame(maxWidth: .infinity, alignment: .leading).help(phrase.written)
                        Button(L("编辑")) { editor = phrase }.buttonStyle(.link)
                        Button { deleting = phrase } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help(L("删除词条"))
                    }
                    .lineLimit(1).padding(.vertical, 5)
                }
                if results.count > shown {
                    HStack {
                        Text(L("还有 %@ 条", String(results.count - shown))).foregroundStyle(.secondary)
                        Button(L("显示更多")) { shown += Self.page }.buttonStyle(.link)
                    }.padding(.vertical, 5)
                }
            }.listStyle(.bordered)
            .onChange(of: query) { shown = Self.page }
            .overlay { if results.isEmpty { Text(query.isEmpty ? L("添加第一个词条") : L("没有匹配的词条")).foregroundStyle(.secondary) } }
        }
        .sheet(item: $editor) { phrase in PhraseEditor(phrase: phrase, rules: $rules) }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button(L("好")) {} }
        .alert(L("删除词条“%@”？", deleting?.heard ?? ""),
               isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { item in
            Button(L("取消"), role: .cancel) {}
            Button(L("删除"), role: .destructive) { rules.phrases.removeAll { $0.id == item.id } }
        }
    }
}

private struct CorrectionPane: View {
    @Binding var rules: Corrections
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle(L("智能纠错"), isOn: $rules.smart).toggleStyle(.switch)
                Spacer()
                Label(L("本地规则处理"), systemImage: "lock").foregroundStyle(.secondary)
            }
            Text(L("关闭后仍可使用自定义词库。常见网址、邮箱、路径和反引号中的代码会跳过替换。"))
                .foregroundStyle(.secondary)
            Divider()
            ForEach(InputMode.allCases) { mode in
                HStack {
                    Text(mode.title).fontWeight(.medium).frame(width: 80, alignment: .leading)
                    Text(mode.detail).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }
}

struct ApplicationPane: View {
    @Binding var config: Profiles
    @State private var info: String?
    @State private var query = ""
    // Grouped once when the page opens, so a row does not jump away while its mode is being changed.
    @State private var configured = [InstalledApp]()
    @State private var others = [InstalledApp]()
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("默认模式")).fontWeight(.medium)
                ModeSelector(mode: $config.fallback)
                Spacer()
                TextField(L("查找应用"), text: $query).textFieldStyle(.roundedBorder).frame(width: 158)
                Button { choose() } label: { Label(L("添加应用"), systemImage: "plus") }.disabled(loading)
            }
            if config.fixedMode != nil {
                HStack {
                    Text(L("当前已手动指定模式，应用设置暂不生效。"))
                    Button(L("恢复自动切换")) { config.fixedMode = nil }.buttonStyle(.link)
                }
            } else {
                Text(L("没有单独设置的应用使用默认模式。浏览器按整个应用匹配。")).foregroundStyle(.secondary)
            }
            List {
                section(L("已单独设置"), configured)
                section(L("已安装的应用"), others)
            }
            .listStyle(.bordered)
            .overlay {
                if loading { ProgressView().controlSize(.small) }
                else if !(configured + others).contains(where: matches) {
                    Text(query.isEmpty ? L("没有找到应用") : L("没有匹配的应用")).foregroundStyle(.secondary)
                }
            }
        }
        .task {
            let installed = await Task.detached(priority: .userInitiated) { InstalledApps.scan() }.value
            guard !Task.isCancelled else { return }
            (configured, others) = InstalledApps.groups(installed, rules: config.apps)
            loading = false
        }
        .alert(L("应用模式"), isPresented: Binding(get: { info != nil }, set: { if !$0 { info = nil } })) {
            Button(L("好")) { info = nil }
        } message: { Text(info ?? "") }
    }

    private func matches(_ app: InstalledApp) -> Bool {
        InstalledApps.matches(app, query, rules: config.apps)
    }

    @ViewBuilder private func section(_ title: String, _ apps: [InstalledApp]) -> some View {
        let shown = apps.filter(matches)
        if !shown.isEmpty { Section(title) { ForEach(shown, content: row) } }
    }

    private func row(_ app: InstalledApp) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 22, height: 22)
                .accessibilityHidden(true)
            Text(app.name).lineLimit(1).help(app.id)
            Spacer()
            if Profiles.terminal(app.id) {
                Label(L("固定原文"), systemImage: "lock").foregroundStyle(.secondary)
            } else {
                Picker(app.name, selection: Binding(get: { config.ownMode(for: app.id) },
                                                    set: { config.set($0, for: app.id, name: app.name) })) {
                    Text(L("默认（%@）", config.fallback.title)).tag(InputMode?.none)
                    Divider()
                    ForEach(InputMode.allCases) { Text($0.title).tag(InputMode?.some($0)) }
                }.labelsHidden().frame(width: [.es, .fr].contains(L10n.current) ? 184 : 138)
            }
        }.frame(height: 26)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.prompt = L("添加")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let app = InstalledApps.read(url.path) else { info = L("无法读取此应用的标识。"); return }
        guard !Profiles.terminal(app.id) else { info = L("该终端已固定使用原文模式。"); return }
        if let listed = (configured + others).first(where: { $0.id.caseInsensitiveCompare(app.id) == .orderedSame }) {
            query = listed.name
            return
        }
        query = ""
        config.set(config.fallback, for: app.id, name: app.name)
        configured.insert(app, at: 0)
    }
}

private struct PolishPane: View {
    @Binding var options: PolishOptions
    let ready: Bool
    let openModels: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                // Without the model it shows as off, but the saved choice stays.
                let on = ready && options.enabled
                Text(L("润色模型"))
                Spacer()
                Menu(on ? "Qwen3.5-2B" : L("不使用")) {
                    if ready { Toggle("Qwen3.5-2B", isOn: Binding(get: { on }, set: { _ in options.enabled = true })) }
                    Toggle(L("不使用"), isOn: Binding(get: { !on }, set: { _ in if ready { options.enabled = false } }))
                    Divider()
                    Button(L("管理模型…"), action: openModels)
                }.fixedSize().accessibilityLabel(L("润色模型") + ", " + (on ? "Qwen3.5-2B" : L("不使用")))
            }
            Text(L("先应用词库与纠错，再用本机模型整理语句。模型空闲 2 分钟后释放。"))
                .foregroundStyle(.secondary)
            if !ready {
                HStack {
                    Text(L("还没有润色模型。它是可选的，不影响听写。"))
                    Spacer()
                    Button(L("前往下载"), action: openModels)
                }
            }
            Divider()
            Group {
                Toggle(InputMode.daily.title + " · " + L("清理口头禅和重复，保留聊天语气"), isOn: $options.daily)
                Toggle(InputMode.prompt.title + " · " + L("整理请求，保留要求和操作顺序"), isOn: $options.prompt)
                Toggle(InputMode.writing.title + " · " + L("理顺语句，补全标点"), isOn: $options.writing)
            }.disabled(!options.enabled || !ready)
            Divider()
            Label(L("编程和原文模式跳过润色。检测到关键内容变化时，自动保留润色前的文字。"), systemImage: "checkmark.shield")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}

typealias PreviewHandler = (String, InputMode, Profiles, @escaping (PolishResult, Double) -> Void) -> Void

struct WritingSettings: View {
    @ObservedObject var preferences: InputPreferences
    @State private var tab: Int

    let polishReady: Bool
    let openModels: () -> Void
    let runPreview: PreviewHandler?
    @State private var previewResult: PolishResult?
    @State private var elapsed: Double = 0
    @State private var previewBusy = false

    init(preferences: InputPreferences, tab: Int = 0, polishReady: Bool = true, openModels: @escaping () -> Void = {}, runPreview: PreviewHandler? = nil) {
        self.polishReady = polishReady
        self.openModels = openModels
        self.runPreview = runPreview
        self.preferences = preferences
        _tab = State(initialValue: tab)
    }
    @State private var previewMode: InputMode = .prompt
    @State private var sample = "嗯，那个我想登陆账号，就是把 git hub 上的项目下载下来，然后然后运行一下。"

    private func preview() {
        let config = preferences.value
        var trial = config
        trial.polish = .trial
        let input = sample
        let mode = previewMode
        previewBusy = true
        runPreview?(config.corrections.process(input, mode: mode), mode, trial) { result, seconds in
            previewBusy = false
            if input == sample && previewMode == mode && config == preferences.value {
                previewResult = result
                elapsed = seconds
            }
        }
    }

    private var caption: String {
        let options = preferences.value.polish
        guard let previewResult else { return options.previewNote(sample, mode: previewMode) }
        return previewResult.status.label + " · " + L("%.2f 秒", elapsed)
            + (options.allows(previewMode) ? "" : " · " + L("听写时未开启"))
    }

    var body: some View {
        let rules = preferences.value.corrections.process(sample, mode: previewMode)
        let unchanged = previewResult == nil && !sample.isEmpty && rules == singleLine(sample)
        VStack(alignment: .leading, spacing: 16) {
            Picker(L("设置"), selection: $tab) {
                Text(L("自定义词库")).tag(0)
                Text(L("智能纠错")).tag(1)
                Text(L("智能润色")).tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            Group {
                switch tab {
                case 0: DictionaryPane(rules: $preferences.value.corrections, offers: $preferences.value.offersEntries)
                case 1: CorrectionPane(rules: $preferences.value.corrections)
                default: PolishPane(options: $preferences.value.polish, ready: polishReady, openModels: openModels)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            HStack {
                Label(L("效果预览"), systemImage: "text.magnifyingglass").font(.headline)
                ModeSelector(mode: $previewMode)
                Button(previewBusy ? L("润色中…") : L("试润色")) { preview() }
                    .disabled(previewBusy || runPreview == nil || !polishReady || rules.count < 5 || !PolishOptions.trial.allows(previewMode))
                Spacer()
                if let warning = preferences.warning {
                    Text(warning).foregroundStyle(.orange).font(.caption)
                } else {
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                }
            }
            TextField(L("输入一句话试试"), text: $sample)
                .textFieldStyle(.roundedBorder)
            HStack(alignment: .top) {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(.blue)
                ScrollView {
                    Text(unchanged ? L("词库与纠错没有需要修改的地方") : previewResult?.text ?? rules)
                        .foregroundStyle(unchanged ? .secondary : .primary)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.frame(height: 44)
        }
        .padding(20)
        .onChange(of: previewMode) { previewResult = nil }
        .onChange(of: sample) { previewResult = nil }
        .onChange(of: preferences.value) { previewResult = nil }
    }
}
