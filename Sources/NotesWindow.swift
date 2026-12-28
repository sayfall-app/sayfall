import SwiftUI

/// Dates as people read them, in the interface language.
enum NoteLabel {
    private static func text(_ date: Date, _ template: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: L10n.current.rawValue)
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
    private static func year(_ day: String) -> Substring { day.prefix(4) }
    static func title(_ day: String, today: String) -> String {
        NoteDate.date(day).map { text($0, year(day) == year(today) ? "MMMMd" : "yMMMMd") } ?? day
    }
    static func weekday(_ day: String) -> String { NoteDate.date(day).map { text($0, "EEEE") } ?? "" }
    static func yesterday(_ today: String) -> String {
        NoteDate.date(today).flatMap { Calendar(identifier: .gregorian).date(byAdding: .day, value: -1, to: $0) }.map(NoteDate.day) ?? ""
    }
    static func row(_ day: String, today: String) -> String {
        if day == today { return L("今天") }
        if day == yesterday(today) { return L("昨天") }
        return NoteDate.date(day).map { text($0, "MMMdEEE") } ?? day
    }
    static func place(_ day: String, today: String) -> String {
        [today, yesterday(today)].contains(day) ? row(day, today: today) : title(day, today: today)
    }
    static func month(_ day: String, today: String) -> String {
        guard let date = NoteDate.date(day) else { return day }
        guard year(day) == year(today) else { return text(date, "yMMMM") }
        return text(date, [.hans, .hant, .ja].contains(L10n.current) ? "M" : "LLLL")
    }
    static func count(_ number: Int) -> String { number == 1 ? L("1 条") : L("%@ 条", String(number)) }
}

extension NoteMarkdown {
    /// Bold, italic, code, struck out text and web links. Other marks are escaped first, so they stay visible.
    static func inline(_ text: String) -> AttributedString {
        let all = Array(text)
        /// The same character repeated from here.
        func run(_ at: Int) -> Int { all[at...].prefix { $0 == all[at] }.count }
        /// Where the next run of exactly this many starts.
        func closing(_ at: Int, _ count: Int) -> Int? {
            var at = at
            let mark = all[at - 1]
            while at < all.count {
                guard all[at] == mark else { at += 1; continue }
                let found = run(at)
                if found == count { return at }
                at += found
            }
            return nil
        }
        var escaped = "", at = 0
        while at < all.count {
            let character = all[at]
            switch character {
            case "\\":
                escaped.append(character)
                if at + 1 < all.count { escaped.append(all[at + 1]) }
                at += 2
            case "`":
                let count = run(at)
                if let end = closing(at + count, count) {
                    escaped += String(all[at..<(end + count)])
                    at = end + count
                } else { escaped += String(repeating: "\\`", count: count); at += count }
            case "~":
                // One alone is often a range, such as 3~5.
                let count = run(at)
                escaped += String(repeating: count == 2 ? "~" : "\\~", count: count)
                at += count
            case "!" where at + 1 < all.count && all[at + 1] == "[": escaped += "\\!\\"; at += 1
            case "<", "&": escaped.append("\\"); escaped.append(character); at += 1
            default: escaped.append(character); at += 1
            }
        }
        guard var result = try? AttributedString(markdown: escaped, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(text) }
        for run in result.runs {
            if run.inlinePresentationIntent?.contains(.code) == true { result[run.range].backgroundColor = Color.primary.opacity(0.07) }
            if run.inlinePresentationIntent?.contains(.strikethrough) == true { result[run.range].strikethroughStyle = .single }
            guard run.link != nil else { continue }
            if !["http", "https"].contains(run.link?.scheme?.lowercased() ?? "") { result[run.range].link = nil }
            else { result[run.range].underlineStyle = .single }
        }
        return result
    }

    static func marked(_ text: AttributedString, _ query: String) -> AttributedString {
        var result = text
        let plain = String(text.characters)
        var from = plain.startIndex
        while !query.isEmpty, let found = plain.range(of: query, options: NoteSearch.options, range: from..<plain.endIndex), !found.isEmpty {
            let low = result.characters.index(result.startIndex, offsetBy: plain.distance(from: plain.startIndex, to: found.lowerBound))
            let high = result.characters.index(low, offsetBy: plain.distance(from: found.lowerBound, to: found.upperBound))
            result[low..<high].backgroundColor = Color.yellow.opacity(0.45)
            from = found.upperBound
        }
        return result
    }
}

