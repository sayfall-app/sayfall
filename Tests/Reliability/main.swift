import AppKit
import AVFoundation
import AudioToolbox

var checks = 0
func expect(_ ok: Bool, line: UInt = #line) {
    precondition(ok, "Reliability check failed at line \(line)")
    checks += 1
}
func target(pid: pid_t = 19, bundle: String? = "com.apple.TextEdit",
            field: NSString? = "field-1", window: NSString? = "window-1",
            trusted: Bool = true, role: String? = "AXTextArea", subrole: String? = nil,
            terminal: Bool = false, selection: NSRange? = NSRange(location: 2, length: 0)) -> FocusTarget {
    FocusTarget(pid: pid, bundleID: bundle, trusted: trusted, field: field, window: window,
                role: role, subrole: subrole, terminalField: terminal, selection: selection)
}
extension Destination { init(focus: FocusTarget) { self.focus = focus } }
let start = target()
expect(start.matches(target()))
expect(target(selection: nil).matches(target(selection: nil)))
expect(target(role: "AXTextField").identifiable)
expect(target(role: "AXComboBox").identifiable)
expect(target(role: "AXTerminal", terminal: true).identifiable)
// Built-in terminals in the interface languages and other common ones. Ordinary fields must not match.
for text in ["terminal", "Terminal 1, zsh", "终端", "集成终端", "終端機", "ターミナル", "ﾀｰﾐﾅﾙ", "端末", "Terminal intégré", "terminál",
             "터미널", "Терминал", "термінал", "Τερματικό"] { expect(isTerminalDescription(text)) }
for text in ["", "text entry area", "文本输入区", "テキスト入力領域", "zone de saisie de texte", "área de entrada de texto", "editor"] {
    expect(!isTerminalDescription(text))
}
for other in [target(pid: 0), target(pid: 20), target(bundle: "com.apple.Terminal"),
              target(field: nil), target(window: nil), target(field: "field-2"),
              target(window: "window-2"), target(trusted: false), target(role: nil),
              target(role: "AXGroup"), target(role: "AXWebArea"), target(role: "AXButton"),
              target(field: "window-1"), target(subrole: "AXSecureTextField"),
              target(terminal: true), target(selection: nil),
              target(selection: NSRange(location: 3, length: 0)),
              target(selection: NSRange(location: 2, length: 1))] {
    expect(!start.matches(other) && !other.matches(start))
}
for unknown in [target(field: nil), target(window: nil), target(field: nil, window: nil),
                target(trusted: false), target(role: "AXWindow"), target(role: "AXGroup"),
                target(subrole: "AXSecureTextField")] {
    expect(!unknown.matches(unknown))
}
// An unknown input in a known window may get a paste attempt. Everything clearly not an input may not.
let vague = target(field: nil, role: nil, selection: nil)
for open in [vague, target(role: "AXGroup"), target(role: "AXWebArea"), target(role: "AXWindow"),
             target(role: "AXScrollArea"), target(field: "window-1", role: "AXWindow"), target(role: nil)] {
    expect(open.allowsAttempt && open.allowsAttempt(at: open))
}
for closed in [target(field: nil, window: nil, role: nil), target(pid: 0, field: nil), target(field: nil, trusted: false),
               target(role: "AXButton"), target(role: "AXOutline"), target(role: "AXTable"), target(role: "AXList"),
               target(role: "AXSomethingNew"), target(role: "AXGroup", terminal: true),
               target(role: "AXGroup", subrole: "AXSecureTextField"), target()] {
    expect(!closed.allowsAttempt && !closed.allowsAttempt(at: closed))
}
expect(vague.allowsAttempt(at: target())) // The input became readable in the meantime.
for moved in [target(pid: 20, field: nil), target(bundle: "com.apple.Notes", field: nil), target(field: nil, window: "window-2"),
              target(field: nil, window: nil), target(window: "window-2"), target(role: "AXButton"), target(terminal: true),
              target(subrole: "AXSecureTextField"), target(field: nil, trusted: false)] {
    expect(!vague.allowsAttempt(at: moved))
}
// Text that appears needs no message. A dropped polish or anything the user must act on does.
expect(PasteOutcome.sent.notice(fallback: false) == nil)
expect(PasteOutcome.tried.notice(fallback: false)! == ("没出现？按 ⌘V", 1.2))
for other in [PasteOutcome.copied, .moved, .copyFailed, .conflict] {
    expect(other.notice(fallback: false)! == (other.message, 3))
}
for any in [PasteOutcome.sent, .tried, .copied] {
    expect(any.notice(fallback: true)! == ("已保留润色前文字 · " + any.message, 3))
}
// WeChat takes the paste without showing its input. Only the reminder after an attempt is left out there.
let weChat = "com.tencent.xinWeChat"
expect(PasteOutcome.tried.notice(fallback: false, app: weChat) == nil)
expect(PasteOutcome.tried.notice(fallback: true, app: weChat)! == ("已保留润色前文字", 3))
expect(PasteOutcome.tried.notice(fallback: false, app: "com.apple.Notes")! == ("没出现？按 ⌘V", 1.2))
for other in [PasteOutcome.copied, .moved, .copyFailed, .conflict] {
    expect(other.notice(fallback: false, app: weChat)! == (other.message, 3))
}
// Clicks and typing since recording began. The shortcut and its repeats do not count.
do {
    var clicks: UInt32 = 7, keys: UInt32 = .max
    var held = InputActivity(holding: true) { (clicks, keys) }
    expect(held.undisturbed)
    keys &+= 30
    expect(held.undisturbed)
    held.shortcut(down: false)
    expect(held.undisturbed)
    keys &+= 1
    expect(!held.undisturbed) // Typed after the release.
    var toggled = InputActivity(holding: true) { (clicks, keys) }
    toggled.shortcut(down: false)
    keys &+= 1
    toggled.shortcut(down: true)
    keys &+= 5
    toggled.shortcut(down: false)
    expect(toggled.undisturbed)
    var unseen = InputActivity(holding: false) { (clicks, keys) }
    unseen.shortcut(down: true) // The system may not count a shortcut at all.
    unseen.shortcut(down: false)
    expect(unseen.undisturbed)
    var typed = InputActivity(holding: false) { (clicks, keys) }
    keys &+= 2
    typed.shortcut(down: true)
    typed.shortcut(down: false)
    expect(!typed.undisturbed) // Typing before the second press is not forgotten.
    let clicked = InputActivity(holding: true) { (clicks, keys) }
    clicks += 1
    expect(!clicked.undisturbed)
}

