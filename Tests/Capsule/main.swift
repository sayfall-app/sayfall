import AppKit

extension Destination { init(focus: FocusTarget) { self.focus = focus } }
var count = 0
func check(_ ok: Bool, line: UInt = #line) {
    precondition(ok, "HUD check failed at line \(line)")
    count += 1
}
check(InputMode.allCases.map(\.capsuleTitle) == ["日常", "指令", "编程", "写作", "原文"])
check(InputMode.prompt.title == "AI 指令")
check(CapsuleLayout.clock(0) == "00:00")
check(CapsuleLayout.clock(8.97) == "00:08")
check(CapsuleLayout.clock(59.9) == "00:59")
check(CapsuleLayout.clock(60) == "01:00")
check(CapsuleLayout.clock(120) == "02:00")
// The time left, only in the last 30 seconds of any length.
for limit in [120.0, 180, 240, 300] {
    check(CapsuleLayout.remaining(0, limit: limit) == nil && CapsuleLayout.remaining(limit - 30.1, limit: limit) == nil)
    check(CapsuleLayout.remaining(limit - 30, limit: limit) == 30 && CapsuleLayout.remaining(limit - 0.2, limit: limit) == 1)
    check(CapsuleLayout.remaining(limit, limit: limit) == 0 && CapsuleLayout.remaining(limit + 3, limit: limit) == 0)
}
check(CapsuleLayout.remaining(9_999, limit: .infinity) == nil)
check(CapsuleLayout.height == 39 && CapsuleLayout.width == 284 && CapsuleLayout.extra == 0)
// Longer mode names widen the capsule. They stay narrower than the 1.4 capsule (334).
for titles in [["Prompt", "Writing"], ["コード"], ["Escritura"], ["Quotidien", "Rédaction"]] {
    let extra = CapsuleLayout.extra(for: titles)
    let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: CapsuleLayout.titleFont]).width }.max()!
    check(extra > 0 && widest <= 32 + extra && (334 + extra) * CapsuleLayout.scale < 334)
}
// The capsule follows the interface language and returns to its Chinese size.
for (language, titles) in [(AppLanguage.hant, ["日常", "指令", "程式", "寫作", "原文"]), (.en, ["Daily", "Prompt", "Code", "Writing", "Raw"]),
                           (.ja, ["日常", "指示", "コード", "文章", "原文"]), (.es, ["Diario", "Prompt", "Código", "Escritura", "Original"]),
                           (.fr, ["Quotidien", "Prompt", "Code", "Rédaction", "Brut"]), (.pt, ["Diário", "Prompt", "Código", "Escrita", "Original"])] {
    L10n.current = language
    check(InputMode.allCases.map(\.capsuleTitle) == titles)
    check(language == .hant ? CapsuleLayout.width == 284 : CapsuleLayout.width > 284 && CapsuleLayout.width < 334)
    // The name of a note fits into the same capsule.
    let title = (L("笔记") as NSString).size(withAttributes: [.font: CapsuleLayout.titleFont]).width
    check(title <= 32 + CapsuleLayout.extra)
}
// The longest messages still fit on a small screen, in every language.
for language in AppLanguage.available {
    L10n.current = language
    let long = ["录音已中断，这段没有识别，请检查麦克风后重说", "识别不完整，未粘贴，请从菜单复制上次结果", "剪贴板已改变，请从菜单复制上次结果", "没有听清，这次没有文字，请再说一次", "时间到，正在本机识别…", "录音中断，正在识别已录下的部分…", "录音中断，已复制录到的部分，请按 ⌘V", "复制失败，请从菜单重试", "Qwen 识别失败，请检查模型或切换至 Whisper", "没有识别出来，可在菜单里重试"].map { L($0) } + [L("时间到，正在用 %@ 识别…", "DeepSeek")] + ["%@ 余额不足", "%@ 密钥无效", "连不上 %@", "%@ 没有回应", "%@ 不能使用"].flatMap { [L("%@，改用本机识别…", L($0, "DeepSeek")), L("%@，可在菜单里重试", L($0, "DeepSeek"))] }
        + [L("已选择“%@”模式 · 终端保持原文", InputMode.writing.title), L("已保留润色前文字") + " · " + L("输入位置变了，已复制，请按 ⌘V 粘贴"),
           L("已保留润色前文字") + " · " + L("已复制，请按 ⌘V 粘贴"),
           L("没出现？按 ⌘V"), L("已保留润色前文字") + " · " + L("没出现？按 ⌘V"), L("已保留润色前文字") + " · " + L("录音中断，已复制录到的部分，请按 ⌘V")]
    for text in long {
        let width = CapsuleView(frame: .zero).status(text)
        if width > 760 { print(language, Int(width), text) }
        check(width <= 760)
    }
}
L10n.current = .hans
check(CapsuleLayout.width == 284)
var history = LevelHistory()
history.push(0)
check(history.bars.allSatisfy { $0 == 0 })
history.push(0.01)
let soft = history.bars.last!
history.push(0.1)
check(soft > 0 && history.bars.last! > soft)
history.push(1)
check(history.bars.last == 1)
for _ in 0..<32 { history.push(0) }
check(history.bars.count == 22 && history.bars.allSatisfy { $0 == 0 })
history.push(.nan)
check(history.bars.last == 0)
for display in [NSRect(x: -1600,y: 40,width: 1600,height: 800), NSRect(x:0,y:-960,width:1366,height:920)] {
    let rect = CapsuleLayout.frame(width: 334, visible: display, avoiding: nil)
    check(rect.midX == display.midX && display.contains(rect))
    let caret = NSRect(x: rect.midX, y: rect.midY, width: 0, height: 16)
    let moved = CapsuleLayout.frame(width: 334, visible: display, avoiding: caret)
    check(moved.minY > caret.maxY && display.contains(moved))
}
for display in [NSRect(x: 0, y: 40, width: 1440, height: 820), NSRect(x: -1600, y: -300, width: 1600, height: 800)] {
    func place(_ field: NSRect?, caret: NSRect? = nil, raised: Bool = false, saved: NSPoint? = nil) -> NSRect {
        CapsuleLayout.frame(width: 334, visible: display, field: field, avoiding: caret, raised: raised, saved: saved)
    }
    func area(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        NSRect(x: display.minX + x, y: display.minY + y, width: w, height: h)
    }
    let normal = place(nil)
    // A tall chat box is avoided as a whole, even if the caret is far from the capsule.
    let chat = area(200, 20, 1000, 180)
    let above = place(chat, caret: area(210, 180, 1, 16))
    check(above.minY == chat.maxY + 14 && display.contains(above))
    check(place(area(200, 500, 1000, 60)) == normal)
    // The other half of the screen does not matter.
    check(place(area(0, 20, 300, 180)) == normal)
    // Editors fill the window: avoid only the caret.
    let editor = area(100, 0, 1200, 780)
    check(place(editor, caret: area(300, 600, 1, 16)) == normal)
    let caret = NSRect(x: normal.midX, y: normal.midY, width: 1, height: 16)
    check(place(editor, caret: caret).minY > caret.maxY)
    // Searching keeps clear of the bottom, and a field found up there is still avoided.
    let raised = place(nil, raised: true)
    check(raised.minY == display.minY + 200)
    check(!place(area(200, 180, 1000, 90), raised: true).intersects(area(200, 180, 1000, 90)))
    // The user's position wins, but always stays on the display.
    let own = NSPoint(x: display.minX + 400, y: display.minY + 60)
    check(place(chat, raised: true, saved: own).origin == NSPoint(x: own.x - 167, y: own.y))
    for lost in [NSPoint(x: -9000, y: -9000), NSPoint(x: 9000, y: 9000)] { check(display.contains(place(nil, saved: lost))) }
    let hint = CapsuleLayout.hintFrame(width: 214, capsule: raised, visible: display)
    check(hint.maxY < raised.minY && hint.midX == raised.midX)
    let low = place(nil, saved: NSPoint(x: display.midX, y: display.minY))
    let flipped = CapsuleLayout.hintFrame(width: 214, capsule: low, visible: display)
    check(flipped.minY > low.maxY && display.contains(flipped))
}
// Saved positions, kept in memory so tests never write a preferences file.
final class MemoryDefaults: UserDefaults {
    private var values = [String: Any]()
    override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}
