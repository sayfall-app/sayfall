import SwiftUI
import UniformTypeIdentifiers

/// How a transcript is named in lists and headings.
enum TranscriptLabel {
    static func length(_ samples: Int) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: L10n.current.rawValue)
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = samples >= 3600 * AudioReader.rate ? [.hour, .minute] : [.minute, .second]
        return formatter.string(from: Double(max(1, samples / AudioReader.rate))) ?? ""
    }
    static func added(_ date: Date, now: Date) -> String {
        let day = NoteDate.day(date), today = NoteDate.day(now)
        guard day == today else { return NoteLabel.place(day, today: today) }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return NoteLabel.place(day, today: today) + String(format: " %02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

struct TranscribeView: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var model: TranscribeModel
    @ObservedObject var online: OnlineSettings
    let summaries: SummaryModel
    let settings: (InputControls.Page) -> Void
    var list: Binding<Bool> = .constant(true)
    var inset: CGFloat = 10
    /// Leaves room for the buttons above the page.
    private var top: CGFloat { list.wrappedValue ? 28 : 46 }
    @State private var targeted = false
    @State private var asking: Transcript?
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: 0) {
            if list.wrappedValue {
                files.frame(width: 212).background(Color.primary.opacity(0.045)).background(Color(nsColor: .windowBackgroundColor))
                Divider()
            }
            Group { if let one = model.current { TranscriptPage(controls: controls, model: model, summaries: summaries, online: online, one: one, settings: settings, top: top) { asking = one }.id(one.id) } else { new } }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .textBackgroundColor))
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 4) {
                ListToggle(shown: list)
                if !list.wrappedValue { adding }
            }.padding(.leading, inset).padding(.top, 3)
        }
        .overlay { if targeted { RoundedRectangle(cornerRadius: 8).stroke(blue, lineWidth: 3).padding(2).allowsHitTesting(false) } }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            if !files.isEmpty { model.add(files) }
            return !files.isEmpty
        } isTargeted: { targeted = $0 }
        .sheet(item: $asking) { one in deletion(one) }
        .background { Button("") { reveal(list) { typing = true } }.keyboardShortcut("f").opacity(0).accessibilityHidden(true) }
    }

    // MARK: The list

    private var adding: some View {
        Button { model.selected = nil } label: {
            Image(systemName: "plus").font(.system(size: 15)).frame(width: 28, height: 24)
                .background(Color.primary.opacity(model.selected == nil ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(L("新建转录")).accessibilityLabel(L("新建转录")).accessibilityAddTraits(model.selected == nil ? .isSelected : [])
    }
    private var files: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                adding
            }
            .padding(.horizontal, 10).padding(.top, 3).frame(height: 44, alignment: .top)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("搜索"), text: $model.query).textFieldStyle(.plain).focused($typing).onExitCommand { model.query = "" }
                if !model.query.isEmpty {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L("清除搜索"))
                }
            }
            .padding(.horizontal, 9).frame(height: 28)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 10).padding(.bottom, 10)
            let shown = model.shown
            if shown.isEmpty, !model.items.isEmpty {
                Text(model.searching ? L("正在查找…") : L("没有找到")).font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 6)
            }
            ScrollView { LazyVStack(spacing: 2) { ForEach(shown, content: row) }.padding(.horizontal, 8).padding(.bottom, 8) }
            if model.unreadable > 0 {
                Text(L("有 %@ 份读不出来，文件已保留。", String(model.unreadable))).font(.system(size: 11)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true).padding(14)
            }
        }
    }
    private func row(_ one: Transcript) -> some View {
        let selected = one.id == model.selected, running = one.status == .running
        let (text, warns) = status(one)
        return Button { model.selected = one.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(one.name).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
                if running { bar(one, selected ? .white : blue, 4) }
                Text(text).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(selected ? Color.white.opacity(0.85) : warns ? .orange : .secondary)
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? selectedItem : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(one.name)
        .accessibilityLabel(one.name + ", " + text).accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu { Button(L("删除…")) { asking = one } }
    }
    private func status(_ one: Transcript) -> (String, Bool) {
        let day = TranscriptLabel.added(one.added, now: model.clock())
        if model.unsaved.contains(one.id) { return (L("没有存上"), true) }
        switch one.status {
        case .queued: return (L("等待中"), false)
        case .waiting: return (L("待开始"), true)
        case .running: return ((one.complete ? L("正在整理断句") : L("正在转录")) + " · " + Transcript.time(one.position) + " / " + Transcript.time(one.length), false)
        case .stopped: return (L("没有转完"), true)
        case .failed: return (day + " · " + L("读不出来"), true)
        case .done: return (day + " · " + TranscriptLabel.length(one.length), false)
        }
    }
    private func bar(_ one: Transcript, _ color: Color, _ height: CGFloat) -> some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.25))
                Capsule().fill(color).frame(width: space.size.width * (one.length > 0 ? min(1, Double(one.position) / Double(one.length)) : 0))
            }
        }.frame(height: height).accessibilityHidden(true)
    }

    // MARK: New

    private var new: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("新建转录")).font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
                TranscriptNotice(model: model, settings: settings)
                if online.listener != nil { EmptyView() } else if !controls.transcribeModel.available {
                    transcriptCard(L("转录需要先下载识别模型。")) { Button(L("打开“模型”页")) { settings(.models) }.buttonStyle(.borderedProminent).tint(blue) }
                } else if controls.transcribeModel.usesWhisper {
                    transcriptCard(L("现在用的是 %@。中英文混着说时可能漏句，建议换成 Qwen3-ASR。", controls.transcribeModel.title)) { Button(L("更换模型…")) { settings(.transcripts) } }
                }
                VStack(spacing: 10) {
                    Text(L("把音频或视频拖到这里，马上开始")).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center)
                    Text(L("可以一次拖多个") + " · m4a, mp3, wav, flac, mp4").foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button(L("选择文件…"), action: choose).buttonStyle(.borderedProminent).tint(blue).padding(.top, 6)
                    if let service = online.listener {
                        HStack(spacing: 10) {
                            Text(L("将由 %@ 转录", service.name)).foregroundStyle(.secondary)
                            Button(L("更换…")) { settings(.transcripts) }.buttonStyle(.link)
                        }.padding(.top, 4)
                    }
                }
                .padding(20).frame(maxWidth: .infinity, minHeight: 190)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(targeted ? blue : Color.primary.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, top).padding(.bottom, 24)
        }
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.audio, .movie]
        panel.prompt = L("转录")
        if panel.runModal() == .OK { model.add(panel.urls) }
    }

    /// Return and Esc both keep it. Deleting takes a click.
    private func deletion(_ one: Transcript) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("删除“%@”的文字？", one.name)).font(.headline).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Text(L("删除后不能恢复，AI 总结也会一起删除。原来的音频和已导出的文件不受影响。")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("删除"), role: .destructive) { asking = nil; model.remove(one.id) }
                Button(L("取消")) { asking = nil }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 400)
        .background { Button("") { asking = nil }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }
}