// Looking again for an input that the app exposes late.
let blank = target(field: nil, role: nil, selection: nil)
func search(_ focus: FocusTarget = blank) -> TargetSearch { TargetSearch(focus, at: 100)! }
expect(TargetSearch(start, at: 0) == nil)
expect(TargetSearch(target(trusted: false), at: 0) == nil)
expect(TargetSearch(target(subrole: "AXSecureTextField"), at: 0) == nil)
expect(search().check(blank, at: 100.3) == .waiting)
expect(search().check(target(), at: 102) == .found)
expect(search().check(target(role: "AXButton"), at: 101) == .waiting)
expect(search().check(blank, at: 102.5) == .missing)
expect(search().check(target(), at: 102.6) == .missing)
// Never follow the user to another app or window.
expect(search().check(target(pid: 20), at: 101) == .missing)
expect(search().check(target(bundle: "com.apple.Notes"), at: 101) == .missing)
expect(search().check(target(window: "window-2"), at: 101) == .missing)
expect(search().check(target(subrole: "AXSecureTextField"), at: 101) == .secure)
// A start without a window cannot prove that a later input belongs to the same place.
expect(search(target(field: nil, window: nil)).check(target(), at: 101) == .waiting)
expect(search(target(field: nil, window: nil)).check(target(), at: 102.5) == .missing)