let defaults = MemoryDefaults(suiteName: "com.sayfall.tests")!
let store = CapsulePositions(defaults: defaults)
check(store.load("A") == nil)
store.save(NSPoint(x: 300, y: 80), for: "A")
store.save(NSPoint(x: 10, y: 20), for: "B")
check(CapsulePositions(defaults: defaults).load("A") == NSPoint(x: 300, y: 80))
store.save(nil, for: "A")
check(store.load("A") == nil && store.load("B") == NSPoint(x: 10, y: 20))
defaults.set(["B": "damaged", "C": [1.0]], forKey: "capsulePositions")
check(store.load("B") == nil && store.load("C") == nil)
defaults.set(nil, forKey: "capsulePositions")
print("Passed \(count) capsule checks")

// Needs a desktop session. Real panels at zero opacity, events sent only to our own window.
if CommandLine.arguments.contains("--hud") {
    let prior = count
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let hud = HUD(defaults: defaults)
    hud.panel.alphaValue = 0
    hud.hintPanel.alphaValue = 0
    // Without an input the capsule follows the active display, which the user may change during the test.
    let display = NSScreen.screens.first
    hud.anchor = { _ in (display, nil, nil) }
    var pointer = NSPoint(x: 500, y: 500)
    hud.capsule.pointer = { pointer }
    func send(_ type: NSEvent.EventType, clicks: Int = 1) {
        hud.panel.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: 140, y: 20), modifierFlags: [], timestamp: 0,
            windowNumber: hud.panel.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!)
    }
    func drag(_ x: CGFloat, _ y: CGFloat, release: Bool = true) {
        send(.leftMouseDown)
        pointer.x += x; pointer.y += y
        send(.leftMouseDragged)
        if release { send(.leftMouseUp) }
    }
    let nowhere = Destination(focus: FocusTarget(pid: 0, bundleID: nil, trusted: false, field: nil, window: nil, role: nil,
                                                 subrole: nil, terminalField: false, selection: nil))
    func record(searching: Bool = false) {
        hud.record(mode: .daily, target: nowhere, searching: searching, escape: true, instruction: "", limit: 120) { 0 }
    }
    record()
    let automatic = hud.panel.frame
    check(automatic.size == NSSize(width: 284, height: 39))
    check(hud.panel.isVisible && !hud.hintPanel.isVisible)
    check(!hud.panel.ignoresMouseEvents && hud.hintPanel.ignoresMouseEvents)
    drag(1, 1)
    check(hud.panel.frame == automatic)
    drag(40, 90)
    let moved = hud.panel.frame
    check(moved.origin == NSPoint(x: automatic.minX + 40, y: automatic.minY + 90))
    // Dragging must not take the keyboard from the user's input.
    check(!app.isActive && !hud.panel.isKeyWindow && !hud.panel.isMainWindow)
    check(NSWorkspace.shared.frontmostApplication?.processIdentifier == front)
    hud.hideNow()
    record(searching: true)
    check(hud.panel.frame == moved)
    hud.hint("未找到输入框，结束后需手动粘贴")
    check(hud.hintPanel.isVisible && !hud.hintPanel.frame.intersects(hud.panel.frame))
    let gap = hud.panel.frame.minY - hud.hintPanel.frame.maxY
    drag(-20, 30, release: false)
    check(hud.panel.frame.minY - hud.hintPanel.frame.maxY == gap)
    // Recording ends mid-drag: stay in hand, and do not vanish before the user lets go.
    hud.show("已复制，请按 ⌘V 粘贴", duration: 0.05)
    check(!hud.hintPanel.isVisible)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
    check(hud.panel.isVisible && hud.panel.frame.minY == moved.minY + 30)
    send(.leftMouseUp)
    check(!hud.panel.isVisible)
    record()
    check(hud.panel.frame.minY == moved.minY + 30)
    // A successful paste takes the capsule away at once, but not out of the user's hand.
    hud.show("正在本机识别…")
    hud.dismiss()
    check(!hud.panel.isVisible)
    record()
    drag(20, 0, release: false)
    hud.show("正在本机识别…")
    hud.dismiss()
    check(hud.panel.isVisible)
    send(.leftMouseUp)
    check(!hud.panel.isVisible)
    record()
    send(.leftMouseDown, clicks: 2)
    send(.leftMouseUp, clicks: 2)
    check(hud.panel.frame == automatic)
    hud.hideNow()
    record(searching: true)
    check(hud.panel.frame.minY > automatic.minY)
    hud.hideNow()
    // An offer: each button answers once, dragging does not press one, and the keyboard stays with the user.
    var pressed = [CapsuleOffer.Button](), ended = 0
    hud.capsule.onButton = { pressed.append($0) }
    func press(_ button: CapsuleOffer.Button, move: CGFloat = 0) {
        let spot = hud.capsule.convert(hud.capsule.center(of: button)!, to: nil)
        for type in move == 0 ? [NSEvent.EventType.leftMouseDown, .leftMouseUp] : [.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            if type == .leftMouseDragged { pointer.x += move }
            hud.panel.sendEvent(NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: 0,
                windowNumber: hud.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }
    for offer in [CapsuleOffer(heard: "塞佛", written: "赛佛"), CapsuleOffer(heard: "塞佛", written: "Sayfall", replaced: "赛佛"),
                  CapsuleOffer(heard: "塞佛", written: "赛佛", done: true)] {
        hud.show(offer, near: nowhere, duration: 5) { ended += 1 }
        pressed = []
        offer.buttons.forEach { press($0) }
        check(pressed == offer.buttons && hud.panel.isVisible)
        send(.leftMouseDown); send(.leftMouseUp)
        check(pressed == offer.buttons)
        check(hud.capsule.accessibilityCustomActions()?.count == offer.buttons.count)
    }
    press(.undo, move: 30)
    check(pressed == [.undo])
    hud.capsule.pointer = { pointer }
    send(.leftMouseDown, clicks: 2); send(.leftMouseUp, clicks: 2)
    check(!app.isActive && !hud.panel.isKeyWindow && NSWorkspace.shared.frontmostApplication?.processIdentifier == front && ended == 0)
    hud.show(CapsuleOffer(heard: "塞佛", written: "赛佛"), near: nowhere, duration: 0.05) { ended += 1 }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
    check(ended == 1 && !hud.panel.isVisible)
    record()
    check(hud.capsule.offer == nil && hud.capsule.accessibilityCustomActions() == nil && hud.panel.frame.width == 284)
    hud.hideNow()
    // Hiding Sayfall from its menu must not hide the capsule of the next dictation.
    check(!hud.panel.canHide && !hud.hintPanel.canHide)
    // The system outline and shadow must follow the capsule. A window treated as a rectangle gets a
    // light frame at its corners in dark mode. Captures only our own panel, moved off screen.
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") {
        let capture = unsafeBitCast(symbol, to: Capture.self)
        for (window, radius) in [(hud.panel as NSPanel, 19), (hud.hintPanel as NSPanel, 12)] {
            record()
            hud.hint("未找到输入框，结束后需手动粘贴")
            window.appearance = NSAppearance(named: .darkAqua)
            window.alphaValue = 1
            window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
            window.invalidateShadow()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
            let image = NSBitmapImageRep(cgImage: capture(.null, 8, UInt32(window.windowNumber), 8)!.takeRetainedValue())
            // Shadows are black. Any visible color belongs to the capsule or to an outline.
            func lit(_ x: Int, _ y: Int) -> Bool {
                guard let c = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                return c.brightnessComponent * c.alphaComponent > 0.05
            }
            let rows = (0..<image.pixelsHigh).filter { lit(image.pixelsWide / 2, $0) }
            let middle = (rows.first! + rows.last!) / 2
            let left = (0..<image.pixelsWide).first { lit($0, middle) }!
            let corner = radius / 4 * (image.pixelsWide / Int(window.frame.width))
            check(rows.count > radius)
            check(!(0..<corner).contains { a in (0..<corner).contains { lit(left + a, rows.first! + $0) } })
            window.alphaValue = 0
            hud.hideNow()
        }
    }
    print("Passed \(count - prior) floating panel checks")
}