let blue = Color(red: 0.05, green: 0.38, blue: 0.89)
/// The selected row. Bright blue is too strong on dark gray, so dark mode has its own: gray for pages, dark blue for the days and files inside one.
let selectedPage = selection(light: NSColor(srgbRed: 0.05, green: 0.38, blue: 0.89, alpha: 1), dark: NSColor(white: 1, alpha: 0.13))
let selectedSetting = selection(light: NSColor(srgbRed: 0.09, green: 0.32, blue: 0.82, alpha: 1), dark: NSColor(white: 1, alpha: 0.13))
let selectedItem = selection(light: NSColor(srgbRed: 0.05, green: 0.38, blue: 0.89, alpha: 1), dark: NSColor(srgbRed: 0.17, green: 0.32, blue: 0.56, alpha: 1))
private func selection(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
}

// MARK: The window

struct NotesView: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var model: NotesModel
    let record: () -> Void
    var list: Binding<Bool> = .constant(true)
    var inset: CGFloat = 10
    @State private var asking: Int?
    @State private var hovered: Int?
    @State private var scrolls = false
    @FocusState private var focused: Int?
    @FocusState private var searching: Bool

    private var words: String { model.query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var results: Bool { !words.isEmpty && model.target == nil }

    var body: some View {
        HStack(spacing: 0) {
            if list.wrappedValue {
                sidebar.frame(width: 212).background(Color.primary.opacity(0.045)).background(Color(nsColor: .windowBackgroundColor))
                Divider()
            }
            page.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .textBackgroundColor))
        }
        .overlay(alignment: .topLeading) { ListToggle(shown: list).padding(.leading, inset).padding(.top, 3) }
        .ignoresSafeArea()
        .id(controls.interface)
        .sheet(isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) { confirmation }
        .sheet(isPresented: Binding(get: { model.emptied }, set: { if !$0 { model.keepEmptied() } })) { emptied }
        .onChange(of: focused) { model.focused = focused }
        .background {
            Button("") { reveal(list) { searching = true } }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("搜索"), text: $model.query).textFieldStyle(.plain).focused($searching).onExitCommand { model.query = "" }
                if !model.query.isEmpty {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L("清除搜索"))
                }
            }
            .padding(.horizontal, 9).frame(height: 28)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 10).padding(.top, 44).padding(.bottom, 10)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let recent = [model.today, NoteLabel.yesterday(model.today)]
                    ForEach(Array(model.days.enumerated()), id: \.element.id) { index, day in
                        if !recent.contains(day.date), index == 0 || recent.contains(model.days[index - 1].date) || model.days[index - 1].date.prefix(7) != day.date.prefix(7) {
                            Text(NoteLabel.month(day.date, today: model.today)).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                                .padding(.leading, 10).padding(.top, 14).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                        }
                        row(day)
                    }
                }.padding(.horizontal, 8).padding(.bottom, 8)
            }
            Button {
                if let folder = model.folder { NSWorkspace.shared.open(folder) }
            } label: { Label(L("在访达中显示"), systemImage: "folder").font(.system(size: 12)).foregroundStyle(.secondary).contentShape(Rectangle()) }
                .buttonStyle(.plain).padding(.horizontal, 18).padding(.vertical, 14).disabled(model.missing)
        }
    }

    private func row(_ day: NotesModel.Day) -> some View {
        let selected = day.date == model.selected && !results
        return Button { model.select(day.date) } label: {
            HStack(spacing: 6) {
                Text(NoteLabel.row(day.date, today: model.today)).lineLimit(1)
                Spacer(minLength: 0)
                if let count = day.count { Text(String(count)).font(.system(size: 12)).opacity(0.7).monospacedDigit() }
                else { Image(systemName: "exclamationmark.triangle").font(.system(size: 11)) }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 10).frame(height: 30)
            .background(selected ? selectedItem : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(NoteLabel.place(day.date, today: model.today) + ", " + (day.count.map(NoteLabel.count) ?? L("读不出来")))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var page: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                recordButton(prominent: false)
            }.padding(.horizontal, 18).padding(.top, 13).frame(height: 44, alignment: .top)
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header.padding(.horizontal, 14).padding(.bottom, 22)
                        ForEach(model.drafts, content: draft)
                        problem
                        if results { found } else { notes }
                    }
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(.leading, 46).padding(.trailing, 40).padding(.bottom, 40)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
                }
                .onChange(of: model.arrived) { scrolls = true }
                .onChange(of: model.day) { old, _ in
                    if let target = model.target {
                        // Ticking a box must not move the page.
                        if old != nil { return }
                        withAnimation { scroller.scrollTo(target.index, anchor: .center) }
                    } else if scrolls, let day = model.day { withAnimation { scroller.scrollTo(day.entries.count - 1, anchor: .bottom) } }
                    scrolls = false
                }
                .onChange(of: model.target) { if let target = model.target { scroller.scrollTo(target.index, anchor: .center) } }
            }
            .overlay(alignment: .bottom) { if let toast = model.toast { say(toast) } }
            .animation(.easeOut(duration: 0.15), value: model.toast)
            if !model.removed.isEmpty { undo }
        }
    }

    private func say(_ toast: NotesModel.Toast) -> some View {
        HStack(spacing: 7) {
            if toast == .copied { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
            else { Image(systemName: "info.circle").foregroundStyle(.secondary) }
            Text(toast == .copied ? L("已复制") : L("内容为空，已保留原文")).font(.system(size: 13, weight: .medium))
        }
        .padding(.horizontal, 14).frame(height: 34)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.14)))
        .shadow(color: .black.opacity(0.16), radius: 8, y: 2)
        .padding(.bottom, 20).allowsHitTesting(false).transition(.opacity)
    }

    @ViewBuilder private func recordButton(prominent: Bool) -> some View {
        let state = controls.noteActivity
        let label = Label(state == .recording ? L("停止并保存") : state == .busy ? L("正在识别…") : L("记一条"),
                          systemImage: state == .recording ? "stop.fill" : "mic")
        if prominent { Button(action: record) { label }.buttonStyle(.borderedProminent).tint(blue).controlSize(.large).disabled(state == .busy || state == .blocked) }
        else { Button(action: record) { label }.tint(state == .recording ? .red : nil).disabled(state == .busy || state == .blocked) }
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(results ? L("“%@”", words) : NoteLabel.title(model.selected, today: model.today))
                .font(.system(size: 26, weight: .bold)).lineLimit(2).accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                Text(results ? searchStatus : [NoteLabel.weekday(model.selected), model.day.map { NoteLabel.count($0.entries.count) } ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(.secondary)
                if !words.isEmpty, model.target != nil { Button(L("返回搜索结果")) { model.clearTarget() }.buttonStyle(.link) }
            }
            if results, model.skipped > 0 {
                Text(model.skipped == 1 ? L("有 1 个文件读不出来，没有查找。") : L("有 %@ 个文件读不出来，没有查找。", String(model.skipped))).foregroundStyle(.orange)
            }
        }
    }
    private var searchStatus: String {
        if model.missing { return L("找不到保存位置") }
        if model.hits.isEmpty { return model.searching ? L("正在查找…") : L("没有找到") }
        if model.hits.count >= NoteSearch.limit { return L("只显示最近的 %@ 条", String(NoteSearch.limit)) }
        return model.hits.count == 1 ? L("找到 1 条") : L("找到 %@ 条", String(model.hits.count))
    }

    private var found: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(model.hits) { hit in
                Button { model.select(hit.date, hit: hit) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(NoteLabel.place(hit.date, today: model.today) + " · " + hit.time).font(.system(size: 12)).foregroundStyle(.secondary)
                        Text(NoteMarkdown.marked(AttributedString(hit.line), words)).font(.system(size: 14)).lineLimit(3).multilineTextAlignment(.leading)
                    }.padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var notes: some View {
        if model.missing {
            message(L("找不到保存位置"), model.folder.map(NotesModel.shown) ?? "") {
                Button(L("更改…")) { changeNotesFolder(model) }.disabled(controls.locked)
            }
        } else if model.unreadable {
            message(L("这个文件读不出来"), L("它不是 UTF-8 文字，Sayfall 不会改动它。")) { EmptyView() }
        } else if let day = model.day, !day.entries.isEmpty || !day.preface.isEmpty {
            if !day.preface.isEmpty { NoteBody(text: day.preface).padding(.horizontal, 14).padding(.bottom, 18) }
            ForEach(Array(day.entries.enumerated()), id: \.offset) { index, note in entry(index, note).id(index) }
        } else if model.selected == model.today {
            message(L("还没有记录"), controls.noteKey.map { L("在任何应用里按 %@ 说话，文字会出现在这里。", $0.name) } ?? L("点“记一条”说话，文字会出现在这里。")) {
                recordButton(prominent: true)
            }
        } else { message(L("这一天没有记录"), "") { EmptyView() } }
    }
    private func message(_ title: String, _ detail: String, @ViewBuilder button: () -> some View) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 16, weight: .semibold))
            if !detail.isEmpty { Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            button().padding(.top, 6)
        }.frame(maxWidth: .infinity).padding(.top, 60)
    }

    private func entry(_ index: Int, _ note: NoteDay.Entry) -> some View {
        let editing = model.editing == index, active = (hovered == index || focused == index) && !editing
        let tasks = !editing && note.body.contains("[") && NoteMarkdown.blocks(note.body).contains { if case .task = $0 { return true } else { return false } }
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(note.time).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit().frame(width: 60, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                if note.incomplete {
                    Text(L("不完整")).font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                } else if let label = note.label { Text(label).font(.system(size: 12)).foregroundStyle(.secondary) }
                if editing {
                    NoteEditor(model: model, index: index)
                        .padding(.horizontal, 9).padding(.vertical, 7)
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(blue, lineWidth: 2))
                        // The first line stays beside the time, as it was before the click.
                        .alignmentGuide(.firstTextBaseline) { $0[.top] + 7 + NSFont.systemFont(ofSize: 14.5).ascender }
                        .padding(.leading, -11).padding(.bottom, -8).padding(.top, note.label == nil ? -8 : 0)
                    // The card with the choices is at the top of the page and may be out of sight.
                    Text(model.problem.map(reason) ?? L("回车保存 · ⇧ 回车换行 · Esc 放弃")).font(.system(size: 11))
                        .foregroundStyle(model.problem == nil ? Color.secondary : .orange).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
                } else {
                    NoteBody(text: note.body, query: model.target?.index == index ? words : "", busy: model.ticking) { model.tick(index, line: $0, done: $1) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(active || model.target?.index == index ? Color.primary.opacity(0.045) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay { if focused == index, !editing { RoundedRectangle(cornerRadius: 8).stroke(blue.opacity(0.7), lineWidth: 1.5) } }
        .overlay(alignment: .topTrailing) {
            if active {
                HStack(spacing: 0) {
                    tool("doc.on.doc", L("复制")) { copy(note) }
                    tool("trash", L("删除")) { ask(index) }
                }
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.primary.opacity(0.14)))
                .padding(8)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .global) { model.edit(index, at: $0) }
        .onHover { if $0 { hovered = index } else if hovered == index { hovered = nil } }
        .focusable(!editing, interactions: .edit)
        .focusEffectDisabled()
        .focused($focused, equals: index)
        // These also see the keys typed in the field of this note, which belong to the text. Holding Return must not
        // open the note again right after it was saved.
        .onKeyPress(keys: [.return, "\u{3}"], phases: .down) { _ in own(index) { model.edit(index) } }
        .onKeyPress(keys: [.delete, .deleteForward, "\u{7F}"], phases: .down) { _ in own(index) { ask(index) } }
        .onKeyPress(.escape) { own(index) { focused = nil } }
        .contextMenu {
            if !editing {
                Button(L("修改")) { model.edit(index) }
                Button(L("复制")) { copy(note) }
                if note.incomplete { Button(L("标为完整")) { model.complete(index) } }
                Divider()
                Button(L("删除")) { ask(index) }
            }
        }
        .accessibilityElement(children: editing || tasks ? .contain : .combine)
        .accessibilityActions {
            if !editing {
                Button(L("修改")) { model.edit(index) }
                Button(L("复制")) { copy(note) }
                Button(L("删除")) { ask(index) }
            }
        }
    }
    private func own(_ index: Int, _ action: () -> Void) -> KeyPress.Result {
        guard model.editing != index, focused == index else { return .ignored }
        action()
        return .handled
    }
    private func ask(_ index: Int) { if model.editing != index { asking = index } }
    private func tool(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 12)).frame(width: 30, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(name).accessibilityLabel(name)
    }

    private func copy(_ note: NoteDay.Entry) { model.copied(copyText(note.body)) }

    @ViewBuilder private var confirmation: some View {
        if let index = asking, let day = model.day, day.entries.indices.contains(index) {
            deletion(day.entries[index], "", stay: L("取消"), cancel: { asking = nil }) { asking = nil; model.remove(index) }
        } else { Color.clear.frame(width: 1, height: 1).onAppear { asking = nil } }
    }
    @ViewBuilder private var emptied: some View {
        if let index = model.editing, let day = model.day, day.entries.indices.contains(index) {
            deletion(day.entries[index], L("内容已经清空，下面是原来的文字。"), stay: L("继续编辑"), cancel: { model.keepEmptied() }) { model.removeEmptied() }
        }
    }
    /// Return and Esc both keep the note. Deleting takes a click.
    private func deletion(_ note: NoteDay.Entry, _ detail: String, stay: String, cancel: @escaping () -> Void, delete: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("删除这一条？")).font(.headline)
            if !detail.isEmpty { Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.time).foregroundStyle(.secondary)
                    Text(note.body).textSelection(.enabled)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .frame(maxHeight: 260).fixedSize(horizontal: false, vertical: true)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
            HStack {
                Spacer()
                Button(L("删除"), role: .destructive, action: delete)
                Button(stay, action: cancel).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 400)
        .background { Button("", action: cancel).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    private var undo: some View {
        HStack {
            Text(model.removed.count == 1 ? L("已删除 1 条") : L("已删除 %@ 条", String(model.removed.count)))
            Spacer()
            Button(L("撤销")) { model.undo() }.buttonStyle(.plain).foregroundStyle(blue).fontWeight(.semibold)
        }
        .padding(.horizontal, 18).frame(height: 40)
        .background(Color(nsColor: .controlBackgroundColor)).overlay(alignment: .top) { Divider() }
    }

    // MARK: What needs the user

    private func reason(_ failure: NoteFailure) -> String {
        switch failure {
        case .folder: return L("找不到保存位置。")
        case .unreadable: return L("当天的文件读不出来。")
        case .changed: return L("文件被其他软件改过。")
        case .unclosed: return L("文字里有没写完的代码块，后面的内容会被当成代码。")
        case .heading: return L("“## 时:分”这样的一行会变成新的一条。请修改这一行，或在前面加反斜杠。")
        case .blank: return L("内容为空，已保留原文")
        case .write: return L("文件写不进去。请检查磁盘空间和文件夹权限。")
        case .unsure: return L("不确定是否已存上，请对照文件。")
        case .copy: return L("复制失败")
        }
    }

    private func card(_ title: String, _ detail: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            content()
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.6)))
        .padding(.bottom, 16)
    }

    @ViewBuilder private func draft(_ draft: NoteDraft) -> some View {
        if case .failed(let failure) = draft.state {
            let elsewhere = draft.folder != model.folder
            let origin = draft.origin == .edited ? L("这是修改后的文字，原来那条没有变动。")
                : draft.origin == .deleted ? L("删除的内容没有放回原位。") : ""
            card(failure == .unsure ? L("1 条可能没有存上") : L("1 条没有存上"),
                 [reason(failure), origin, L("退出 Sayfall 后，这条内容会丢失。")].filter { !$0.isEmpty }.joined(separator: [.hans, .hant, .ja].contains(L10n.current) ? "" : " ")) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text((draft.date == model.today ? "" : NoteLabel.place(draft.date, today: model.today) + " ") + draft.note.time)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Text(draft.note.body).font(.system(size: 14)).lineLimit(6).textSelection(.enabled)
                }
                HStack {
                    if draft.asks { Button(L("加到末尾")) { model.retry(draft.id, force: true) }.buttonStyle(.borderedProminent).tint(blue) }
                    else { Button(L("重试")) { model.retry(draft.id) }.buttonStyle(.borderedProminent).tint(blue) }
                    if failure == .folder, elsewhere { Button(L("存到现在的位置")) { model.retry(draft.id, here: true) } }
                    Button(L("复制")) { model.copied(copyText(draft.note.body)) }
                    Button(L("放弃")) { model.discard(draft.id) }
                }.controlSize(.small)
            }
        }
    }

    @ViewBuilder private var problem: some View {
        if let failure = model.problem {
            card(failure == .changed ? L("文件被其他软件改过") : L("修改没有存上"),
                 failure == .changed ? L("你的修改还没有存上，文件没有变动。重新载入后，请再选一次要改的那条。") : reason(failure)) {
                HStack {
                    if failure == .changed { Button(L("重新载入")) { model.reload() }.buttonStyle(.borderedProminent).tint(blue) }
                    else { Button(L("重试")) { model.submit() }.buttonStyle(.borderedProminent).tint(blue) }
                    Button(L("复制我的文字")) { model.copied(copyText(model.text)) }
                    if failure != .changed { Button(L("放弃修改")) { model.cancelEdit() } }
                }.controlSize(.small)
            }
        }
        if let failure = model.notice {
            card(failure == .copy ? L("复制失败") : L("没有改动"), failure == .copy ? L("请再试一次。") : failure == .changed ? L("文件被其他软件改过，已重新载入。请再选一次要改的那条。") : reason(failure)) {
                Button(L("好")) { model.notice = nil }.controlSize(.small)
            }
        }
    }
}

