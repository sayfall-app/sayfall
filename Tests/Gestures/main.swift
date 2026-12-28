import Foundation
import Carbon.HIToolbox

var checks = 0
func expect(_ actual: Bool, line: UInt = #line) {
    precondition(actual, "Gesture test failed at line \(line)")
    checks += 1
}
var g = RecordingGesture()
func down(_ time: Double, smart: Bool = true, double: Bool = true) -> RecordingGesture.Action {
    g.press(at: time, smart: smart, doubleTap: double)
}
func up(_ time: Double, double: Bool = true) -> RecordingGesture.Action {
    g.release(at: time, doubleTap: double)
}

// Classic toggle and repeated down notifications.
expect(down(0, smart: false) == .start)
expect(down(0.2, smart: false) == .none)
expect(up(0.4) == .none && g.recording)
expect(down(1, smart: false) == .submit)
expect(up(1.1) == .none && !g.recording)
expect(g.stop() == .none)

// A short tap never submits audio. The second press starts fresh audio.
expect(down(2) == .start)
expect(up(2.1) == .discard && !g.recording)
expect(down(2.3) == .start && g.phase == .continuous)
expect(up(2.34) == .none && g.recording)
expect(down(4) == .submit)
expect(up(4.3) == .none && !g.recording)
expect(up(4.5) == .none)

// Delayed second tap and disabled double tap.
expect(down(5) == .start)
expect(up(5.1) == .discard)
expect(down(6) == .start && g.phase == .held(6))
expect(up(6.25) == .submit)
expect(down(7, double: false) == .start)
expect(up(7.1, double: false) == .discard && g.phase == .idle)
expect(down(7.2, double: false) == .start && g.phase == .held(7.2))
expect(up(7.3, double: false) == .discard)

// Cancellation before key-up, time limit racing key-up, and failed start.
expect(down(8) == .start)
expect(g.cancel() == .discard)
expect(down(8.5) == .none)
expect(up(9) == .none && !g.recording)
expect(down(10) == .start)
expect(g.stop() == .submit)
expect(up(130) == .none)
expect(g.stop() == .none)
expect(down(131) == .start)
expect(g.cancel() == .discard)
expect(up(131.01) == .none)
expect(down(131.1) == .start && g.phase == .held(131.1))
expect(up(132) == .submit)
expect(g.menu() == .start && g.phase == .continuous)
expect(g.menu() == .submit)
expect(g.menu() == .start)
expect(g.cancel() == .discard && !g.recording)
expect(g.cancel() == .none)
expect(down(150) == .start)
expect(up(150.1) == .discard)
expect(g.cancel() == .none && g.phase == .idle)
expect(down(150.2) == .start && g.phase == .held(150.2))
expect(up(151) == .submit)
g.suppressUntilRelease(at: 151.5)
expect(down(152) == .none)
expect(up(152.1) == .none)
expect(down(152.2) == .start && g.phase == .held(152.2))
expect(up(153) == .submit)

// Exercise legacy and custom shortcuts in an isolated preference domain.
// Kept in memory: even a removed suite leaves an empty file in ~/Library/Preferences.
final class MemoryDefaults: UserDefaults {
    private var values = [String: Any]()
    override func object(forKey key: String) -> Any? { values[key] }
    override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
}
let settings = MemoryDefaults(suiteName: "com.sayfall.tests")!
let presets = DictationKey.presets
for i in presets.indices {
    settings.set(i, forKey: "shortcut")
    expect(DictationKey.saved(settings) == presets[i] && presets[i].valid)
}
expect(presets.map { $0.name } == ["⌃⌥空格", "⌃⇧空格", "⌃⌥D"])
settings.set(["code": kVK_ANSI_H, "flags": controlKey | cmdKey], forKey: "dictationKey")
expect(DictationKey.saved(settings).name == "⌃⌘H")
settings.set(["code": kVK_ANSI_V, "flags": cmdKey], forKey: "dictationKey")
expect(DictationKey.saved(settings) == presets[2])
expect(!DictationKey(code: kVK_Escape, flags: controlKey).valid)
expect(!DictationKey(code: kVK_ANSI_A, flags: shiftKey).valid)
expect(!DictationKey(code: kVK_Space, flags: 0).valid)
expect(!DictationKey(code: -1, flags: -1).valid)

// Two shortcuts share one recording. Whatever the other one does while it runs has no effect.
for smart in [false, true] {
    var shared = SharedGesture()
    func down(_ use: RecordingUse, _ time: Double) -> RecordingGesture.Action { shared.press(use, at: time, smart: smart, doubleTap: true) }
    func up(_ use: RecordingUse, _ time: Double) -> RecordingGesture.Action { shared.release(use, at: time, doubleTap: true) }
    expect(down(.note, 1) == .start && shared.use == .note)
    expect(down(.dictation, 1.1) == .none && up(.dictation, 1.2) == .none && shared.menu(.dictation) == .none)
    expect(shared.recording && shared.use == .note)
    if smart { expect(up(.note, 2) == .submit) } else { expect(up(.note, 2) == .none && down(.note, 3) == .submit && up(.note, 3.1) == .none) }
    expect(!shared.recording && up(.note, 3.2) == .none && shared.stop() == .none)
    // The other way round, ended from the menu and by the time limit while a key is held.
    expect(down(.dictation, 4) == .start && down(.note, 4.1) == .none)
    expect(shared.menu(.note) == .none && shared.menu(.dictation) == .submit)
    expect(up(.note, 4.2) == .none && up(.dictation, 5) == .none)
    expect(down(.note, 6) == .start && shared.stop() == .submit && up(.note, 8) == .none && down(.note, 9) == .start)
    expect(shared.cancel() == .discard && up(.note, 9.5) == .none)
    // Started from the menu, a shortcut ends only its own use.
    expect(shared.menu(.note) == .start && down(.dictation, 10) == .none && up(.dictation, 10.1) == .none && down(.note, 11) == .submit)
    expect(up(.note, 11.1) == .none)
    // Pressed while something is being recognized: nothing until it is pressed again.
    shared.suppressUntilRelease(.dictation, at: 12)
    expect(down(.dictation, 12.1) == .none && up(.dictation, 12.2) == .none && down(.dictation, 12.3) == .start)
    expect(shared.cancel() == .discard)
}
do { // A tap on each shortcut is not a double tap.
    var shared = SharedGesture()
    expect(shared.press(.dictation, at: 1, smart: true, doubleTap: true) == .start && shared.release(.dictation, at: 1.1, doubleTap: true) == .discard)
    expect(shared.press(.note, at: 1.2, smart: true, doubleTap: true) == .start && shared.phase == .held(1.2))
    expect(shared.release(.note, at: 1.3, doubleTap: true) == .discard)
    expect(shared.press(.note, at: 1.4, smart: true, doubleTap: true) == .start && shared.phase == .continuous)
}
let noteKeys = MemoryDefaults(suiteName: "com.sayfall.tests")!
expect(DictationKey.savedNote(noteKeys).name == "⌃⌥N" && !presets.contains(DictationKey.note))
noteKeys.set(["code": kVK_ANSI_J, "flags": controlKey | cmdKey], forKey: "noteKey")
expect(DictationKey.savedNote(noteKeys).name == "⌃⌘J" && DictationKey.saved(noteKeys) == presets[0])
noteKeys.set(["code": kVK_Escape, "flags": controlKey], forKey: "noteKey")
expect(DictationKey.savedNote(noteKeys) == DictationKey.note)
print("Passed \(checks) gesture and shortcut checks")