/// One transcript and its summary. All buttons are at the top.
struct TranscriptPage: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var model: TranscribeModel
    @ObservedObject var summaries: SummaryModel
    @ObservedObject var online: OnlineSettings
    let one: Transcript
    let settings: (InputControls.Page) -> Void
    var top: CGFloat = 28
    let delete: () -> Void
    enum Tab { case text, summary }
    @State private var tab = Tab.text
    @State private var copied = 0
    @State private var clearing = false
    @State private var keying = false

    private var finished: Bool { (one.status != .running && one.status != .queued || one.complete) && !one.blocks.isEmpty }
    private var tabs: Bool { !one.blocks.isEmpty }
    /// Other languages have a different word for the text processing mode of the same name.
    private var textName: String { L10n.current == .hans ? "原文" : L("转录原文") }
    /// The one on the page. While a new one is asked for, the old one is out of sight.
    private var summary: Summary? { tab == .summary && !summaries.renewing.contains(one.id) ? summaries.summary(one.id) : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(one.name).font(.system(size: 20, weight: .bold)).lineLimit(2).truncationMode(.middle).textSelection(.enabled).help(one.name).accessibilityAddTraits(.isHeader)
                        Text([TranscriptLabel.added(one.added, now: model.clock()), one.length > 0 ? TranscriptLabel.length(one.length) : nil].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    tools
                }
                if tabs {
                    Picker("", selection: $tab) {
                        Text(textName).tag(Tab.text)
                        Text(L("AI 总结")).tag(Tab.summary)
                    }.pickerStyle(.segmented).controlSize(.large).labelsHidden().frame(minWidth: 190).fixedSize().accessibilityLabel(textName + ", " + L("AI 总结"))
                }
                if tabs, tab == .summary { SummaryHead(model: summaries, online: online, one: one, settings: settings) } else { progress }
            }
            // As wide as the text below, so the buttons stay in the corner of the window.
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, top).padding(.bottom, 12)
            if tabs {
                Divider()
                // Both stay, so each keeps its place.
                ZStack {
                    TranscriptText(model: model, one: one, summaries: summaries, jump: summaries.jump).opacity(tab == .text ? 1 : 0).allowsHitTesting(tab == .text).accessibilityHidden(tab != .text)
                    SummaryBody(model: summaries, online: online, one: one, settings: settings, show: show)
                        .opacity(tab == .summary ? 1 : 0).allowsHitTesting(tab == .summary).accessibilityHidden(tab != .summary)
                }.frame(minHeight: 80)
            } else {
                if one.status == .done, model.texts[one.id] != nil { Text(L("没有识别出文字。")).foregroundStyle(.secondary).padding(.horizontal, 24) }
                Spacer(minLength: 0)
            }
        }
        .onAppear { summaries.open(one.id) }
        .sheet(isPresented: $keying) { if let service = one.service { KeySheet(online: online, service: service) } }
        .onChange(of: tab) { summaries.open(one.id) }
        .alert(L("删除这份总结？"), isPresented: $clearing) {
            Button(L("删除"), role: .destructive) { summaries.remove(one.id) }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("转录的文字不受影响。")) }
    }

    private var working: String {
        let place = Transcript.time(one.position) + " / " + Transcript.time(one.length)
        // Only this Mac waits for dictation. Which model it is stays in the record and off the page.
        let how = one.service == nil ? L("听写时暂停后续处理") : nil
        return (one.complete ? [L("正在整理断句")] : [place, how].compactMap { $0 }).joined(separator: " · ") + " · " + L("文字会自动保存")
    }
    @ViewBuilder private var progress: some View {
        if one.status == .running || one.status == .queued {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    if one.status == .running {
                        GeometryReader { space in
                            ZStack(alignment: .leading) {
                                Capsule().fill(blue.opacity(0.25))
                                Capsule().fill(blue).frame(width: space.size.width * (one.length > 0 ? min(1, Double(one.position) / Double(one.length)) : 0))
                            }
                        }.frame(height: 5).accessibilityHidden(true)
                        Text(working)
                            .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else { state(one) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button(one.status == .queued && one.position == 0 ? L("取消") : L("停止")) { model.stop(one.id) }
            }
        }
        if one.status != .queued { state(one) }
        if model.review?.id == one.id { ReviewCard(model: model) }
        TranscriptNotice(model: model, settings: settings)
    }

    // MARK: Copy, export and delete

    @ViewBuilder private var tools: some View {
        let canCopy = tab == .summary && tabs ? summary != nil : finished
        HStack(spacing: 4) {
            if canCopy {
                let name = tab == .summary ? L("复制总结") : L("复制原文")
                Button(action: copy) { Image(systemName: copied > 0 ? "checkmark" : "doc.on.doc").foregroundStyle(copied > 0 ? Color.green : .primary).frame(width: 28, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.borderless).help(name).accessibilityLabel(copied > 0 ? L("已复制") : name)
            }
            if tab == .text || !tabs {
                if one.status != .running, one.status != .queued || finished {
                    menu {
                        if finished { Button(L("导出…")) { export() } }
                        if finished, one.status == .stopped, one.service != nil, !model.unsaved.contains(one.id) { Button(L("到这里为止")) { model.leave(one.id) } }
                        if finished { Divider() }
                        if one.status != .queued { Button(L("删除…"), role: .destructive, action: delete) }
                    }
                } else if finished { menu { Button(L("导出…")) { export() } } }
            } else if summary != nil {
                menu {
                    Button(L("导出总结…")) { export() }
                    if summaries.unsaved[one.id] == nil { Button(L("重新生成…")) { summaries.renewing.insert(one.id) }.disabled(summaries.job?.request.id == one.id) }
                    Divider()
                    Button(L("删除总结…"), role: .destructive) { clearing = true }
                }
            }
        }
    }
    private func menu(@ViewBuilder _ items: () -> some View) -> some View {
        Menu(content: items) { Image(systemName: "ellipsis").frame(width: 28, height: 24).contentShape(Rectangle()) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(L("更多")).accessibilityLabel(L("更多"))
    }
    private func copy() {
        let text = summary.map { $0.written(name: one.name, markdown: false, times: false, stale: summaries.stale(one)) } ?? one.written(markdown: false, times: false)
        guard copyText(text) else { tab = .text; model.notice = .text(L("复制失败")); return }
        model.notice = nil
        copied += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied -= 1 }
    }
    private func export() {
        let one = one, stale = summaries.stale(one)
        let problem = summary.map { summary in
            TranscriptExport.run(one, L("%@ 总结", (one.name as NSString).deletingPathExtension)) { summary.written(name: one.name, markdown: $0, times: $1, stale: stale) }
        } ?? TranscriptExport.run(one)
        if let problem { tab = .text; model.notice = .text(problem) }
    }
    private func show(_ place: SummaryInput.Place) {
        tab = .text
        summaries.jump = place
    }

    @ViewBuilder private func state(_ one: Transcript) -> some View {
        let place = Transcript.time(one.position)
        let resume = { model.resume(one.id) }
        if model.unsaved.contains(one.id) {
            card(L("%@ 以后的文字还没有存上，磁盘可能满了。转录已暂停。", Transcript.time(model.lost(one.id)))) {
                main(L("重试")) { model.saveAgain(one.id) }
                Button(L("导出…")) { export() }
            }
        } else {
            switch one.status {
            case .queued:
                let ahead = model.ahead(one.id)
                Text(ahead == 0 ? L("马上开始。") : L("前面还有 %@ 个，轮到时自动开始。", String(ahead)))
            case .waiting:
                let others = model.waiting.count - 1
                card(L("上次退出时还没有开始。")) {
                    main(L("开始")) { model.start([one.id]) }
                    if others > 0 { Button(L("和另外 %@ 个一起开始", String(others))) { model.start(model.waiting.map(\.id)) } }
                }
            case .failed: Text(L("读不出声音。文件可能已损坏、受版权保护，或格式不支持。")).fixedSize(horizontal: false, vertical: true).modifier(TranscriptCard())
            case .stopped where model.review?.kind != .resume:
                switch one.reason {
                case .engine where one.trouble != nil && one.service != nil:
                    let problem = one.trouble!, service = one.service!, keyed = [.key, .noKey].contains(problem)
                    card(problem.stops(service)) {
                        // With the key that was refused, going on would only fail again.
                        if keyed, model.keyed[one.id] == online.changes { main(L("更换密钥…")) { keying = true } }
                        else {
                            main(L("继续转录"), resume)
                            if keyed { Button(L("更换密钥…")) { keying = true } }
                        }
                    }
                case .quit: card(L("上次退出时停在 %@。", place)) { main(L("继续"), resume) }
                case .model:
                    card(L("识别模型已改成 %@，这份录音暂停在 %@。", controls.transcribeModel.title, place)) {
                        main(L("用原来的模型继续"), resume)
                        Button(L("到这里为止")) { model.leave(one.id) }
                    }
                case .modelMissing where !controls.transcribeModel.available:
                    card(L("继续转录需要先下载识别模型。已转出的文字还在。")) { main(L("打开“模型”页")) { settings(.models) } }
                case .modelGone: card(L("原来的识别模型不在了，不能接着转。已转出的文字还在。")) { main(L("重新转录")) { model.again(one.id) } }
                case .audioMissing: card(L("原来的音频已移走或删除。文字还能看、复制和导出，不能重试识别。")) { Button(L("再找一次"), action: resume) }
                case .audioChanged: card(L("原来的音频已经变成另一个文件，不能接着转。已转出的文字还在。")) { main(L("重新转录")) { model.again(one.id) } }
                case .damaged: card(L("音频从 %@ 起读不出来，文件可能已损坏。", place)) { Button(L("重试"), action: resume) }
                case .engine: card(L("识别连续出错，停在 %@。可以稍后继续，或换一个识别模型。", place)) { main(L("继续"), resume) }
                case .disk: card(L("没有存上，请检查磁盘空间。")) { main(L("重试")) { model.saveAgain(one.id) } }
                default: card(L("只转到 %@，后面还没有转。", place)) { main(L("继续"), resume) }
                }
            default: EmptyView()
            }
            if one.status == .done, one.reason == .audioMissing { Text(L("原来的音频已移走或删除。文字还能看、复制和导出，不能重试识别。")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func main(_ title: String, _ action: @escaping () -> Void) -> some View { transcriptMain(title, action) }
    private func card(_ text: String, @ViewBuilder buttons: () -> some View) -> some View { transcriptCard(text, buttons: buttons) }
}

private func transcriptMain(_ title: String, _ action: @escaping () -> Void) -> some View { Button(title, action: action).buttonStyle(.borderedProminent).tint(blue) }
private func transcriptCard(_ text: String, @ViewBuilder buttons: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        Text(text).fixedSize(horizontal: false, vertical: true)
        HStack { buttons() }
    }.modifier(TranscriptCard())
}

/// What the last action came to.
private struct TranscriptNotice: View {
    @ObservedObject var model: TranscribeModel
    let settings: (InputControls.Page) -> Void

    var body: some View {
        switch model.notice {
        case .off?: transcriptCard(L("词库现在是关着的。打开后才能加入词条。")) { transcriptMain(L("打开“词库”设置")) { settings(.writing) } }
        case .text(let text)?: transcriptCard(text) { Button(L("好")) { model.notice = nil } }
        case .saved(let count)?:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
                Text(L("已保存，这份改了 %@ 处。", String(count))).foregroundStyle(.secondary)
            }
        case .kept(let word)?:
            transcriptCard(word.isEmpty ? L("这份的修改没有存上。") : L("“%@”已加入词库，但这份的修改没有存上。", word)) { transcriptMain(L("重试")) { if let id = model.selected { model.applyAgain(id) } } }
        case .delete?: transcriptCard(L("没有删掉，请再试一次。")) { Button(L("好")) { model.notice = nil } }
        case nil: EmptyView()
        }
    }

}

struct TranscriptCard: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.6)))
    }
}