private struct NoteBody: View {
    let text: String
    var query = ""
    var busy = false
    var tick: (_ line: Int, _ done: Bool) -> Void = { _, _ in }
    private func line(_ text: String) -> Text { Text(NoteMarkdown.marked(NoteMarkdown.inline(text), query)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(NoteMarkdown.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let text): line(text).font(.system(size: [20, 17, 15][min(level, 3) - 1], weight: .bold))
                case .bullet(let depth, let text): item("•", depth, text)
                case .number(let depth, let number, let text): item(number, depth, text)
                case .text(let text): line(text)
                case .code(let text): Text(text).font(.system(size: 12.5, design: .monospaced)).padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                case .quote(let lines):
                    VStack(alignment: .leading, spacing: 4) { ForEach(Array(lines.enumerated()), id: \.offset) { line($1) } }
                        .foregroundStyle(.secondary).padding(.leading, 12)
                        .overlay(alignment: .leading) { Capsule().fill(Color.primary.opacity(0.2)).frame(width: 3) }
                case .rule: Rectangle().fill(Color.primary.opacity(0.15)).frame(height: 1).padding(.vertical, 8).accessibilityHidden(true)
                case .task(let depth, let done, let text, let at): task(depth, done, text, at)
                case .space: Color.clear.frame(height: 5)
                }
            }
        }
        .font(.system(size: 14.5)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func item(_ mark: String, _ depth: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(mark).monospacedDigit().frame(minWidth: 12, alignment: .trailing)
            line(text)
        }.padding(.leading, CGFloat(depth) * 18)
    }
    private func task(_ depth: Int, _ done: Bool, _ text: String, _ at: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Button { tick(at, done) } label: {
                Image(systemName: done ? "checkmark.square.fill" : "square").font(.system(size: 14))
                    .foregroundStyle(done ? blue : Color.secondary).frame(minWidth: 12).contentShape(Rectangle().inset(by: -4))
            }
            .buttonStyle(.plain).disabled(busy)
            .accessibilityLabel(String(NoteMarkdown.inline(text).characters)).accessibilityValue(done ? L("已完成") : L("未完成"))
            .accessibilityAddTraits(.isToggle)
            line(text).foregroundStyle(done ? Color.secondary : Color.primary)
        }.padding(.leading, CGFloat(depth) * 18)
    }
}

