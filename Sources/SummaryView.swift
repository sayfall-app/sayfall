import SwiftUI

/// The rows above the summary: what went wrong, or that it may be out of date.
struct SummaryHead: View {
    @ObservedObject var model: SummaryModel
    @ObservedObject var online: OnlineSettings
    let one: Transcript
    let settings: (InputControls.Page) -> Void

    var body: some View {
        let id = one.id
        if model.job?.request.id == id {
            EmptyView()
        } else if model.undeleted.contains(id) {
            line { warn(L("没有删掉，请再试一次。")) } buttons: { Button(L("好")) { model.settle(id) } }
        } else if model.unsaved[id] != nil {
            line { warn(model.saving.contains(id) ? L("正在保存…") : L("总结没有存上，请检查磁盘空间。")) } buttons: { main(L("重新保存")) { model.save(id) }.disabled(model.saving.contains(id)) }
        } else if let trouble = model.problems[id] {
            line { warn(trouble.problem.says(trouble.service)) } buttons: {
                if trouble.problem.inSettings { Button(L("设置…")) { model.dismiss(id); settings(trouble.problem == .model ? .transcripts : .models) } }
                Button(L("返回")) { model.dismiss(id) }
            }
        } else if model.summary(id) != nil, !model.renewing.contains(id), model.stale(one) {
            line { warn(L("原文后来改过，这份总结可能过时。")) } buttons: { Button(L("重新生成…")) { model.renewing.insert(id) } }
        }
    }

    /// The buttons go below where they do not fit beside the text.
    private func line(@ViewBuilder _ text: () -> some View, @ViewBuilder buttons: () -> some View) -> some View {
        let text = text(), buttons = HStack { buttons() }.fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { text.layoutPriority(1); Spacer(minLength: 0); buttons }
            VStack(alignment: .leading, spacing: 8) { text; HStack { Spacer(minLength: 0); buttons } }
        }
    }
    private func warn(_ text: String) -> some View { Text(text).font(.system(size: 13)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
    private func main(_ title: String, _ action: @escaping () -> Void) -> some View { Button(title, action: action).buttonStyle(.borderedProminent).tint(blue) }
}

/// Times that lead back to the text.
func placeLinks(_ places: [SummaryInput.Place], links: Bool) -> AttributedString {
    var all = AttributedString()
    for place in places {
        var time = AttributedString(Transcript.time(place.from))
        time.font = .system(size: 12).monospacedDigit()
        if links { time.link = URL(string: "place:\(place.block).\(place.piece).\(place.from)"); time.foregroundColor = Color(nsColor: .linkColor) } else { time.foregroundColor = .secondary }
        all += AttributedString("  ") + time
    }
    return all
}
/// Only our own links do anything.
struct PlaceLinks: ViewModifier {
    let show: (SummaryInput.Place) -> Void
    static func place(_ url: URL) -> SummaryInput.Place? {
        let parts = url.absoluteString.dropFirst("place:".count).split(separator: ".").compactMap { Int($0) }
        return url.scheme == "place" && parts.count == 3 ? .init(block: parts[0], piece: parts[1], from: parts[2]) : nil
    }
    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            if let place = Self.place(url) { show(place) }
            return .handled
        })
    }
}

struct SummaryBody: View {
    @ObservedObject var model: SummaryModel
    @ObservedObject var online: OnlineSettings
    let one: Transcript
    let settings: (InputControls.Page) -> Void
    let show: (SummaryInput.Place) -> Void
    @State private var leaving = false

