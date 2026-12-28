import AppKit
import SwiftUI

// The notes window with invented notes in a temporary folder. Clicks and keys go to the off-screen window only.
func notesPictures() throws {
    let second = CommandLine.arguments.contains("--second")
    let all: [(Bool, AppLanguage, String)] = [(false, .hans, "light"), (true, .hans, "dark"), (false, .hant, "zh-Hant"), (true, .en, "en"),
                                              (false, .ja, "ja"), (true, .es, "es"), (true, .fr, "fr"), (false, .pt, "pt")]
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-notes-ui-\(getpid())")
    defer { try? FileManager.default.removeItem(at: root) }
    NotesModel.delay = 0.01
    let noon = NoteDate.date("2026-12-27")!.addingTimeInterval(12 * 3600)
    for (index, (dark, language, name)) in all.enumerated() where index % 2 == (second ? 1 : 0) {
        InputControls.store = MemoryDefaults(suiteName: "com.sayfall.notes")!
        let controls = InputControls(), notes = controls.notes, place = root.appendingPathComponent(name)
        controls.interface = language == .hans ? .en : .hans
        controls.interface = language
        controls.noteKey = DictationKey.note
        notes.clock = { noon }
        check(notes.enable(place))
        let owner = MainWindow(controls: controls)
        let window = owner.make()
        owner.state.page = .notes
        window.setContentSize(NSSize(width: 860, height: 600))
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        window.orderFrontRegardless()
        var images = [CGImage]()
        func wait(_ time: Double = 0.25) {
            for _ in 0..<3 { NoteFiles.shared.queue.sync {}; RunLoop.main.run(until: Date(timeIntervalSinceNow: time / 3)) }
        }
        func take() {
            wait()
            images.append(capture(.null, 8, UInt32(window.windowNumber), 1 | 8)!.takeRetainedValue())
        }
        func put(_ text: String, _ day: String) throws { try Data(text.utf8).write(to: NoteFiles.url(place, day), options: .atomic) }
        func text(_ day: String = "2026-12-27") throws -> String { try String(contentsOf: NoteFiles.url(place, day), encoding: .utf8) }
        notes.select("2026-12-27")
        take() // Nothing yet.
        let list = "**下周要做的事**\n- 整理用户反馈\n- 定下个月的计划\n- 看 [说明](https://example.com)"
        try put("# 2026-12-27\n\n## 09:12\n\n官网首页要加一段使用演示，时间控制在二十秒以内。\n\n## 11:40\n\n\(list)\n\n## 15:05 · 不完整\n\n买一个新的麦克风支架，要能夹在\n\n## 16:28\n\n周末读书的想法：每一章读完先用自己的话说一遍，再回去看原文，漏掉的地方就是没有读懂的地方。\n", "2026-12-27")
        for (day, count) in [("2026-12-26", 5), ("2026-12-25", 2), ("2026-12-24", 4), ("2026-11-30", 2), ("2025-12-24", 2)] {
            try put("# \(day)\n\n" + (0..<count).map { "## 1\($0):20\n\n把上周收到的反馈按问题分成\($0)类。\n\n" }.joined(), day)
        }
        try Data([0xFF, 0xFE]).write(to: NoteFiles.url(place, "2026-11-28"))
        notes.refresh()
        take() // A full day.
        check(notes.day?.entries.count == 4 && notes.days.count == 7)
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        func editor() -> NoteEditor.Field? { views(window.contentView!).compactMap { $0 as? NoteEditor.Field }.first }
        func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
                if type == .keyDown, !flags.isEmpty, window.performKeyEquivalent(with: event) { return }
                window.sendEvent(event)
            }
        }
        if language == .hans {
            // One field at a time, as in the app.
            let shown = window.contentView
            window.contentView = NSView()
            try notesClicks(controls, place)
            window.contentView = shown
            wait()
        }
        // A long note keeps its lines inside the field, also after typing and in a narrow window.
        do {
            let kept = try text(), long = String(repeating: "Can we look at the launch for the seventies? 先看一遍发布计划，再核对数字和名字。", count: 6)
            try put("# 2026-12-27\n\n## 09:12\n\n\(long)\n\n## 10:00\n\n短的一条\n", "2026-12-27")
            notes.refresh()
            wait()
            notes.edit(0)
            wait()
            func fits(_ line: UInt = #line) {
                let field = editor()!, layout = field.layoutManager!, container = field.textContainer!
                layout.ensureLayout(for: container)
                let used = layout.usedRect(for: container)
                check(abs(container.size.width - field.frame.width) < 1 && used.maxX <= field.frame.width + 1, line: line)
                check(abs(used.height - field.frame.height) < 3 && used.height > 80, line: line)
                check(field.convert(field.bounds, to: nil).maxX < window.contentView!.frame.width - 40, line: line)
            }
            fits()
            take()
            let height = editor()!.frame.height
            editor()!.insertText(long, replacementRange: editor()!.selectedRange())
            wait()
            check(editor()!.frame.height > height * 1.5)
            fits()
            window.setContentSize(NSSize(width: 640, height: 600))
            wait()
            fits()
            window.setContentSize(NSSize(width: 860, height: 600))
            wait()
            fits()
            notes.cancelEdit()
            notes.copied(true)
            take()
            check(notes.toast == .copied && notes.notice == nil)
            notes.copied(false)
            check(notes.toast == nil && notes.notice == .copy)
            notes.notice = nil
            notes.copied(true)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.7))
            check(notes.toast == nil)
            try put(kept, "2026-12-27")
            notes.refresh()
            wait()
        }
        // Every kind of formatting, the hint below the field, and a line that cannot be saved.
        do {
            let kept = try text()
            try put("# 2026-12-27\n\n## 09:12\n\n# 发布计划\n\n- [x] 录一段演示\n- [ ] 核对 **官网** 文字\n  - [ ] 看 [说明](https://example.com)\n\n> 先做最要紧的，\n> 其他的往后放。\n\n原来的 ~~周五~~ 改到周四，版本是 `1.13.6`。\n\n---\n\n1. 第一步\n2. 第二步\n\n## 10:00\n\n短的一条\n", "2026-12-27")
            notes.refresh()
            take()
            notes.edit(1)
            wait()
            editor()!.insertText("\n## 11:00\n下一行", replacementRange: editor()!.selectedRange())
            key("\r", 36)
            take()
            check(notes.problem == .heading && notes.editing == 1 && editor()!.selectedRange().location == ("短的一条\n## 11:00" as NSString).length)
            notes.cancelEdit()
            try put(kept, "2026-12-27")
            notes.refresh()
            wait()
        }
        // Editing by hand: the field takes the keyboard, Esc gives up, ⌘S and leaving the field save.
        let before = try text()
        notes.edit(1)
        wait()
        let field = editor()
        check(field != nil && window.firstResponder === field && field!.string == list && field!.frame.height > 60)
        field!.insertText("\n- \"引号\" -- 原样", replacementRange: field!.selectedRange())
        take()
        check(notes.text.hasSuffix("\n- \"引号\" -- 原样") && notes.dirty)
        field!.cancelOperation(nil)
        wait()
        check(try notes.editing == nil && editor() == nil && text() == before)
        notes.edit(1)
        wait()
        editor()!.insertText("\n1. 新的一行", replacementRange: editor()!.selectedRange())
        key("s", 1, .command)
        wait()
        check(try notes.editing == nil && text() == before.replacingOccurrences(of: list, with: list + "\n1. 新的一行"))
        notes.edit(0)
        wait()
        editor()!.insertText("改", replacementRange: editor()!.selectedRange())
        window.makeFirstResponder(nil)
        wait()
        check(try notes.editing == nil && text().contains("二十秒以内。改\n"))
        // Another program changes the file during an edit.
        notes.edit(2)
        wait()
        editor()!.insertText("桌边", replacementRange: editor()!.selectedRange())
        let outside = try text() + "\n外面加的一段\n"
        try put(outside, "2026-12-27")
        window.makeFirstResponder(nil)
        take()
        check(try notes.problem == .changed && text() == outside && editor() != nil)
        notes.reload()
        wait()
        // One that was not saved, one after an edit, and the undo bar.
        notes.add("周末去看一下新的显示器。", incomplete: false, folder: root.appendingPathComponent("gone"), started: noon) { _ in }
        wait()
        notes.remove(0)
        take()
        check(notes.drafts.count == 2 && notes.removed.count == 1 && notes.day?.entries.count == 3)
        notes.drafts.forEach { notes.discard($0.id) }
        notes.undo()
        wait()
        check(try text() == outside)
        notes.query = "反馈"
        wait(0.5)
        take()
        check(notes.hits.count == 16 && notes.skipped == 1)
        notes.select("2025-12-24", hit: notes.hits.last)
        window.setContentSize(NSSize(width: 640, height: 600))
        take()
        check(notes.selected == "2025-12-24")
        window.setContentSize(NSSize(width: 860, height: 600))
        notes.query = ""
        notes.select("2026-11-28")
        controls.noteActivity = .recording
        take()
        check(notes.unreadable)
        controls.noteActivity = .idle
        window.setContentSize(NSSize(width: 860, height: 600))
        // The first time, without access to other apps.
        let intro = NSHostingView(rootView: NotesIntro(key: "⌃⌥N", trusted: false, folder: NotesModel.suggested, start: { _ in true }, cancel: {}))
        check(intro.fittingSize.width == 440 && intro.fittingSize.height < 440)
        window.contentView = NSHostingView(rootView: NotesIntro(key: "⌃⌥N", trusted: false, folder: NotesModel.suggested, start: { _ in true }, cancel: {})
            .background(Color(nsColor: .windowBackgroundColor)).frame(width: 860, height: 600))
        take()
        // The settings while notes are on.
        for page in [InputControls.Page.general, .keys] {
            controls.page = page
            window.contentView = NSHostingView(rootView: SettingsShell(controls: controls, preferences: InputPreferences(file: nil)) { _, _, _, _ in }.frame(width: 860, height: 600))
            take()
        }
        window.close()
        // Images differ in width for the narrow window.
        let width = images.map(\.width).max()!, height = images.map(\.height).max()!
        try save(images.map { image in
            guard image.width != width || image.height != height else { return image }
            let sheet = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            sheet.draw(image, in: CGRect(x: 0, y: height - image.height, width: image.width, height: image.height))
            return sheet.makeImage()!
        }, dark: dark, name: "notes-\(name)")
    }
}