/// Plain Markdown text without automatic quotes and dashes. Return and ⌘S save, so does a click elsewhere.
struct NoteEditor: NSViewRepresentable {
    @ObservedObject var model: NotesModel
    let index: Int

    final class Field: NSTextView {
        weak var model: NotesModel?
        var index = 0
        private var shift = false, held = false, composing = false

        // The input method takes its keys first. What is left arrives below as a command.
        override func keyDown(with event: NSEvent) {
            shift = event.modifierFlags.contains(.shift)
            held = event.isARepeat
            composing = hasMarkedText()
            super.keyDown(with: event)
            shift = false; held = false; composing = false
        }
        /// The key that ends a composition does nothing else, and the one that opened the note does not save it.
        override func insertNewline(_ sender: Any?) {
            if composing { return }
            if shift { insertText("\n", replacementRange: selectedRange()) } else if !held { model?.submit() }
        }
        override func insertLineBreak(_ sender: Any?) { if !composing { insertText("\n", replacementRange: selectedRange()) } }
        override func cancelOperation(_ sender: Any?) { if !composing { model?.cancelEdit() } }
        /// Puts text that is still being composed into the note.
        func settle() {
            guard hasMarkedText() else { return }
            unmarkText()
            inputContext?.discardMarkedText()
            if let model, model.editing == index, model.text != string { model.typed(string) }
        }
        override func resignFirstResponder() -> Bool {
            settle()
            guard super.resignFirstResponder() else { return false }
            model?.left(index)
            return true
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, window.firstResponder !== self else { return }
                window.makeFirstResponder(self)
                var at = (self.string as NSString).length
                if let click = self.model?.clicked, let height = window.contentView?.frame.height {
                    let point = self.convert(NSPoint(x: click.x, y: height - click.y), from: nil)
                    if self.bounds.insetBy(dx: 0, dy: -8).contains(point) { at = self.characterIndexForInsertion(at: point) }
                }
                self.model?.clicked = nil
                self.setSelectedRange(NSRange(location: at, length: 0))
            }
        }
        /// Marks the line that keeps the note from being saved and goes to it.
        func point(to line: Int?) {
            let text = string as NSString, all = NSRange(location: 0, length: text.length)
            layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
            guard let line else { return }
            var range = text.lineRange(for: NSRange(location: 0, length: 0))
            for _ in 0..<line where NSMaxRange(range) < text.length { range = text.lineRange(for: NSRange(location: NSMaxRange(range), length: 0)) }
            layoutManager?.addTemporaryAttribute(.backgroundColor, value: NSColor.systemOrange.withAlphaComponent(0.25), forCharacterRange: range)
            var end = NSMaxRange(range)
            if end > range.location, text.character(at: end - 1) == 10 { end -= 1 }
            setSelectedRange(NSRange(location: end, length: 0))
            scrollRangeToVisible(NSRange(location: end, length: 0))
        }
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: NotesModel
        let undo = UndoManager()
        var flaw: Int?
        init(_ model: NotesModel) { self.model = model }
        // Its own, so ⌘Z never reaches into an earlier edit.
        func undoManager(for view: NSTextView) -> UndoManager? { undo }
        func textDidChange(_ notification: Notification) {
            guard let field = notification.object as? Field, model.editing == field.index else { return }
            model.typed(field.string)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(model) }

