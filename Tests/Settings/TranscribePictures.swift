import AppKit
import AVFoundation
import SwiftUI

// The main window with invented transcripts in a temporary folder. The engine is a stand-in and nothing is played or read.
func transcribePictures() throws {
    let second = CommandLine.arguments.contains("--second")
    let all: [(Bool, AppLanguage, String)] = [(false, .hans, "light"), (true, .hans, "dark"), (false, .hant, "zh-Hant"), (true, .en, "en"),
                                              (false, .ja, "ja"), (true, .es, "es"), (true, .fr, "fr"), (false, .pt, "pt")]
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-transcribe-ui-\(getpid())")
    defer { try? FileManager.default.removeItem(at: root) }
    let noon = NoteDate.date("2026-12-27")!.addingTimeInterval(14 * 3600 + 20 * 60), rate = AudioReader.rate
    for (index, (dark, language, name)) in all.enumerated() where index % 2 == (second ? 1 : 0) {
        InputControls.store = MemoryDefaults(suiteName: "com.sayfall.transcribe")!
        TranscriptStore.folder = root.appendingPathComponent(name)
        let controls = InputControls(), model = controls.transcribe
        controls.interface = language == .hans ? .en : .hans
        controls.interface = language
        controls.key = DictationKey.presets[0]
        controls.noteKey = DictationKey.note
        check(controls.notes.enable(root.appendingPathComponent(name + "-notes")))
        model.clock = { noon }
        var rules = Corrections()
        rules.phrases = []
        model.host = .init(recognize: { _, _, _ in }, cancel: {}, model: { controls.transcribeModel }, rules: { rules }, add: { rules.phrases.insert($0, at: 0); return true })

        var made = 0
        func one(_ file: String, _ status: Transcript.Status, _ minutes: Int, back days: Int = 0, at: Int? = nil, _ reason: Transcript.Reason? = nil, _ edit: (inout Transcript) -> Void = { _ in }) throws -> UUID {
            var it = Transcript(name: file, added: noon.addingTimeInterval(Double(-days) * 86400 - Double(made)), source: .init(path: "/nowhere/" + file, bookmark: nil, file: 1, size: 1, changed: noon))
            made += 1
            it.length = (minutes * 60 + 55) * rate
            it.position = (at ?? minutes * 60 + 55) * rate
            it.status = status
            it.reason = reason
            it.complete = status == .done
            it.model = "qwen"
            it.stamp = TranscribeModel.stamp(.qwen)
            let said: [(Int, String, Transcript.Mark?)] = [(0, "我觉得先把最常用的功能做好，比加新功能更重要。有人问能不能支持更早的系统，我们目前的答案是不能。如果供应商下周还不能交货，我们就要换一家。", nil),
                (28, "设计稿已经改了三轮，颜色和字号基本定下来了。林月说培训材料要在十五号之前准备好，发给每一个新同事。", nil), (56, "", .failed),
                (61, "合同里面有一条写得不清楚，", .partial), (88, "", .empty), (95, "这个问题林月上周提过，今天先看一下反馈。", nil), (122, "Let's send the draft to 林月 before Friday.", nil)]
            it.blocks = said.map { .init(pieces: [.init(from: $0.0 * rate, to: ($0.0 + 5) * rate, text: $0.1, mark: $0.2)], tidy: true) }
            if status == .waiting { it.blocks = []; it.position = 0 }
            edit(&it)
            try FileManager.default.createDirectory(at: model.store.folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(it).write(to: model.store.url(it.id))
            return it.id
        }
        let done = try one("周会录音.m4a", .done, 8), waits = try one("客户访谈.mp3", .waiting, 41), stopped = try one("培训回放.mp4", .stopped, 48, back: 3, at: 1290, .model)
        _ = try one("产品讨论 2026 年第四季度的回顾和下一步计划.m4a", .done, 32, back: 1)
        _ = try one("Supplier call.m4a", .done, 12, back: 2)
        _ = try one("旧的.m4a", .waiting, 12, back: 2)
        let broken = try one("坏的.mp3", .failed, 0, back: 4) { $0.blocks = []; $0.length = 0; $0.position = 0 }
        try Data("{".utf8).write(to: model.store.folder.appendingPathComponent(UUID().uuidString + ".json"))

        let owner = MainWindow(controls: controls), window = owner.make()
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        window.orderFrontRegardless()
        var images = [CGImage]()
        func wait(_ time: Double = 0.25) { for _ in 0..<3 { model.store.queue.sync {}; NoteFiles.shared.queue.sync {}; RunLoop.main.run(until: Date(timeIntervalSinceNow: time / 3)) } }
        func take() { wait(); images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue()) }
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        func field() -> TranscriptText.Field? { views(window.contentView!).compactMap { $0 as? TranscriptText.Field }.first }

        check(owner.state.page == .home && owner.state.navigation)
        model.open()
        take()
        check(model.items.count == 7 && model.unreadable == 1 && model.items[0].id == done && model.selected == done)
        // Narrow: the navigation steps aside without changing the choice, and comes over the page for one choice.
        window.setContentSize(NSSize(width: 640, height: 600))
        take()
        check(owner.state.navigation)
        window.setContentSize(NSSize(width: 900, height: 600))
        owner.go(.transcribe)
        take()
        check(InputControls.store.string(forKey: "mainPage") == "transcribe" && MainState().page == .transcribe)
        // Without the list the page has the room, the choice is kept, and the search brings the list back.
        do {
            func searches() -> Int { views(window.contentView!).filter { ($0 as? NSTextField)?.isEditable == true }.count }
            func find() -> Bool {
                window.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                                   characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3)!)
            }
            check(owner.state.list && searches() == 1)
            owner.state.list = false
            take()
            check(searches() == 0 && !MainState().list && field()?.window === window && model.selected == done)
            window.setContentSize(NSSize(width: 640, height: 420))
            take()
            let offset = field()!.enclosingScrollView!.contentView.bounds.minY
            if offset != 0 { FileHandle.standardError.write(Data("Text moved by \(offset)\n".utf8)) }
            check(offset == 0)
            model.selected = nil
            take()
            check(find())
            wait()
            check(owner.state.list && searches() == 1 && MainState().list && window.firstResponder is NSText)
            window.makeFirstResponder(nil)
            model.selected = done
            window.setContentSize(NSSize(width: 900, height: 600))
            wait()
        }
        // In a wide window the buttons stay in the corner and the text uses the room.
        do {
            window.setContentSize(NSSize(width: 1500, height: 600))
            take()
            let page = window.contentView!, menus = views(page).filter { $0 is NSPopUpButton || $0 is NSButton }.map { $0.convert($0.bounds, to: page).maxX }
            if menus.max() ?? 0 < 1440 { FileHandle.standardError.write(Data("Buttons end at \(menus)\n".utf8)) }
            check(menus.max() ?? 0 > 1440 && field()!.frame.width > 1000)
            model.selected = nil
            take()
            model.selected = done
            window.setContentSize(NSSize(width: 900, height: 600))
            wait()
        }
        // Files held over the first page. Every name fits in the narrowest window.
        for several in [false, true] {
            let shell = window.contentView
            window.contentView = NSHostingView(rootView: HomeView(add: { _ in }, settings: { _ in }, go: { _ in }, targeted: true, several: several).ignoresSafeArea())
            take()
            window.contentView = shell
        }
        // The search leaves the page alone and looks at names and texts.
        TranscribeModel.delay = 0
        model.query = "supplier"
        wait(0.6)
        check(model.shown.count == 1 && model.selected == done)
        model.query = "草稿没有这句"
        wait(0.6)
        take()
        check(model.shown.isEmpty && !model.searching)
        model.query = ""
        check(model.shown.count == 7)
        // The text of the page is what is exported, and a selected word goes to the dictionary.
        let text = field()!, owned = text.owner!
        let said = (text.string as NSString)
        check(owned.rows.count == 7 && owned.rows.allSatisfy { $0.text.isEmpty || said.contains($0.text) } && said.contains("01:28") && text.isSelectable && !text.isEditable)
        let menu = owned.menu()
        check(menu.items.filter { !$0.isSeparatorItem }.map(\.isEnabled) == [false, false, true])
        text.setSelectedRange(said.range(of: "林月"))
        check(owned.menu().items.filter { !$0.isSeparatorItem }.allSatisfy(\.isEnabled))
        owned.offer()
        check(model.review?.phrase.heard == "林月")
        model.write("林悦")
        take()
        check(model.review?.changes.count == 3)
        model.confirm()
        wait()
        check(model.notice == .saved(3) && !text.string.contains("林月") && field() === text && text.string.contains("发给每一个新同事"))
        text.setSelectedRange(NSRange(location: (text.string as NSString).range(of: "比加").location, length: 90))
        owned.offer()
        check(model.review == nil && model.notice != nil && model.notice != .saved(3))
        // A link tries the part again. The audio is not there.
        check(owned.textView(text, clickedOnLink: "2.0", at: 0))
        wait(0.5)
        check(model.retrying.isEmpty && model.notice == .text(L("找不到原来的音频，不能重试。")))
        take()
        do {
            let it = model.current!, place = root.appendingPathComponent(name + ".md")
            check(TranscriptExport.write(it, to: place, markdown: true, times: true) == nil)
            check(try String(contentsOf: place, encoding: .utf8) == it.written(markdown: true, times: true))
            // Never over the audio, also through a link, and a folder that is not there is reported.
            var own = it
            own.source = TranscribeModel.source(place)!
            let link = root.appendingPathComponent(name + "-link.md")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: place)
            for target in [place, link] { check(TranscriptExport.write(own, to: target, markdown: false, times: false) != nil) }
            check(try String(contentsOf: place, encoding: .utf8) == it.written(markdown: true, times: true))
            check(TranscriptExport.write(it, to: root.appendingPathComponent("none/x.md"), markdown: true, times: true) != nil)
        }
        // The summary: no key, ready to send, what is sent, the result, and one that is outdated. Nothing is sent.
        do {
            func tab(_ index: Int) {
                let picker = views(window.contentView!).compactMap { $0 as? NSSegmentedControl }.first { $0.segmentCount == 2 }!
                picker.selectedSegment = index
                picker.sendAction(picker.action, to: picker.target)
                wait()
            }
            model.notice = nil
            tab(1)
            take()
            check(controls.online.save("test-key-only", .openai) && controls.online.save("test-key-only", .deepseek))
            controls.online.choose(OnlineModel(.deepseek, "deepseek-flash"))
            take()
            controls.online.choose(OnlineModel(.openai, "gpt-6-luna"))
            window.setContentSize(NSSize(width: 640, height: 420))
            take()
            window.setContentSize(NSSize(width: 900, height: 600))
            // One on its way to a server on this Mac that never answers.
            do {
                let listener = socket(AF_INET, SOCK_STREAM, 0)
                defer { close(listener); OnlineClient.address = { $0.chat } }
                var place = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
                place.sin_family = sa_family_t(AF_INET)
                place.sin_addr.s_addr = inet_addr("127.0.0.1")
                let port = withUnsafeMutablePointer(to: &place) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, size) + listen(listener, 4) + getsockname(listener, $0, &size) } }
                check(port == 0)
                OnlineClient.address = { _ in URL(string: "http://127.0.0.1:\(UInt16(bigEndian: place.sin_port))/")! }
                let summaries = controls.summaries
                summaries.send(summaries.request(model.texts[done]!)!)
                wait(0.5)
                take()
                check(summaries.job != nil && summaries.sent)
                summaries.cancel()
                wait()
                check(summaries.job == nil && !summaries.sent)
            }
            let it = model.texts[done]!, input = controls.summaries.input(it), places = input.places
            check(controls.summaries.state(it) == .ready && input.gaps.count == 2 && places.count == 4)
            let made = Summary(transcript: done, model: OnlineModel(.openai, "gpt-6-luna"), made: noon, source: input.source, gaps: input.gaps, overview: "讨论了常用功能、供应商交货和培训材料，合同里还有一条要说清楚。", sections: [
                .init(kind: .decisions, items: [.init(text: "先把最常用的功能做好，再考虑新功能。", places: [places[0]])]),
                .init(kind: .tasks, items: [.init(text: "林悦在十五号之前准备好培训材料，发给每一个新同事。", places: [places[1]]), .init(text: "周五前把草稿发给林悦。", places: [places[3]])]),
                .init(kind: .open, items: [.init(text: "供应商下周还不能交货时换哪一家，还没有定。", places: [places[0], places[2]])])])
            var written = false
            model.store.save(made) { written = $0 }
            wait()
            check(written)
            let again = SummaryModel(controls.online, model)
            again.open(done)
            wait()
            check(again.summary(done) == made && !again.stale(it))
            controls.summaries.reload(done)
            take()
            // A time leads back to its row, and the tab changes with it.
            window.setContentSize(NSSize(width: 640, height: 420))
            take()
            window.setContentSize(NSSize(width: 900, height: 600))
            check(PlaceLinks.place(URL(string: "place:6.0.1952000")!) == places[3] && PlaceLinks.place(URL(string: "https://a.com")!) == nil)
            controls.summaries.jump = places[3]
            wait()
            check(controls.summaries.jump == nil)
            tab(0)
            for service in OnlineService.allCases { check(controls.online.remove(service)) }
        }
        // Waiting, stopped, failed and new.
        model.selected = waits
        take()
        check(field() == nil && model.waiting.count == 2)
        model.selected = stopped
        window.setContentSize(NSSize(width: 640, height: 600))
        take()
        owner.state.peeks = true
        take()
        owner.go(.transcribe)
        check(!owner.state.peeks)
        model.selected = broken
        window.setContentSize(NSSize(width: 900, height: 600))
        take()
        model.selected = nil
        take()
        // One at work, with the end of its text still to come.
        do {
            let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!, tone = root.appendingPathComponent("正在转.wav")
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000 * 40)!
            buffer.frameLength = buffer.frameCapacity
            for at in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][at] = at % 32_000 < 24_000 ? sin(Float(at) / 6) * 0.3 : 0 }
            try AVAudioFile(forWriting: tone, settings: format.settings).write(from: buffer)
            var calls = 0
            model.host!.recognize = { _, _, done in
                calls += 1
                if calls < 9 { DispatchQueue.main.async { done(.text("设计稿已经改了三轮。", partial: false)) } }
            }
            model.add([tone])
            for _ in 0..<40 where calls < 9 { wait(0.1) }
            take()
            check(model.running?.status == .running && model.progress! > 0.3 && field()!.owner!.rows.count == 1)
            let id = model.active!
            model.stop(id)
            check(model.active == nil && model.item(id)?.status == .stopped)
        }
        // With a service: a new file, one on its way, and why it stopped.
        do {
            let online = controls.online
            check(online.save("test-key-only", .openai))
            online.listen(.openai)
            model.selected = nil
            take()
            let stops: [OnlineProblem] = [.balance, .key, .offline, .unclear]
            var made = [UUID]()
            for problem in stops {
                made.append(try one("供应商电话会 \(problem.rawValue).m4a", .stopped, 8, at: 234, .engine) { $0.model = "online:openai"; $0.stamp = "gpt-transcribe"; $0.problem = problem.rawValue; $0.blocks = Array($0.blocks.prefix(2)) })
            }
            let fresh = TranscribeModel(model.store), before = controls.transcribe
            fresh.clock = { noon }
            fresh.host = before.host
            fresh.open()
            wait()
            let shown = NSHostingView(rootView: TranscribeView(controls: controls, model: fresh, online: online, summaries: SummaryModel(online, fresh), settings: { _ in }))
            let own = window.contentView
            window.contentView = shown
            for id in made { fresh.selected = id; take(); check(fresh.current?.service == .openai && fresh.current?.trouble != nil) }
            // One stretch missing in the middle, and one at work.
            var send = 0
            fresh.host!.online = { online.listener }
            fresh.host!.key = { $1("test-key-only") }
            fresh.host!.send = { _, _, _, done in
                send += 1
                if send == 1 { DispatchQueue.main.async { done(.success("设计稿已经改了三轮，颜色和字号基本定下来了。")) } }
                return {}
            }
            let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!, tone = root.appendingPathComponent("在线转.wav")
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000 * 80)!
            buffer.frameLength = buffer.frameCapacity
            for at in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][at] = at % 32_000 < 24_000 ? sin(Float(at) / 6) * 0.3 : 0 }
            try AVAudioFile(forWriting: tone, settings: format.settings).write(from: buffer)
            fresh.add([tone])
            for _ in 0..<40 where send < 3 || fresh.running?.position == 0 { wait(0.1) }
            take()
            check(send == 3 && fresh.running?.service == .openai && fresh.progress! > 0.3)
            fresh.stop(fresh.active!)
            wait()
            window.contentView = own
            check(online.remove(.openai) && online.listener == nil)
            wait()
        }
        // Notes and transcripts share the window. An open note is saved before its page goes away, and undo stays.
        controls.notes.clock = { noon }
        controls.notes.select("2026-12-27")
        controls.notes.add("改之前", incomplete: false, folder: controls.notes.folder!, started: noon) { _ in }
        controls.notes.add("要删的", incomplete: false, folder: controls.notes.folder!, started: noon) { _ in }
        owner.go(.notes)
        wait(0.4)
        check(owner.state.page == .notes && controls.notes.day?.entries.count == 2)
        controls.notes.remove(1)
        wait()
        controls.notes.edit(0)
        controls.notes.typed("改之后")
        owner.go(.transcribe)
        wait()
        check(owner.state.page == .transcribe && controls.notes.editing == nil && controls.notes.day?.entries.first?.body == "改之后" && controls.notes.removed.count == 1)
        owner.go(.notes)
        wait()
        // A note that cannot be saved keeps its page.
        controls.notes.edit(0)
        controls.notes.typed("甲\n## 09:12\n乙")
        owner.go(.home)
        wait()
        check(owner.state.page == .notes && controls.notes.problem == .heading)
        controls.notes.cancelEdit()
        owner.leaveNotes()
        check(owner.state.page == .home)
        window.close()

        let width = images.map(\.width).max()!, height = images.map(\.height).max()!
        try save(images.map { image in
            guard image.width != width || image.height != height else { return image }
            let sheet = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            sheet.draw(image, in: CGRect(x: 0, y: height - image.height, width: image.width, height: image.height))
            return sheet.makeImage()!
        }, dark: dark, name: "transcribe-\(name)")
    }
}