// Render the production view in memory with fixture peaks, without opening a window or an audio device.
if CommandLine.arguments.contains("--render") {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let peaks: [Float] = [0.02,0.05,0.19,0.40,0.08,0.03,0.08,0.2,0.05,0.02,0.01,
                          0.04,0.12,0.38,0.3,0.15,0.05,0.02,0.05,0.08,0.025,0.01]
    for (language, suffix) in [(AppLanguage.hans, ""), (.hant, "-zh-Hant"), (.en, "-en"), (.ja, "-ja"), (.es, "-es"), (.fr, "-fr"), (.pt, "-pt")] {
        L10n.current = language
        let size = NSSize(width: 744, height: 268)
        let image = NSImage(size: NSSize(width:size.width * 2, height:size.height * 2))
        image.lockFocusFlipped(true)
        let scale = NSAffineTransform()
        scale.scale(by: 2)
        scale.concat()
        for (column, name) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
            let x = CGFloat(column) * 372
            NSColor(white: column == 0 ? 0.87 : 0.16, alpha: 1).setFill()
            NSRect(x:x, y:0,width:372,height:size.height).fill()
            let view = CapsuleView(frame: NSRect(x:0,y:0,width:CapsuleLayout.width,height:CapsuleLayout.height))
            view.appearance = NSAppearance(named:name)
            view.appearance?.performAsCurrentDrawingAppearance {
                for row in 0..<4 {
                    if row < 2 { // The second one is about to reach its limit.
                        view.start(mode: row == 0 ? .prompt : .raw, escape:row == 0 || language == .hans, instruction:L("松开后输入"))
                        for peak in peaks { view.advance(peak: row == 0 ? peak : 0, seconds:row == 0 ? 8 : 92, limit: 120) }
                    } else {
                        _ = view.status(row == 2 ? L("正在本机识别…") : L("没出现？按 ⌘V"))
                    }
                    NSGraphicsContext.saveGraphicsState()
                    let shift = NSAffineTransform()
                    shift.translateX(by:x+44,yBy:CGFloat(row)*57+10)
                    shift.concat()
                    view.draw(view.bounds)
                    NSGraphicsContext.restoreGraphicsState()
                }
                let hint = HintView()
                hint.text = L("未找到输入框，结束后需手动粘贴")
                hint.frame = NSRect(x: 0, y: 0, width: hint.fittingWidth, height: HintView.height)
                hint.appearance = NSAppearance(named: name)
                NSGraphicsContext.saveGraphicsState()
                let shift = NSAffineTransform()
                shift.translateX(by: x + (372 - hint.frame.width) / 2, yBy: 236)
                shift.concat()
                hint.draw(hint.bounds)
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data:image.tiffRepresentation!)!
        try bitmap.representation(using:.png, properties:[:])!.write(to:URL(fileURLWithPath:".build/capsule-preview\(suffix).png"))
    }
    L10n.current = .hans
}