    static let style: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        return style
    }()
    func makeNSView(context: Context) -> Field {
        let field = Field(frame: NSRect(x: 0, y: 0, width: 400, height: 20))
        _ = field.layoutManager // The same layout engine as the measurement below.
        field.delegate = context.coordinator
        field.isRichText = false
        field.allowsUndo = true
        field.drawsBackground = false
        field.isAutomaticQuoteSubstitutionEnabled = false
        field.isAutomaticDashSubstitutionEnabled = false
        field.isAutomaticTextReplacementEnabled = false
        field.isAutomaticSpellingCorrectionEnabled = false
        field.isAutomaticLinkDetectionEnabled = false
        field.isAutomaticDataDetectionEnabled = false
        field.smartInsertDeleteEnabled = false
        field.textContainerInset = .zero
        field.textContainer?.lineFragmentPadding = 0
        field.font = .systemFont(ofSize: 14.5)
        field.textColor = .labelColor
        field.defaultParagraphStyle = Self.style
        field.typingAttributes = [.font: NSFont.systemFont(ofSize: 14.5), .foregroundColor: NSColor.labelColor, .paragraphStyle: Self.style]
        field.setAccessibilityLabel(L("修改"))
        fill(field, model.text)
        return field
    }
    private func fill(_ field: Field, _ text: String) {
        field.string = text
        field.textStorage?.addAttribute(.paragraphStyle, value: Self.style, range: NSRange(location: 0, length: (text as NSString).length))
    }
    func updateNSView(_ field: Field, context: Context) {
        field.model = model
        field.index = index
        // Closing: the text may already be that of another note.
        guard model.editing == index else { return }
        model.compose = { [weak field] in field?.settle() }
        if field.string != model.text, !field.hasMarkedText() { fill(field, model.text) }
        let flaw = model.problem == nil ? nil : model.flaw
        if flaw != context.coordinator.flaw { context.coordinator.flaw = flaw; field.point(to: flaw) }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: Field, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max(80, $0) : 500 } ?? 500
        // SwiftUI asks about several widths. The field must not take over any of them, or its lines
        // end where the last question did and run out of the frame. So a copy is measured.
        let text = NSMutableAttributedString(attributedString: field.attributedString())
        if text.length == 0 || text.string.hasSuffix("\n") { text.append(NSAttributedString(string: " ", attributes: field.typingAttributes)) }
        let storage = NSTextStorage(attributedString: text), layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: max(20, ceil(layout.usedRect(for: container).height)))
    }
}