/// Every place that will change, before anything does.
private struct ReviewCard: View {
    @ObservedObject var model: TranscribeModel
    @FocusState private var writing: Bool

    private func row(_ one: Transcript.Change) -> some View {
        let old = Text(one.old).strikethrough().foregroundStyle(.secondary), new = Text(one.new).bold()
        let line = Text("\(Text(one.before))\(old) \(new)\(Text(one.after))")
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(Transcript.time(one.from)).foregroundStyle(.secondary).monospacedDigit()
            line.fixedSize(horizontal: false, vertical: true).accessibilityLabel(one.before + one.old + one.after + ", " + one.new)
        }.font(.system(size: 12.5))
    }

    var body: some View {
        if let review = model.review {
            let count = String(review.changes.count), adds = review.kind == .add
            let ready = !adds || !review.phrase.written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            VStack(alignment: .leading, spacing: 8) {
                // One row if it fits. Long words and other languages put the buttons at the end.
                let wide = adds && review.phrase.heard.count < 8 && [.hans, .hant, .ja].contains(L10n.current)
                let buttons = HStack {
                    Button(L("取消")) { model.review = nil }.keyboardShortcut(.cancelAction)
                    Button(adds ? L("加入词库") : review.kind == .resume ? L("继续") : L("套用")) { model.confirm() }
                        .buttonStyle(.borderedProminent).tint(blue).keyboardShortcut(.defaultAction).disabled(!ready)
                }.fixedSize()
                HStack {
                    if adds {
                        Text(L("把“%@”改成", review.phrase.heard)).lineLimit(2)
                        TextField(L("正确写法"), text: Binding(get: { model.review?.phrase.written ?? "" }, set: { model.write($0) }))
                            .textFieldStyle(.roundedBorder).frame(minWidth: 80, maxWidth: 160).focused($writing).onAppear { writing = true }
                    } else {
                        Text(review.kind == .resume ? L("词库改过了。继续之前，已转出的文字要改 %@ 处。", count) : L("按现在的词库，这份要改 %@ 处。", count))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if wide { buttons }
                }
                if review.moved { Text(L("内容有变化，请再看一遍。")).foregroundStyle(.orange) }
                if let problem = review.problem { Text(problem).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                if adds { Text(L("这份将修改 %@ 处", count)).font(.system(size: 13, weight: .semibold)) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(review.changes, content: row)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: min(130, CGFloat(review.changes.count) * 20 + 2))
                if adds { Text(L("以后的听写和转录也会这样改。有一处不该改，就点取消。")).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                if !wide { HStack { Spacer(); buttons } }
            }.modifier(TranscriptCard())
        }
    }
}

// MARK: The text

/// One text field for the whole transcript, so any part can be selected. Only what changed is replaced.
struct TranscriptText: NSViewRepresentable {
    @ObservedObject var model: TranscribeModel
    let one: Transcript
    let summaries: SummaryModel
    /// Given as a value, or nothing here would change when a time is clicked.
    let jump: SummaryInput.Place?

    final class Field: NSTextView {
        weak var owner: Coordinator?
        override func menu(for event: NSEvent) -> NSMenu? {
            _ = super.menu(for: event) // Selects the word under the pointer.
            return owner?.menu()
        }
    }
    /// Lines wrap anew when the width changes, and the system then moves the text a little. At the beginning it stays there.
    final class Scroll: NSScrollView {
        override func setFrameSize(_ size: NSSize) {
            let start = contentView.bounds.minY <= 0
            super.setFrameSize(size)
            guard start else { return }
            if let field = documentView as? NSTextView, let container = field.textContainer { field.layoutManager?.ensureLayout(for: container) }
            guard contentView.bounds.minY != 0 else { return }
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
        }
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: TranscribeModel
        var id = UUID()
        weak var field: Field?
        private var blocks: [Transcript.Block] = [], terms: [Phrase] = [], retrying: [TranscribeModel.Place] = []
        private(set) var rows: [TranscriptRow] = []
        /// Each row in the field, and where its text starts there.
        private(set) var spots: [(range: NSRange, text: Int)] = []
        private var drawn: [NSAttributedString] = []
        init(_ model: TranscribeModel) { self.model = model }

        func update(_ one: Transcript, retrying now: [TranscribeModel.Place]) {
            guard let field, let storage = field.textStorage, one.blocks != blocks || one.terms != terms || now != retrying else { return }
            blocks = one.blocks; terms = one.terms; retrying = now
            let next = one.rows(), pieces = next.map(draw)
            let same = zip(drawn, pieces).prefix { $0 == $1 }.count
            let tail = min(drawn.count, pieces.count) - same
            let end = zip(drawn.reversed(), pieces.reversed()).prefix { $0 == $1 }.count
            let kept = min(end, tail)
            let from = same < spots.count ? spots[same].range.location : storage.length
            let to = kept > 0 ? spots[spots.count - kept].range.location : storage.length
            let text = NSMutableAttributedString()
            pieces[same..<(pieces.count - kept)].forEach(text.append)
            let scroll = field.enclosingScrollView, bottom = scroll.map { $0.contentView.bounds.maxY >= field.frame.maxY - 40 } ?? false, first = drawn.isEmpty
            storage.beginEditing()
            storage.replaceCharacters(in: NSRange(location: from, length: to - from), with: text)
            storage.endEditing()
            rows = next
            drawn = pieces
            var at = 0
            spots = zip(pieces, next).map { piece, row in
                defer { at += piece.length }
                return (NSRange(location: at, length: piece.length), at + (Transcript.time(row.from) as NSString).length + 1)
            }
            // Follows new text only if the end was in view.
            if bottom, !first, one.status == .running { field.scrollToEndOfDocument(nil) }
        }

        /// Scrolls to a row and marks it for a moment.
        func show(_ place: SummaryInput.Place) {
            guard let field, let index = rows.firstIndex(where: { $0.block == place.block && $0.piece == place.piece && $0.from == place.from }) else { return }
            let range = NSRange(location: spots[index].range.location, length: max(0, spots[index].range.length - 1))
            field.scrollRangeToVisible(range)
            field.showFindIndicator(for: range)
        }

        static let gap: CGFloat = 66
        private func draw(_ row: TranscriptRow) -> NSAttributedString {
            let style = NSMutableParagraphStyle()
            style.tabStops = [NSTextTab(textAlignment: .left, location: Self.gap)]
            style.headIndent = Self.gap
            style.lineSpacing = 5
            style.paragraphSpacing = 14
            let font = NSFont.systemFont(ofSize: 14)
            let plain: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
            let small: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style]
            let text = NSMutableAttributedString(string: Transcript.time(row.from) + "\t", attributes: small)
            text.append(NSAttributedString(string: row.text, attributes: plain))
            if let mark = row.mark {
                var warn = small
                warn[.foregroundColor] = NSColor.systemOrange
                warn[.font] = NSFont.systemFont(ofSize: 13)
                text.append(NSAttributedString(string: (row.text.isEmpty ? "" : "  ") + Transcript.says(mark), attributes: warn))
                if mark != .empty {
                    let place = TranscribeModel.Place(id: id, block: row.block, piece: row.piece)
                    if retrying.contains(place) { text.append(NSAttributedString(string: "  " + L("正在重试…"), attributes: small)) }
                    else {
                        var link = warn
                        link[.link] = "\(row.block).\(row.piece)"
                        text.append(NSAttributedString(string: "  ", attributes: warn))
                        text.append(NSAttributedString(string: L("重试"), attributes: link))
                    }
                }
            }
            text.append(NSAttributedString(string: "\n", attributes: plain))
            return text
        }
        func textView(_ view: NSTextView, clickedOnLink link: Any, at index: Int) -> Bool {
            let parts = (link as? String)?.split(separator: ".").compactMap { Int($0) } ?? []
            if parts.count == 2 { model.retry(.init(id: id, block: parts[0], piece: parts[1])) }
            return true
        }

        func menu() -> NSMenu {
            let menu = NSMenu()
            menu.autoenablesItems = false
            let selected = (field?.selectedRange().length ?? 0) > 0
            func add(_ title: String, _ action: Selector, _ target: AnyObject?, _ enabled: Bool) {
                let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
                item.target = target
                item.isEnabled = enabled
            }
            add(L("复制"), #selector(NSText.copy(_:)), field, selected)
            menu.addItem(.separator())
            add(L("加入词库…"), #selector(offer), self, selected)
            add(L("重新套用词库"), #selector(reapply), self, true)
            return menu
        }
        @objc func offer() {
            guard let range = field?.selectedRange() else { return }
            guard let index = spots.firstIndex(where: { NSLocationInRange(range.location, $0.range) }), range.location >= spots[index].text,
                  NSMaxRange(range) <= spots[index].text + (rows[index].text as NSString).length else {
                model.review = nil
                model.notice = .text(L("请只在一段正文里选词，不要跨段。"))
                return
            }
            model.offer(id, rows[index], NSRange(location: range.location - spots[index].text, length: range.length))
        }
        @objc func reapply() { model.reapply(id) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = Scroll()
        let storage = NSTextStorage(), layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        let field = Field(frame: .zero, textContainer: container)
        field.isEditable = false
        field.isSelectable = true
        field.drawsBackground = false
        field.isVerticallyResizable = true
        field.autoresizingMask = .width
        field.minSize = .zero
        field.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        field.textContainerInset = NSSize(width: 24, height: 10)
        field.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .cursor: NSCursor.pointingHand]
        field.delegate = context.coordinator
        field.owner = context.coordinator
        field.setAccessibilityLabel(L("转录文字"))
        context.coordinator.field = field
        context.coordinator.id = one.id
        scroll.documentView = field
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }
    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.update(one, retrying: model.retrying.filter { $0.id == one.id })
        guard let place = jump else { return }
        // After the page is visible again.
        DispatchQueue.main.async { [summaries, coordinator = context.coordinator] in
            guard summaries.jump == place else { return }
            summaries.jump = nil
            coordinator.show(place)
        }
    }
}

// MARK: Export

final class TranscriptExport: NSObject {
    private static var markdown = true, times = true
    private let format = NSPopUpButton(), stamps = NSButton(checkboxWithTitle: L("带时间"), target: nil, action: nil)
    private let panel = NSSavePanel()

    /// What went wrong, or nil. The list keeps its text either way.
    static func run(_ one: Transcript, _ name: String? = nil, _ text: ((_ markdown: Bool, _ times: Bool) -> String)? = nil) -> String? {
        let export = TranscriptExport()
        guard let url = export.ask(name ?? (one.name as NSString).deletingPathExtension) else { return nil }
        return write(one, to: url, markdown: markdown, times: times, text)
    }
    static func write(_ one: Transcript, to url: URL, markdown: Bool, times: Bool, _ text: ((Bool, Bool) -> String)? = nil) -> String? {
        // Never over the audio, whatever name it has.
        let there = TranscribeModel.source(url.resolvingSymlinksInPath())
        if let there, there.file == one.source.file || there.path == one.source.path { return L("不能覆盖原来的音频，请换一个名字。") }
        do { try Data((text?(markdown, times) ?? one.written(markdown: markdown, times: times)).utf8).write(to: url, options: .atomic) } catch { return L("没有导出，请检查磁盘空间和文件夹权限。") }
        return nil
    }
    private func ask(_ name: String) -> URL? {
        format.addItems(withTitles: ["Markdown", L("纯文本")])
        format.selectItem(at: Self.markdown ? 0 : 1)
        format.target = self
        format.action = #selector(changed)
        stamps.state = Self.times ? .on : .off
        let row = NSStackView(views: [format, stamps])
        row.spacing = 16
        row.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        row.setFrameSize(row.fittingSize)
        panel.accessoryView = row
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = name
        changed()
        guard panel.runModal() == .OK else { return nil }
        Self.markdown = format.indexOfSelectedItem == 0
        Self.times = stamps.state == .on
        return panel.url
    }
    @objc private func changed() { panel.allowedContentTypes = [format.indexOfSelectedItem == 0 ? UTType(filenameExtension: "md") ?? .plainText : .plainText] }
}