var capture = CaptureBuffer()
// Built-in mic 87 and output 80, as in the default aggregate on a MacBook.
func route(_ members: [UInt32]) -> UInt32? {
    let inputs: [UInt32: Bool] = [87: true, 80: false, 92: true]
    return AudioInput.onlyInput(in: members) { inputs[$0] }
}
expect(route([87,80]) == 87)
expect(route([80,87]) == 87)
expect(route([87]) == 87)
expect(route([80]) == nil)
expect(route([]) == nil)
expect(route([87,92]) == nil)
expect(route([87,99]) == nil)
expect(route([0,87]) == nil)
let builtIn = AudioInput(id: "test", device: 87, name: "MacBook Pro Microphone", builtIn: true)
expect(builtIn.displayName == "内置麦克风 · MacBook Pro Microphone")
expect(AudioInput(id: "test2", device: 92, name: "USB", builtIn: false).displayName == "USB")
capture.start(device: 87, rate: 44100, meterOnly: true, now: 9)
expect(capture.healthy(now: 9.1, running: true, selected: 87, actual: route([87,80])))
expect(!capture.healthy(now: 9.1, running: true, selected: 87, actual: route([92,80])))
expect(!capture.healthy(now: 9.1, running: true, selected: 92, actual: route([87,80])))
_ = capture.stop()
func begin(meter: Bool = false) {
    capture.start(device: 42, rate: 48_000, meterOnly: meter, now: 10)
}
func append(_ samples: [Float], at time: Double = 10.2, rate: Double = 48_000) {
    samples.withUnsafeBufferPointer { capture.append($0, rate: rate, now: time) }
}
func connected(_ time: Double = 10.3, running: Bool = true, selected: UInt32? = 42, actual: UInt32? = 42) -> Bool {
    capture.healthy(now: time, running: running, selected: selected, actual: actual)
}
expect(!connected())
begin()
expect(connected())
expect(!connected(running: false))
expect(!connected(selected: nil))
expect(!connected(selected: 44))
expect(!connected(actual: nil))
expect(!connected(actual: 44))
append([])
expect(!connected(12.5))
capture.engineStarted(now: 13)
expect(connected(13.1))
append([0.1], at: 13.2)
expect(connected(13.3) && capture.stop().0 == [0.1])
begin(meter: true)
append([0.2, -0.4, 0.1])
expect(capture.readPeak() == 0.4)
expect(capture.readPeak() == 0)
expect(capture.stop().0.isEmpty)
begin()
append([0.3])
append([0.2], at: 12.8)
expect(!connected(12.9) && capture.stop().0.isEmpty)
begin()
append([0.3])
append([0.2], rate: 44_100)
expect(!connected() && capture.stop().0.isEmpty)
begin()
append([0.5, .nan])
expect(!connected() && capture.stop().0.isEmpty)
append([0.8]) // Late buffer from a stopped session.
begin()
append([0.1, 0.2])
append([0.3])
let (samples, rate) = capture.stop()
expect(samples == [0.1, 0.2, 0.3] && rate == 48_000)
expect(!connected() && capture.stop().0.isEmpty)

var gesture = RecordingGesture()
func press(_ time: Double) -> RecordingGesture.Action {
    gesture.press(at: time, smart: true, doubleTap: true)
}
func release(_ time: Double) -> RecordingGesture.Action { gesture.release(at: time, doubleTap: true) }
expect(press(5) == .start)
expect(release(4.9) == .none && gesture.recording)
expect(release(5.1) == .discard)
expect(press(5) == .none)
expect(press(5.45) == .start && gesture.phase == .continuous)
expect(release(5.5) == .none && gesture.recording)
expect(gesture.cancel() == .discard)
expect(gesture.stop() == .none && release(6) == .none)
expect(press(7) == .start && release(7.25) == .submit)
expect(press(.nan) == .none)
gesture.suppressUntilRelease(at: 8)
expect(release(7.9) == .none && press(8.2) == .none)
expect(release(8.3) == .none && press(9) == .start)
var monitor = ReleaseCheck()
expect(monitor.missingRelease(at: 9.5, pressed: false) == nil)
expect(monitor.missingRelease(at: 9.54, pressed: true) == nil)
expect(monitor.missingRelease(at: 9.6, pressed: false) == nil)
expect(monitor.missingRelease(at: 9.64, pressed: false) == nil)
let up = monitor.missingRelease(at: 9.68, pressed: false)
expect(up == 9.6)
expect(release(up!) == .submit && release(9.7) == .none)
expect(gesture.stop() == .none)
print("Passed \(checks) focus, capture and event checks")

// On a Mac with a default input. Inspect and bind a private engine, never start it.
if CommandLine.arguments.contains("--audio-route") {
    let prior = checks
    let engine = AVAudioEngine()
    let input = engine.inputNode
    guard let unit = input.audioUnit, let id = AudioInput.current(""),
          let device = AudioInput.devices().first(where: { $0.device == id }) else {
        fatalError("No default input available for the local route test")
    }
    expect(AudioInput.routedInput(unit, selected: id) == id)
    print("Default input:", device.displayName)
    expect(AudioInput.current(device.id) == id)
    var explicit = id
    let size = UInt32(MemoryLayout.size(ofValue: explicit))
    expect(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                &explicit, size) == noErr)
    expect(AudioInput.routedInput(unit, selected: id) == id)
    expect(AudioInput.current("") == id && !engine.isRunning)
    print("Passed \(checks - prior) device route checks without capture")
}