// MARK: The first time

struct NotesIntro: View {
    let key: String
    let trusted: Bool
    @State var folder: URL
    /// False when the folder cannot be used.
    let start: (URL) -> Bool
    let cancel: () -> Void
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("开始使用笔记")).font(.title3.bold())
            Text(L("按 %@ 说话，文字会存进当天的文档，不会粘贴到其他应用。录音不保存。", key)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                Text(NotesModel.shown(folder)).lineLimit(1).truncationMode(.middle).help(folder.path)
                Spacer(minLength: 0)
                Button(L("更改…")) { if let next = pickNotesFolder(folder, message: "") { folder = next; failed = false } }
            }
            .padding(12).background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
            Text(L("文件没有加密。如果选择会同步的文件夹，内容也会上传到对应的云服务。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !trusted {
                Text(L("没有开启辅助功能权限时也能记，但 Sayfall 无法识别密码框，请不要在输入密码时使用。"))
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if failed { Text(L("无法使用这个文件夹，请换一个。")).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button(L("暂不使用"), action: cancel).keyboardShortcut(.cancelAction)
                Button(L("开始使用")) { failed = !start(folder) }.keyboardShortcut(.defaultAction)
            }.padding(.top, 4)
        }.padding(24).frame(width: 440)
    }
}

func pickNotesFolder(_ current: URL?, message: String) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.message = message
    panel.prompt = L("选择")
    panel.directoryURL = current.map { NoteFiles.isFolder($0) ? $0 : $0.deletingLastPathComponent() }
    return panel.runModal() == .OK ? panel.url : nil
}

/// Says what happens to the old files before anything is chosen.
func changeNotesFolder(_ model: NotesModel) {
    let next = pickNotesFolder(model.folder, message: L("已有的文档留在原来的位置。笔记和搜索只显示新位置里的内容。文件没有加密，会同步的文件夹会上传内容。"))
    guard let next, next != model.folder else { return }
    model.move(to: next) { done in
        guard !done else { return }
        let alert = NSAlert()
        alert.messageText = L("修改没有存上")
        alert.informativeText = L("请先在笔记窗口里处理正在修改的内容，再更换位置。")
        alert.runModal()
    }
}
