import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What the last import did, for as long as the dictionary has not changed since.
struct ImportResult {
    let text: String
    let before: [Phrase]
    let after: [Phrase]
}

struct ImportRequest: Identifiable {
    let id = UUID()
    /// Nil to let the user type or paste.
    var file: String?
}

/// Paste or read a table, look at what it would change, then add it. Nothing is saved before the last button.
struct ImportSheet: View {
    let request: ImportRequest
    @Binding var rules: Corrections
    let done: (ImportResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var plan: Vocabulary.Plan?
    @State private var chosen = Set<UUID>()

    init(request: ImportRequest, rules: Binding<Corrections>, done: @escaping (ImportResult) -> Void) {
        self.request = request
        self.done = done
        _rules = rules
        if let file = request.file { _plan = State(initialValue: Vocabulary.plan(Vocabulary.rows(file), for: rules.wrappedValue.phrases)) }
    }
    /// For previews.
    init(preview text: String, reviewing: Bool, rules: Binding<Corrections>) {
        self.init(request: ImportRequest(), rules: rules) { _ in }
        _text = State(initialValue: text)
        if reviewing { _plan = State(initialValue: Vocabulary.plan(Vocabulary.rows(text), for: rules.wrappedValue.phrases)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let plan { review(plan) } else { entry }
        }.padding(22).frame(width: 470)
    }

    @ViewBuilder private var entry: some View {
        let rows = Vocabulary.rows(text)
        Text(L("批量添加")).font(.title2.bold())
        Text(L("每行一条，先写识别到的文字，再写替换为什么，中间用逗号或 Tab 隔开。也可以从表格里复制两列粘贴过来。"))
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        TextEditor(text: $text).font(.system(size: 13)).frame(height: 190).padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.3)))
            .accessibilityLabel(L("批量添加"))
        HStack {
            Text(L("共 %@ 条", String(rows.count))).foregroundStyle(.secondary)
            Spacer()
            Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(L("下一步")) { chosen = []; plan = Vocabulary.plan(rows, for: rules.phrases) }
                .buttonStyle(.borderedProminent).disabled(rows.isEmpty)
        }
    }

    @ViewBuilder private func review(_ plan: Vocabulary.Plan) -> some View {
        let added = plan.added.count, replaced = chosen.count
        VStack(alignment: .leading, spacing: 4) {
            Text(L("确认要添加的词条")).font(.title2.bold())
            Text(L("新增 %@ · 写法不同 %@ · 已有 %@ · 无法添加 %@", String(added), String(plan.conflicts.count), String(plan.same), String(plan.skipped.count)))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !plan.conflicts.isEmpty { conflicts(plan.conflicts) }
                if added > 0 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("新增")).font(.headline)
                        card {
                            ForEach(plan.added.prefix(20)) { phrase in
                                HStack { Text(phrase.heard).frame(width: 150, alignment: .leading); arrow; Text(phrase.written); Spacer() }.lineLimit(1)
                            }
                            if added > 20 { Text(L("还有 %@ 条", String(added - 20))).foregroundStyle(.secondary) }
                        }
                    }
                }
                if !plan.skipped.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("无法添加")).font(.headline)
                        ForEach(plan.skipped.prefix(20)) { item in
                            Text(L("第 %@ 行：%@", String(item.line), item.reason)).fixedSize(horizontal: false, vertical: true)
                        }.foregroundStyle(.secondary)
                        if plan.skipped.count > 20 { Text(L("还有 %@ 条", String(plan.skipped.count - 20))).foregroundStyle(.secondary) }
                    }
                }
                if added == 0, plan.conflicts.isEmpty, plan.skipped.isEmpty {
                    Text(L("没有需要添加的词条。")).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: 300)
        if plan.excess > 0 {
            Text(L("词库最多 %@ 条，这次会超出 %@ 条。请先减少词条。", String(Vocabulary.limit), String(plan.excess)))
                .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            if request.file == nil { Button(L("返回修改")) { self.plan = nil } }
            Spacer()
            Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(title(added, replaced)) {
                let before = rules.phrases, after = plan.applied(to: before, replacing: chosen)
                rules.phrases = after
                done(ImportResult(text: L("已添加 %@ 条，替换 %@ 条。", String(added), String(replaced)), before: before, after: after))
                dismiss()
            }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(plan.excess > 0 || added + replaced == 0)
        }
    }

    private func title(_ added: Int, _ replaced: Int) -> String {
        if replaced == 0 { return L("添加 %@ 条", String(added)) }
        return added == 0 ? L("替换 %@ 条", String(replaced)) : L("添加 %@ 条，替换 %@ 条", String(added), String(replaced))
    }

    private func conflicts(_ items: [Vocabulary.Plan.Conflict]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("已有不同写法")).font(.headline)
                Spacer()
                Toggle(L("全部替换"), isOn: Binding(get: { chosen.count == items.count }, set: { chosen = $0 ? Set(items.map(\.id)) : [] }))
            }
            Text(L("默认保留现在的。勾选后，用新的替换。")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            card {
                ForEach(items) { item in
                    HStack {
                        Toggle(item.now.heard, isOn: Binding(get: { chosen.contains(item.id) }, set: { if $0 { chosen.insert(item.id) } else { chosen.remove(item.id) } }))
                            .frame(width: 130, alignment: .leading)
                        Text(item.now.written).foregroundStyle(.secondary).strikethrough(chosen.contains(item.id))
                        arrow
                        Text(item.written)
                        Spacer()
                    }.lineLimit(1).help(item.now.written + " → " + item.written)
                }
            }
        }
    }
    private var arrow: some View { Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true) }
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVStack(alignment: .leading, spacing: 7, content: content).padding(10)
            .background(RoundedRectangle(cornerRadius: 7).fill(.secondary.opacity(0.10)))
    }
}

enum VocabularyFiles {
    /// The chosen file as text, a message if it cannot be used, or nothing if the user changed their mind.
    static func open() -> Result<String, DictationError>? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
        panel.message = L("选择 CSV 或纯文本文件")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return read(url)
    }
    static func read(_ url: URL) -> Result<String, DictationError> {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Vocabulary.largestFile else { return .failure(DictationError(L("文件太大，请选择不超过 8 MB 的文件。"))) }
        guard let data = try? Data(contentsOf: url), let text = Vocabulary.text(from: data) else {
            return .failure(DictationError(L("无法读取这个文件，请选择 CSV 或纯文本文件。")))
        }
        return .success(text)
    }
    /// A message if saving failed.
    static func save(_ phrases: [Phrase]) -> String? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        let day = Date().formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = "Sayfall " + L("自定义词库") + " " + day + ".csv"
        panel.message = L("文件没有加密。词库里有人名等私人内容时，请妥善保管。")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do { try Data(Vocabulary.csv(phrases).utf8).write(to: url, options: .atomic); return nil }
        catch { return L("无法保存到这个位置，请换一个文件夹。") }
    }
}