    var body: some View {
        let id = one.id, busy = model.job?.request.id == id
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let job = model.job, busy { center { waiting(job) } }
                else if let summary = model.summary(id), model.problems[id] != nil || !model.renewing.contains(id) { written(summary) }
                else if model.problems[id] == nil { center { start } }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 16)
        }
        // The answer may come while this is open. Then there is nothing to cancel any more.
        .alert(L("确认取消？"), isPresented: Binding(get: { leaving && busy }, set: { leaving = $0 })) {
            Button(L("继续等待"), role: .cancel) {}
            Button(L("取消总结"), role: .destructive) { if model.job?.request.id == id { model.cancel() } }
        } message: { Text(L("内容已经发送给 %@，取消后仍旧会产生费用。", model.job?.request.model.service.name ?? "")) }
        .onChange(of: busy) { leaving = false }
    }

    private func center(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(spacing: 13) { rows() }.multilineTextAlignment(.center).padding(.top, 28).frame(maxWidth: .infinity)
    }
    private func note(_ text: String, _ color: Color = .secondary) -> some View { Text(text).font(.system(size: 13)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true) }
    private func main(_ title: String, _ action: @escaping () -> Void) -> some View { Button(title, action: action).buttonStyle(.borderedProminent).tint(blue).controlSize(.large) }

    @ViewBuilder private func waiting(_ job: SummaryModel.Job) -> some View {
        HStack(spacing: 9) {
            ProgressView().controlSize(.small)
            Text(L("%@ 正在总结中，请等待", job.request.model.service.name)).font(.system(size: 14))
        }
        // Before anything went out there is nothing to warn about.
        Button(L("取消")) { if model.sent { leaving = true } else { model.cancel() } }.controlSize(.large)
    }
    @ViewBuilder private var start: some View {
        if online.writer == nil {
            main(L("设置…")) { settings(online.ready.isEmpty ? .models : .transcripts) }
            note(online.ready.isEmpty ? L("总结要用第三方模型，先填一个密钥。") : L("先在设置里选择总结用的模型。"))
        } else {
            switch model.state(one) {
            case .unfinished: note(L("转录完成并保存后才能总结。"))
            case .empty: note(L("没有可以总结的文字。"))
            case .tooLong: note(L("文字太长，一次放不下，不能总结。"), .orange)
            case .ready: if let request = model.request(one) { ask(request) }
            }
        }
        if model.renewing.contains(one.id) { Button(L("返回")) { model.renewing.remove(one.id) } }
    }
    @ViewBuilder private func ask(_ request: SummaryModel.Request) -> some View {
        let gaps = request.input.gaps
        main(L("生成总结")) { model.send(request) }.disabled(model.job != nil)
        if let first = gaps.first {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { missing(gaps.count).fixedSize(); again(first) }
                VStack(spacing: 5) { missing(gaps.count); again(first) }
            }
        }
        note(model.job != nil ? L("另一份正在生成，完成后才能开始。") : L("总结将由 %@ 生成", request.model.service.name))
        if L10n.current != .hans { note(L("目前总结只用简体中文写。")) }
    }
    private func missing(_ count: Int) -> some View { note(L("原文有 %@ 段转录失败，总结里不会有这些内容。", String(count)), .orange) }
    private func again(_ gap: SummaryInput.Gap) -> some View { Button(L("去重试")) { show(.init(block: gap.block, piece: gap.piece, from: gap.from)) }.buttonStyle(.link).fixedSize() }
    private func gaps(_ summary: Summary, links: Bool) -> some View {
        var text = AttributedString(L("原文有 %@ 段转录失败，没有包括在总结里：", String(summary.gaps.count)))
        text.foregroundColor = .orange
        return Text(text + placeLinks(summary.gaps.map { .init(block: $0.block, piece: $0.piece, from: $0.from) }, links: links)).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
    }

    private func written(_ summary: Summary) -> some View {
        let links = !model.stale(one)
        return VStack(alignment: .leading, spacing: 18) {
            if !summary.gaps.isEmpty { gaps(summary, links: links) }
            VStack(alignment: .leading, spacing: 5) {
                title(L("概述"))
                Text(summary.overview).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(summary.sections, id: \.kind) { section in
                VStack(alignment: .leading, spacing: 7) {
                    title(section.kind.title)
                    ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text("•").accessibilityHidden(true)
                            Text(AttributedString(item.text) + placeLinks(item.places, links: links)).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            note(L("由 %@ 生成，可能有错，请核对原文", summary.model.name))
        }.font(.system(size: 14)).textSelection(.enabled).modifier(PlaceLinks(show: show))
    }
    private func title(_ text: String) -> some View { Text(text).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader) }
}