// Integration tests use an isolated named pasteboard and private post callback.
// No keyboard events, general clipboard, microphones or external windows.
if CommandLine.arguments.contains("--pasteboard") {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let buffer = PasteBuffer(board)
    let prior = checks
    var posts = [String]()
    func put(_ text: String) {
        board.clearContents()
        expect(board.setString(text, forType: .string))
    }
    func send(_ text: String, since initial: Int? = nil, validate: () -> Bool = { true }) -> Bool {
        buffer.send(text, since: initial ?? buffer.stamp, validate: validate) {
            posts.append(board.string(forType: .string) ?? "missing")
        }
    }
    board.clearContents()
    expect(send("空剪贴板"))
    buffer.restore(buffer.stamp)
    expect(board.string(forType: .string) == nil)
    put("原始内容")
    let initial = buffer.stamp
    expect(!send("切换输入框", validate: { start.matches(target(field: "second")) }))
    expect(initial == buffer.stamp && board.string(forType: .string) == "原始内容")
    put("新复制")
    expect(!send("迟到结果", since: initial))
    expect(!send("冲突", validate: { put("准备粘贴时复制"); return true }))
    expect(board.string(forType: .string) == "准备粘贴时复制")
    expect(send("第一段"))
    let first = buffer.stamp
    expect(send("第二段"))
    let second = buffer.stamp
    buffer.restore(first)
    expect(board.string(forType: .string) == "第二段")
    buffer.restore(second)
    expect(buffer.unchanged(since: second) && board.string(forType: .string) == "准备粘贴时复制")
    expect(send("第三段", since: second))
    let third = buffer.stamp
    put("用户最新复制")
    buffer.restore(third)
    expect(!buffer.unchanged(since: third) && board.string(forType: .string) == "用户最新复制")
    expect(posts == ["空剪贴板", "第一段", "第二段", "第三段"])
    let a = NSPasteboardItem(), b = NSPasteboardItem()
    _ = a.setString("一", forType: .string)
    _ = a.setData(Data([1, 2, 3]), forType: .init("org.sayfall.test"))
    _ = b.setString("二", forType: .string)
    board.clearContents()
    expect(board.writeObjects([a,b]))
    expect(send("测试还原"))
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.85))
    expect(board.pasteboardItems?.map { $0.string(forType: .string) } == ["一","二"])
    expect(board.pasteboardItems?.first?.data(forType: .init("org.sayfall.test")) == Data([1,2,3]))
    // A declared format can have no data. Keep the readable ones instead of refusing to paste.
    final class NoData: NSObject, NSPasteboardItemDataProvider {
        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                        provideDataForType type: NSPasteboard.PasteboardType) {}
    }
    let provider = NoData()
    let partial = NSPasteboardItem()
    _ = partial.setString("可读内容", forType: .string)
    _ = partial.setDataProvider(provider, forTypes: [.tiff])
    board.clearContents()
    expect(board.writeObjects([partial]))
    expect(send("部分格式"))
    buffer.restore(buffer.stamp)
    expect(board.string(forType: .string) == "可读内容")
    // Nothing readable could be restored, so leave the user's clipboard alone.
    let unreadable = NSPasteboardItem()
    _ = unreadable.setDataProvider(provider, forTypes: [.tiff])
    board.clearContents()
    expect(board.writeObjects([unreadable]))
    let untouched = buffer.stamp
    expect(!send("不可读") && buffer.stamp == untouched)
    // No input from start to end: copy once, unless the user copied something meanwhile.
    var copied = [String](), message = ""
    func insert(_ focus: FocusTarget, since stamp: Int, copies: Bool = true) {
        insertAfterRelease("听写", into: Destination(focus: focus), clipboard: stamp, buffer: buffer,
                           copy: { copied.append($0); return copies }) { message = $0.message }
    }
    put("旧内容")
    insert(blank, since: buffer.stamp)
    expect(copied == ["听写"] && message == "已复制，请按 ⌘V 粘贴")
    insert(blank, since: buffer.stamp, copies: false)
    expect(copied.count == 2 && message == "复制失败，请从菜单重试")
    let stopped = buffer.stamp
    put("停止后复制")
    insert(blank, since: stopped)
    expect(copied.count == 2 && message == "剪贴板已改变，请从菜单复制上次结果")
    // The input existed but is gone: no paste, but ⌘V must bring the new text. This pid is not frontmost.
    insert(target(pid: 1), since: buffer.stamp)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.9)) // Allows for a held modifier.
    expect(copied.count == 3 && copied.last == "听写" && message == "输入位置变了，已复制，请按 ⌘V 粘贴")
    // Another field, another window, a moved cursor, or no input any more. Never a key press.
    for elsewhere in [target(field: "other"), target(window: "window-2"), target(selection: NSRange(location: 9, length: 0)), blank, vague] {
        for (user, wanted) in [(false, "输入位置变了，已复制，请按 ⌘V 粘贴"), (true, "剪贴板已改变，请从菜单复制上次结果")] {
            put("更早的内容")
            let stamp = buffer.stamp
            if user { put("停止后复制") }
            var keys = 0
            message = ""
            insertAfterRelease("新文字", into: Destination(focus: target()), clipboard: stamp, buffer: buffer,
                               copy: { put($0); return true }, focus: { elsewhere }, press: { _ in keys += 1; return true }) { message = $0.message }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            if message.isEmpty { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.9)) } // A held modifier.
            expect(message == wanted && keys == 0 && board.string(forType: .string) == (user ? "停止后复制" : "新文字"))
        }
    }
    put("停止后复制")
    // Unknown input in the same window: the text goes to the clipboard first and stays there.
    var pressed = [pid_t](), now = vague, calm = true
    func attempt(_ start: FocusTarget = vague, copies: Bool = true) -> String {
        message = ""
        insertAfterRelease("尝试", into: Destination(focus: start), clipboard: buffer.stamp, buffer: buffer,
                           copy: { put($0); return copies }, undisturbed: { calm }, focus: { now },
                           press: { pid in
                               expect(board.string(forType: .string) == "尝试")
                               pressed.append(pid)
                               return true
                           }) { message = $0.message }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        return message
    }
    expect(attempt() == "没出现？按 ⌘V" && pressed == [19])
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.8)) // Longer than the usual restore.
    expect(board.string(forType: .string) == "尝试")
    let copiedOnly = "已复制，请按 ⌘V 粘贴"
    calm = false
    expect(attempt() == copiedOnly)
    calm = true
    now = target(field: nil, window: "window-2")
    expect(attempt() == copiedOnly)
    now = target(role: "AXButton")
    expect(attempt() == copiedOnly && attempt(now) == copiedOnly)
    now = vague
    expect(attempt(copies: false) == "复制失败，请从菜单重试" && pressed == [19])
    print("Passed \(checks - prior) private pasteboard checks")
}

