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
print("Passed \(checks) gesture and shortcut checks")