/// Counts as the key window without ever being on screen or taking the focus from the user.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

/// Real mouse and key events. Positions are those of the Chinese window.
private func notesClicks(_ controls: InputControls, _ place: URL) throws {
    let notes = controls.notes
    var opened = [URL]()
    let window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 600), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: NotesView(controls: controls, model: notes, record: {})
        .environment(\.openURL, OpenURLAction { opened.append($0); return .handled }))
    window.setContentSize(NSSize(width: 860, height: 600))
    window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
    window.orderFrontRegardless()
    func wait() { for _ in 0..<3 { NoteFiles.shared.queue.sync {}; RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08)) } }
    // Sent to the content directly. A window that is not on screen does not pass clicks on.
    func click(_ x: CGFloat, _ top: CGFloat) {
        let point = NSPoint(x: x, y: window.contentView!.frame.height - top), view = window.contentView!.hitTest(point)!
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
            if type == .leftMouseDown { view.mouseDown(with: event) } else { view.mouseUp(with: event) }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        wait()
    }
    func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], held: Bool = false) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                              context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: held && type == .keyDown, keyCode: code)!)
        }
        wait()
    }
    wait()
    // A link opens, the text beside it can be edited.
    click(382, 245)
    check(opened.map(\.host) == ["example.com"] && notes.editing == nil)
    click(382, 137)
    check(opened.count == 1 && notes.editing == 0)
    notes.cancelEdit()
    wait()
    // Keyboard only: Tab to a note, Return to edit it, Delete to remove it.
    window.makeFirstResponder(nil)
    func tab(to index: Int) { for _ in 0..<12 where notes.focused != index { press("\t", 48) } }
    tab(to: 2)
    check(notes.focused == 2)
    press("\r", 36)
    check(notes.editing == 2)
    notes.cancelEdit()
    wait()
    window.makeFirstResponder(nil)
    let before = try Data(contentsOf: NoteFiles.url(place, "2026-12-27"))
    tab(to: 0)
    check(notes.focused == 0)
    // Even a short note asks first. Esc and Return both keep it.
    func sheet(_ characters: String, _ code: UInt16, open: () -> Void) {
        open()
        for _ in 0..<20 where window.attachedSheet == nil { wait() }
        check(window.attachedSheet != nil && notes.day?.entries.count == 4 && notes.removed.isEmpty)
        if notes.emptied, let image = capture(.null, 8, UInt32(window.attachedSheet!.windowNumber), 1 | 8)?.takeRetainedValue() { try! save([image], dark: false, name: "notes-emptied") }
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.attachedSheet!.windowNumber,
                                     context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        check(window.attachedSheet!.performKeyEquivalent(with: event))
        for _ in 0..<20 where window.attachedSheet != nil { wait() }
        check(window.attachedSheet == nil)
    }
    sheet("\u{1B}", 53) { press("\u{7F}", 51) }
    check(notes.day?.entries.count == 4 && notes.removed.isEmpty)
    wait()
    tab(to: 0) // Usually still there.
    check(notes.focused == 0)
    sheet("\r", 36) { press("\u{7F}", 51) }
    check(try notes.day?.entries.count == 4 && Data(contentsOf: NoteFiles.url(place, "2026-12-27")) == before)
    notes.remove(0)
    wait()
    check(notes.day?.entries.count == 3 && notes.removed.count == 1)
    notes.undo()
    wait()
    check(try Data(contentsOf: NoteFiles.url(place, "2026-12-27")) == before && notes.removed.isEmpty)

    // Inside the field every key belongs to the text. The keys go through the window, as from a keyboard.
    func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
    func field() -> NoteEditor.Field? { views(window.contentView!).compactMap { $0 as? NoteEditor.Field }.first }
    func file() throws -> Data { try Data(contentsOf: NoteFiles.url(place, "2026-12-27")) }
    window.makeFirstResponder(nil)
    wait()
    tab(to: 2)
    press("\r", 36)
    press("\r", 36, held: true) // Still held down from opening it.
    check(notes.editing == 2 && window.firstResponder === field())
    let whole = notes.text
    press("\u{7F}", 51); press("\u{7F}", 51, held: true)
    check(notes.text == String(whole.dropLast(2)) && window.attachedSheet == nil && notes.editing == 2)
    field()!.setSelectedRange(NSRange(location: 0, length: 3))
    press("\u{F728}", 117, .function)
    check(notes.text == String(whole.dropFirst(3).dropLast(2)) && window.attachedSheet == nil)
    field()!.undoManager!.undo(); wait()
    check(notes.text != String(whole.dropFirst(3).dropLast(2)) && field()!.undoManager !== window.undoManager)
    check(try file() == before)
    press("\u{1B}", 53)
    check(try notes.editing == nil && file() == before)
    // ⇧Return adds a line, Return saves once, also the one of the number pad. Held down it does not open the note again.
    for (characters, code) in [("\r", UInt16(36)), ("\u{3}", 76)] {
        notes.edit(3); wait()
        let start = notes.text
        press("\r", 36, .shift)
        check(notes.text == start + "\n" && notes.editing == 3)
        field()!.insertText("- 新行", replacementRange: field()!.selectedRange())
        press(characters, code)
        for _ in 0..<20 where notes.editing != nil { wait() }
        check(try notes.editing == nil && notes.day?.entries[3].body == start + "\n- 新行" && notes.problem == nil && file() != before)
        press("\r", 36, held: true)
        check(notes.editing == nil)
        try before.write(to: NoteFiles.url(place, "2026-12-27")); notes.refresh(); wait()
    }
    // Composing: Return and Esc end the composition only, and leaving puts the text in.
    notes.edit(0); wait()
    let plain = notes.text
    field()!.setMarkedText("pin", selectedRange: NSRange(location: 3, length: 0), replacementRange: field()!.selectedRange())
    check(field()!.hasMarkedText())
    press("\r", 36)
    check(try notes.editing == 0 && file() == before && !notes.text.contains("\n"))
    if !field()!.hasMarkedText() { field()!.setMarkedText("yin", selectedRange: NSRange(location: 3, length: 0), replacementRange: field()!.selectedRange()) }
    notes.edit(1); wait()
    check(notes.editing == 1 && notes.day!.entries[0].body.hasPrefix(plain) && notes.day!.entries[0].body.count > plain.count)
    notes.cancelEdit()
    try before.write(to: NoteFiles.url(place, "2026-12-27")); notes.refresh(); wait()
    // Emptied: Return asks, Return again goes on editing. A click elsewhere keeps the note without a question.
    notes.edit(0); wait()
    field()!.selectAll(nil)
    press("\u{7F}", 51)
    check(notes.text.isEmpty && window.attachedSheet == nil)
    sheet("\r", 36) { press("\r", 36) }
    check(try notes.editing == 0 && notes.text.isEmpty && !notes.emptied && file() == before)
    window.makeFirstResponder(field())
    window.makeFirstResponder(nil); wait()
    check(try notes.editing == nil && notes.toast == .kept && file() == before && window.attachedSheet == nil)
    // A box changes its own line and does not open the note.
    try Data("## 09:12\n\n- [ ] 一\n- [ ] 二\n".utf8).write(to: NoteFiles.url(place, "2026-12-27")); notes.refresh(); wait()
    click(341, 137)
    for _ in 0..<20 where notes.ticking { wait() }
    check(try notes.editing == nil && String(decoding: file(), as: UTF8.self) == "## 09:12\n\n- [x] 一\n- [ ] 二\n")
    try before.write(to: NoteFiles.url(place, "2026-12-27")); notes.refresh(); wait()
    window.contentView = nil
    window.close()
}