// Exercise real AppKit first responders and text insertion in a private, offscreen
// window. No AX permissions, global pasteboard or synthetic key presses needed.
if CommandLine.arguments.contains("--editor") {
    let prior = checks
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                         styleMask: [.titled], backing: .buffered, defer: false)
    let left = NSTextView(frame: NSRect(x: 0, y: 0, width: 180, height: 200))
    let right = NSTextView(frame: NSRect(x: 200, y: 0, width: 180, height: 200))
    for editor in [left, right] {
        editor.isRichText = false
        panel.contentView?.addSubview(editor)
    }
    func current() -> FocusTarget {
        let view = panel.firstResponder as! NSTextView
        return FocusTarget(pid: getpid(), bundleID: "private.sayfall.test", trusted: true,
                           field: view, window: panel, role: view.accessibilityRole()?.rawValue,
                           subrole: nil, terminalField: false, selection: view.selectedRange())
    }
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.clearContents()
    let buffer = PasteBuffer(board)
    expect(panel.makeFirstResponder(left))
    let original = current()
    func submit() -> Bool {
        buffer.send("明天下午三点开会。", since: buffer.stamp,
                    validate: { original.matches(current()) }, post: {
            let editor = panel.firstResponder as! NSTextView
            expect(editor.readSelection(from: board, type: .string))
        })
    }
    expect(panel.makeFirstResponder(right))
    expect(!submit() && left.string.isEmpty && right.string.isEmpty)
    expect(panel.makeFirstResponder(left))
    expect(submit())
    expect(left.string == "明天下午三点开会。" && right.string.isEmpty)
    expect(!submit() && left.string == "明天下午三点开会。")
    buffer.restore(buffer.stamp)
    print("Passed \(checks - prior) offscreen AppKit editor checks")
}
