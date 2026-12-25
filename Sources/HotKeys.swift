import AppKit
import Carbon.HIToolbox

struct DictationKey: Equatable {
    let code: Int
    let flags: Int
    static let presets = [
        Self(code: kVK_Space, flags: controlKey | optionKey),
        Self(code: kVK_Space, flags: controlKey | shiftKey),
        Self(code: kVK_ANSI_D, flags: controlKey | optionKey)
    ]
    // Store physical key positions so a keyboard layout change cannot change the shortcut.
    static let labels: [Int: String] = {
        var names = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "⌫",
                     kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        let codes = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6,
                     29,18,19,20,21,23,22,26,28,25,27,24,33,30,41,39,43,47,44,50,42]
        for (code, ch) in zip(codes, "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-=[];',./`\\") {
            names[code] = String(ch)
        }
        for (index, code) in [122,120,99,118,96,97,98,100,101,109,103,111].enumerated() {
            names[code] = "F\(index + 1)"
        }
        return names
    }()

    static let modifiers = [controlKey, optionKey, shiftKey, cmdKey]
    var valid: Bool {
        Self.labels[code] != nil && flags & (controlKey | optionKey | cmdKey) != 0 &&
        flags & ~Self.modifiers.reduce(0, |) == 0 && !(flags == cmdKey && code == kVK_ANSI_V)
    }
    var name: String {
        var text = ""
        for (mask, symbol) in zip(Self.modifiers, ["⌃", "⌥", "⇧", "⌘"]) where flags & mask != 0 {
            text += symbol
        }
        switch code {
        case kVK_Space: return text + L("空格")
        case kVK_Return: return text + L("回车")
        default: return text + (Self.labels[code] ?? "?")
        }
    }

    static func from(_ event: NSEvent) -> Self {
        var mask = 0
        let keys: [NSEvent.ModifierFlags] = [.control, .option, .shift, .command]
        for (flag, carbon) in zip(keys, modifiers) where event.modifierFlags.contains(flag) {
            mask |= carbon
        }
        return Self(code: Int(event.keyCode), flags: mask)
    }

    static func saved(_ defaults: UserDefaults) -> Self {
        if let value = defaults.dictionary(forKey: "dictationKey") as? [String: Int],
           let code = value["code"], let flags = value["flags"] {
            let key = Self(code: code, flags: flags)
            if key.valid { return key }
        }
        let index = defaults.integer(forKey: "shortcut")
        return presets.indices.contains(index) ? presets[index] : presets[0]
    }
}

final class HotKeys {
    private static let signature: UInt32 = 0x4C574853
    private var binding: EventHotKeyRef?
    private var escapes = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private var sequence: UInt32 = 0
    private var activeID: UInt32 = 0
    private var cancelIDs = Set<UInt32>()
    private var releaseTimer: Timer?
    private var pressedAt: TimeInterval?
    private(set) var current: DictationKey?
    var onKey: ((Bool, TimeInterval) -> Void)?
    var onEscape: (() -> Void)?

    func listen() -> Bool {
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == HotKeys.signature else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let time = GetEventTime(event)
            let id = key.id
            DispatchQueue.main.async {
                if owner.activeID == id { owner.deliver(down, at: time) }
                else if down && owner.cancelIDs.contains(id) { owner.onEscape?() }
            }
            return noErr
        }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }

    private func deliver(_ down: Bool, at time: TimeInterval) {
        guard let key = current else { return }
        if down {
            guard pressedAt == nil else { return }
            pressedAt = time
            let code = CGKeyCode(key.code)
            if CGEventSource.keyState(.combinedSessionState, key: code) {
                var check = ReleaseCheck()
                let timer = Timer(timeInterval: 0.04, repeats: true) { [weak self] timer in
                    guard let self, timer === self.releaseTimer else { timer.invalidate(); return }
                    if let up = check.missingRelease(at: GetCurrentEventTime(),
                            pressed: CGEventSource.keyState(.combinedSessionState, key: code)) {
                        self.deliver(false, at: up)
                    }
                }
                releaseTimer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        } else {
            guard let start = pressedAt, time >= start else { return }
            clearPress()
        }
        onKey?(down, time)
    }

    private func clearPress() {
        releaseTimer?.invalidate()
        releaseTimer = nil
        pressedAt = nil
    }

    private func register(_ code: Int, _ flags: Int) -> EventHotKeyRef? {
        sequence &+= 1
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: sequence)
        guard RegisterEventHotKey(UInt32(code), UInt32(flags), id, GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
        return ref
    }

    func bind(_ key: DictationKey) -> Bool {
        if current == key { return true }
        guard key.valid, let ref = register(key.code, key.flags) else { return false }
        clearPress()
        if let binding { UnregisterEventHotKey(binding) }
        binding = ref
        current = key
        activeID = sequence
        return true
    }

    // Register Escape only for the duration of an actual recording. A hold may leave
    // several modifiers pressed. Never take over the system force-quit shortcut.
    func armEscape() -> Bool {
        disarmEscape()
        let flags = current?.flags ?? 0
        var masks = [0]
        for modifier in DictationKey.modifiers where flags & modifier != 0 {
            masks += masks.map { $0 | modifier }
        }
        var plain = false
        for mask in masks where mask & (optionKey | cmdKey) != (optionKey | cmdKey) {
            if let ref = register(kVK_Escape, mask) {
                escapes.append(ref)
                cancelIDs.insert(sequence)
                if mask == 0 { plain = true }
            }
        }
        return plain
    }
    func disarmEscape() {
        for ref in escapes { UnregisterEventHotKey(ref) }
        escapes.removeAll()
        cancelIDs.removeAll()
    }
    deinit {
        clearPress()
        disarmEscape()
        if let binding { UnregisterEventHotKey(binding) }
        if let handler { RemoveEventHandler(handler) }
    }
}
