import AppKit
import AVFoundation
import AudioToolbox

var checks = 0
func expect(_ ok: Bool, line: UInt = #line) {
    precondition(ok, "Reliability check failed at line \(line)")
    checks += 1
}

// Pretend output devices kept in a file, so other processes see them too. No real volume is touched.
struct FakeOutput: Codable { var volume: Float?; var muted: Bool? }
struct FakeSound: SoundDevices {
    let file: URL
    var steps: Float = 16
    struct State: Codable { var standard: String?; var outputs: [String: FakeOutput] }
    var state: State {
        get { try! JSONDecoder().decode(State.self, from: Data(contentsOf: file)) }
        nonmutating set { try! JSONEncoder().encode(newValue).write(to: file, options: .atomic) }
    }
    func standard() -> String? { state.standard }
    func volume(_ uid: String) -> Float? { state.outputs[uid]?.volume }
    func muted(_ uid: String) -> Bool? { state.outputs[uid]?.muted }
    func setVolume(_ uid: String, _ value: Float) { if volume(uid) != nil { state.outputs[uid]!.volume = (value * steps).rounded() / steps } }
    func setMuted(_ uid: String, _ value: Bool) { if muted(uid) != nil { state.outputs[uid]!.muted = value } }
}
if let at = CommandLine.arguments.firstIndex(of: "--sound-guard") {
    SoundGuard.serve(FakeSound(file: URL(fileURLWithPath: CommandLine.arguments[at + 1])), save: { _ in })
}
if let at = CommandLine.arguments.firstIndex(of: "--sound-crash") {
    // Stands in for the app: changes the sound and never gets to take it back.
    let path = CommandLine.arguments[at + 1], choice = OtherSoundChoice(rawValue: Int(CommandLine.arguments[at + 2])!)!
    let watcher = SoundGuard(executable: Bundle.main.executableURL, arguments: ["--sound-guard", path])
    let sound = OtherSound(devices: FakeSound(file: URL(fileURLWithPath: path)), changes: [], save: { watcher.watch($0) }, later: { _ in })
    sound.begin(choice)
    if CommandLine.arguments.contains("--ends") { sound.finish(); watcher.watch([]) }
    print("ready"); fflush(stdout)
    while true { sleep(1) }
}
/// A Bluetooth headset with one volume and mute switch for music and another for speech, as macOS keeps them.
/// What arrives before it is connected for speech is noted by the system but never heard.
final class FakeHeadset: SoundDevices {
    struct Mode: Equatable { var level: Float = 0.5, off = false }
    var music = Mode(level: 0.375), speech = Mode()
    var talking = false, linked = true, obeysMute = true, slow = false, gone = false
    private var heard: Float = 0.375, silent = false, shown: Float?
    /// The largest step up that could be heard.
    var jump: Float = 0
    private var mode: Mode { get { talking ? speech : music } set { if talking { speech = newValue } else { music = newValue } } }
    var loudness: Float { silent ? 0 : heard }
    var untouched: Bool { music == Mode(level: 0.375) && speech == Mode() }
    func standard() -> String? { gone ? nil : "headset" }
    func speaking(_ uid: String) -> Bool { !gone && talking }
    func volume(_ uid: String) -> Float? { defer { shown = nil }; return gone ? nil : shown ?? mode.level }
    func muted(_ uid: String) -> Bool? { gone ? nil : mode.off }
    func setVolume(_ uid: String, _ value: Float) {
        if gone { return }
        if slow { shown = mode.level }
        let before = loudness
        if linked, value != mode.level { heard = value }
        mode.level = value
        jump = max(jump, loudness - before)
    }
    func setMuted(_ uid: String, _ value: Bool) {
        if gone { return }
        let before = loudness
        if linked, obeysMute || !talking, value != mode.off { silent = value }
        mode.off = value
        jump = max(jump, loudness - before)
    }
    func talk() { talking = true; linked = false; heard = 0.5; silent = false; shown = nil }
    func play() { talking = false; linked = true; heard = music.level; silent = music.off; shown = nil }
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
expect(PasteOutcome.partial.notice(fallback: false)! == ("录音中断，已复制录到的部分，请按 ⌘V", 4))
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

// Safari, as measured: the window arrives, the input in a web page is error -25238 until it is asked for alone.
do {
    func failed(_ code: Int32) -> CFTypeRef {
        var error = AXError(rawValue: code) ?? .failure
        return withUnsafeMutableBytes(of: &error) { bytes in
            bytes.storeBytes(of: code, as: Int32.self)
            return AXValueCreate(.axError, bytes.baseAddress!)!
        }
    }
    var asked = [String]()
    let answer: (String) -> CFTypeRef? = { asked.append($0); return $0 == "gone" ? nil : "alone" as CFString }
    let safari = completed(["focus": failed(-25238), "window": "w" as CFString], ask: answer)
    expect(asked == ["focus"] && safari["focus"] as? String == "alone" && safari["window"] as? String == "w")
    // A password field must be noticed there too.
    expect(completed(["subrole": failed(-25238)]) { _ in kAXSecureTextFieldSubrole as CFString }["subrole"] as? String == kAXSecureTextFieldSubrole)
    expect(completed(["gone": failed(-25238)], ask: answer)["gone"] == nil)
    // Ordinary answers and ordinary gaps are not asked again, and a cursor position is not an error.
    asked = []
    var range = CFRange(location: 3, length: 0)
    let plain = completed(["a": failed(-25212), "b": failed(-25205), "c": failed(-25204), "d": AXValueCreate(.cfRange, &range)!, "e": "x" as CFString], ask: answer)
    expect(asked.isEmpty && plain.count == 5 && CFGetTypeID(plain["d"]!) == AXValueGetTypeID())
}
// A start without a window cannot prove that a later input belongs to the same place.
expect(search(target(field: nil, window: nil)).check(target(), at: 101) == .waiting)
expect(search(target(field: nil, window: nil)).check(target(), at: 102.5) == .missing)

// Other sound while recording.
let soundFolder = FileManager.default.temporaryDirectory.appendingPathComponent("sayfall-sound-\(getpid())")
try FileManager.default.createDirectory(at: soundFolder, withIntermediateDirectories: true)
do {
    let fake = FakeSound(file: soundFolder.appendingPathComponent("devices.json"))
    var disk = [SoundChange](), waiting = [() -> Void](), rests = 0
    func set(_ volume: Float?, _ muted: Bool? = false) {
        fake.state = .init(standard: "speakers", outputs: ["speakers": FakeOutput(volume: volume, muted: muted), "headset": FakeOutput(volume: 0.5, muted: false)])
    }
    func open(_ changes: [SoundChange] = []) -> OtherSound {
        waiting = []
        return OtherSound(devices: fake, changes: changes, save: { disk = $0 }, later: { waiting.append($0) }, idle: { rests += 1 })
    }
    func look() { let now = waiting; waiting = []; now.forEach { $0() } }
    func now(_ uid: String = "speakers") -> FakeOutput { fake.state.outputs[uid]! }

    // Down and back at once, then forgotten after the second look.
    set(0.75); var sound = open()
    sound.begin(.lower)
    expect(now().volume! < 0.2 && now().volume! > 0 && now().muted == false && disk.count == 1 && disk[0].before == 0.75)
    sound.end()
    expect(now().volume == 0.75 && !disk.isEmpty)
    look()
    expect(now().volume == 0.75 && disk.isEmpty && rests == 1)
    sound.end(); look() // Ending twice, or without a beginning, does nothing.
    expect(now().volume == 0.75)
    sound.begin(.mute)
    expect(now().muted == true && now().volume == 0.75)
    sound.end()
    expect(now().muted == false)
    look()
    expect(disk.isEmpty)
    sound.begin(.keep); expect(now().volume == 0.75 && now().muted == false); sound.end()

    // Many short recordings never add up, also when the next one starts before the second look.
    for _ in 0..<6 { sound.begin(.lower); expect(now().volume! < 0.2); sound.end(); expect(now().volume == 0.75) }
    look(); expect(now().volume == 0.75 && disk.isEmpty)
    // The second look of the last recording leaves the next one alone.
    sound.begin(.lower); sound.end(); sound.begin(.lower)
    look(); expect(now().volume! < 0.2)
    sound.end(); look(); expect(now().volume == 0.75 && disk.isEmpty)

    // The user's own changes win.
    sound.begin(.lower); fake.setVolume("speakers", 0.5); sound.end(); look()
    expect(now().volume == 0.5 && disk.isEmpty)
    sound.begin(.mute); fake.setMuted("speakers", false); fake.setVolume("speakers", 0.25); sound.end(); look()
    expect(now().volume == 0.25 && now().muted == false && disk.isEmpty)
    sound.begin(.lower); sound.end(); fake.setVolume("speakers", 1); look()
    expect(now().volume == 1)
    // Silent already: nothing to do and nothing to undo.
    for (volume, muted) in [(Float(0), false), (0.5, true)] {
        set(volume, muted); sound = open()
        for choice in [OtherSoundChoice.lower, .mute] { sound.begin(choice); expect(now().volume == volume && now().muted == muted && disk.isEmpty); sound.end(); look() }
        expect(now().volume == volume && now().muted == muted)
    }

    // Almost silent: before and after are nearly the same, and still it comes back.
    for volume in [Float(0.0156), 0.02, 0.024, 0.03] {
        for choice in [OtherSoundChoice.lower, .mute] {
            var fine = fake; fine.steps = 10_000
            set(volume, nil); waiting = []
            sound = OtherSound(devices: fine, changes: [], save: { disk = $0 }, later: { waiting.append($0) })
            sound.begin(choice); expect(now().volume! < volume / 2)
            sound.end(); look(); expect(abs(now().volume! - volume) < 0.0002 && disk.isEmpty)
        }
    }

    // Another output in the middle: the first one comes back, the new one is left alone.
    set(0.75); sound = open()
    sound.begin(.lower); fake.state.standard = "headset"; sound.end(); look()
    expect(now().volume == 0.75 && now("headset").volume == 0.5 && disk.isEmpty)
    // Unplugged in the middle: remembered, also over a new launch, until it is back.
    set(0.75); sound = open()
    sound.begin(.lower)
    let low = now(), before = rests
    fake.state.outputs["speakers"] = nil; fake.state.standard = "headset"
    sound.end(); look()
    expect(disk.count == 1 && rests == before + 1 && now("headset").volume == 0.5)
    sound = open(disk); sound.settle(); look()
    expect(disk.count == 1)
    fake.state.outputs["speakers"] = low; sound.settle(); look()
    expect(now().volume == 0.75 && disk.isEmpty)
    // A headset that ignores the first attempt gets a second one.
    set(0.75); sound = open()
    sound.begin(.lower); let quiet = now().volume; sound.end(); fake.state.outputs["speakers"]!.volume = quiet; look()
    expect(now().volume == 0.75 && disk.isEmpty)

    // After a crash, at whatever point it happened.
    for (after, volume) in [(Float?.none, Float(0.125)), (nil, 0.75), (0.125, 0.125), (0.125, 0.75)] {
        set(volume); sound = open([SoundChange(uid: "speakers", mutes: false, before: 0.75, after: after)]); sound.settle(); look()
        expect(now().volume == 0.75 && disk.isEmpty)
    }
    set(0.5); sound = open([SoundChange(uid: "speakers", mutes: false, before: 0.75, after: 0.125)]); sound.settle(); look()
    expect(now().volume == 0.5) // Changed by hand since.
    set(0.75, true); sound = open([SoundChange(uid: "speakers", mutes: true, before: 0)]); sound.settle(); look()
    expect(now().muted == false && disk.isEmpty)
    set(0.75); sound = open(); sound.begin(.lower); sound.finish()
    expect(now().volume == 0.75 && disk.isEmpty)

    // Devices the system cannot change, or only in part.
    set(nil, nil); sound = open()
    expect(!OtherSound.adjustable(.lower, fake) && !OtherSound.adjustable(.mute, fake) && OtherSound.adjustable(.keep, fake))
    sound.begin(.lower); sound.end(); sound.begin(.mute); sound.end(); look(); expect(disk.isEmpty)
    set(0.75, nil); sound = open()
    expect(OtherSound.adjustable(.mute, fake))
    sound.begin(.mute); expect(now().volume == 0); sound.end(); look(); expect(now().volume == 0.75)
    set(nil, false); expect(!OtherSound.adjustable(.lower, fake) && OtherSound.adjustable(.mute, fake))
    fake.state.standard = nil; sound = open(); sound.begin(.lower); sound.end(); expect(disk.isEmpty)
}
// A Bluetooth headset that changes to its microphone mode while the sound goes down.
for choice in [OtherSoundChoice.lower, .mute] {
    for (obeys, slow) in [(true, false), (true, true), (false, false), (false, true)] {
        let headset = FakeHeadset(); headset.obeysMute = obeys; headset.slow = slow
        var disk = [SoundChange](), waiting = [() -> Void]()
        func open() -> OtherSound { waiting = []; return OtherSound(devices: headset, changes: disk, save: { disk = $0 }, later: { waiting.append($0) }) }
        func look() { for _ in 0..<2 { let now = waiting; waiting = []; now.forEach { $0() } } }
        func quiet() -> Bool { choice == .mute ? headset.loudness == 0 : abs(headset.loudness - 0.1) < 0.001 }
        var sound = open()
        // The change to the microphone mode comes before or after the first attempt.
        for early in [true, false, true] {
            if early { headset.talk(); sound.begin(choice) } else { sound.begin(choice); headset.talk() }
            headset.linked = true
            expect(headset.loudness == 0.5) // Lost on the way, as on the real one.
            sound.again()
            expect(quiet() && !disk.isEmpty)
            sound.again() // A second call changes nothing for good.
            expect(quiet())
            headset.jump = 0
            sound.end()
            expect(headset.speech == .init() && headset.loudness == 0.5) // While it is still in this mode.
            if !slow { expect(headset.jump > 0 && headset.jump < 0.07) } // In small steps, or it pops.
            headset.play()
            look()
            // A slow one cannot confirm it in time, so the note stays until the next time.
            expect(headset.untouched && headset.loudness == 0.375 && (slow || disk.isEmpty))
        }
        sound.again() // Too late: the recording is over.
        headset.talk(); headset.linked = true; sound.settle(anyMode: false); look(); headset.play()
        expect(headset.untouched && disk.isEmpty)

        // It leaves the microphone mode before anything is taken back, or the app has died: remembered until the next time.
        for dies in [false, true] {
            headset.talk(); sound.begin(choice); headset.linked = true; sound.again()
            headset.play()
            if dies { OtherSound(devices: headset, changes: disk, save: { disk = $0 }, later: { _ in }).finish(); sound = open(); sound.settle() }
            else { sound.end() }
            look()
            expect(headset.music == .init(level: 0.375) && headset.speech != .init() && !disk.isEmpty)
            // Meanwhile music at any volume, or muted by hand, is left alone.
            headset.music = .init(level: 0, off: true)
            sound.settle(anyMode: false); look()
            expect(headset.music == .init(level: 0, off: true) && !disk.isEmpty)
            headset.music = .init(level: 0.375)
            headset.talk(); headset.linked = true; sound.settle(anyMode: false); look()
            expect(headset.speech == .init() && disk.isEmpty)
            headset.play(); look()
            expect(headset.untouched && disk.isEmpty)
            // The same, but the next time is a recording.
            headset.talk(); sound.begin(choice); headset.linked = true; sound.again(); headset.play(); sound.end(); look()
            expect(!disk.isEmpty)
            sound.begin(choice); headset.talk(); headset.linked = true; sound.again()
            expect(quiet())
            sound.end(); headset.play(); look()
            expect(headset.untouched && (slow || disk.isEmpty))
        }

        // The app dies while the volume comes up, at any step.
        for step in 1...4 {
            var seen = 0, left = [SoundChange]()
            headset.talk()
            let dying = OtherSound(devices: headset, changes: [], save: { disk = $0 }, later: { _ in }, pause: {
                seen += 1
                guard seen == step else { return }
                left = disk
                let level = headset.speech, sound = headset.loudness
                OtherSound(devices: headset, changes: left, save: { left = $0 }, later: { _ in }).finish()
                expect(level.level < 0.5 && sound < 0.5 && headset.speech == .init())
            })
            dying.begin(choice); headset.linked = true; dying.again(); dying.end()
            expect(seen >= step)
            headset.play(); disk = []
            expect(headset.music.level == 0.375)
        }
        // The user has set a volume meanwhile, so there is nothing to bring up.
        headset.talk(); sound = open(); sound.begin(choice); headset.linked = true; sound.again()
        headset.setMuted("headset", false); headset.setVolume("headset", 0.75); _ = headset.volume("headset"); sound.end()
        expect(headset.speech.level == 0.75)
        look(); headset.play(); look(); headset.speech = .init(); disk = []; sound = open()

        // Taken off in the middle.
        headset.talk(); sound.begin(choice); headset.linked = true; sound.again()
        headset.gone = true; sound.end(); look()
        expect(!disk.isEmpty)
        headset.gone = false; headset.play(); sound.settle(anyMode: false); look()
        headset.talk(); headset.linked = true; sound.settle(anyMode: false); look(); headset.play()
        expect(headset.untouched && disk.isEmpty)
    }
    let quiet = FakeHeadset(); quiet.music.off = true
    let sound = OtherSound(devices: quiet, changes: [], save: { _ in }, later: { _ in })
    sound.begin(choice); sound.again(); sound.end()
    expect(quiet.music == .init(level: 0.375, off: true)) // Muted by the user already.
}
// Only a Bluetooth headset that is still there gets a second try, and only at the start.
let again = InputRetry(device: 7, bluetooth: true, started: 100)
expect(again.allows(now: 100.1, device: 7, recorded: 0) && again.allows(now: 102.9, device: 7, recorded: 0.4))
expect(!again.allows(now: 103, device: 7, recorded: 0) && !again.allows(now: 101, device: 7, recorded: 0.5))
expect(!again.allows(now: 101, device: 8, recorded: 0) && !again.allows(now: 101, device: nil, recorded: 0))
expect(!InputRetry(device: 7, bluetooth: false, started: 100).allows(now: 100.1, device: 7, recorded: 0))
do {
    var early = CaptureBuffer()
    early.start(device: 7, rate: 10, meterOnly: false, now: 0)
    [Float](repeating: 0, count: 4).withUnsafeBufferPointer { early.append($0, rate: 10, now: 0.1) }
    expect(!early.live && early.recorded == 0.4)
    [Float(0), 0.001].withUnsafeBufferPointer { early.append($0, rate: 10, now: 0.2) }
    expect(early.live && early.recorded == 0.6)
    early.start(device: 7, rate: 10, meterOnly: false, now: 1)
    expect(!early.live && early.recorded == 0)
}
// A process that is killed while the sound is down. Its guard takes the change back and leaves.
for (choice, ends) in [(OtherSoundChoice.lower, false), (.mute, false), (.lower, true)] {
    let fake = FakeSound(file: soundFolder.appendingPathComponent("crash-\(choice.rawValue)-\(ends).json"))
    fake.state = .init(standard: "speakers", outputs: ["speakers": FakeOutput(volume: 0.75, muted: false)])
    func guards() -> Int {
        let find = Process(), pipe = Pipe()
        find.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); find.arguments = ["-f", "sound-guard " + fake.file.path]; find.standardOutput = pipe
        try! find.run(); let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!; find.waitUntilExit()
        return text.split(separator: "\n").count
    }
    let victim = Process(), output = Pipe()
    victim.executableURL = Bundle.main.executableURL
    victim.arguments = ["--sound-crash", fake.file.path, "\(choice.rawValue)"] + (ends ? ["--ends"] : [])
    victim.standardOutput = output
    try victim.run()
    _ = output.fileHandleForReading.availableData
    let during = fake.state.outputs["speakers"]!
    if ends { usleep(300_000); expect(during.volume == 0.75 && guards() == 0) } // Restored normally, so no guard stays.
    else { expect((choice == .mute ? during.muted == true : during.volume! < 0.2) && guards() == 1) }
    kill(victim.processIdentifier, SIGKILL); victim.waitUntilExit()
    let limit = Date(timeIntervalSinceNow: 3)
    while Date() < limit, fake.state.outputs["speakers"]!.volume != 0.75 || fake.state.outputs["speakers"]!.muted != false || guards() > 0 { usleep(30_000) }
    expect(fake.state.outputs["speakers"]!.volume == 0.75 && fake.state.outputs["speakers"]!.muted == false && guards() == 0)
}
try? FileManager.default.removeItem(at: soundFolder)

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
// The input fails in the middle: a gap, another sample rate or broken samples. What came before survives.
let failures: [() -> Void] = [{ append([0.9], at: 13) }, { append([0.9], rate: 44_100) }, { append([0.9, .nan]) }]
for fail in failures {
    begin()
    append([0.1, 0.2])
    fail()
    append([0.7]) // Nothing after the failure is added.
    expect(!connected())
    let salvaged = capture.salvage()
    expect(salvaged.0 == [0.1, 0.2] && salvaged.1 == 48_000)
    expect(capture.salvage().0.isEmpty && capture.stop().0.isEmpty)
}
begin()
append([0.1, 0.2])
expect(!connected(actual: nil) && capture.salvage().0 == [0.1, 0.2]) // The device is gone.
begin(meter: true)
append([0.5])
expect(capture.salvage().0.isEmpty)
expect(audible([0, -0.01]) && !audible([0, 0.003]) && !audible([]))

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
    // The recording broke off: only copied, and not over something the user copied since.
    put("更早的内容")
    var offered = [String]()
    let broke = buffer.stamp
    expect(copyPartial("前半段", clipboard: broke, buffer: buffer, copy: { offered.append($0); return false }) == .copyFailed)
    expect(copyPartial("前半段", clipboard: broke, buffer: buffer, copy: { put($0); return true }) == .partial)
    expect(board.string(forType: .string) == "前半段" && offered == ["前半段"])
    expect(copyPartial("后来", clipboard: broke, buffer: buffer, copy: { put($0); return true }) == .conflict)
    expect(board.string(forType: .string) == "前半段")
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
