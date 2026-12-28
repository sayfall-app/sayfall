import AppKit
import ApplicationServices
import Carbon.HIToolbox

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

// Ask the target once per element instead of serially waiting for each property.
// Unsupported AX attributes can be returned as AXError values in the array.
private func attributes(_ element: AXUIElement, _ names: [String]) -> [String: CFTypeRef] {
    var result: CFArray?
    AXUIElementSetMessagingTimeout(element, 0.25)
    let status = AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &result)
    if status == .notImplemented || status == .attributeUnsupported {
        var values = [String: CFTypeRef]()
        for name in names { values[name] = attribute(element, name) }
        return values
    }
    guard status == .success,
          let values = result as? [AnyObject], values.count == names.count else { return [:] }
    return completed(Dictionary(uniqueKeysWithValues: zip(names, values))) { attribute(element, $0) }
}

/// Safari answers a question about several properties with an error for the input inside a web page,
/// but tells the same property when asked for it alone. Only such errors are asked again.
/// "Has no value", "not supported" and "no answer in time" stay as they are, so other apps cost nothing extra.
func completed(_ values: [String: CFTypeRef], ask: (String) -> CFTypeRef?) -> [String: CFTypeRef] {
    var values = values
    for (name, value) in values where CFGetTypeID(value) == AXValueGetTypeID() {
        var error = AXError.success
        guard AXValueGetValue(value as! AXValue, .axError, &error),
              ![.success, .noValue, .attributeUnsupported, .cannotComplete].contains(error) else { continue }
        values[name] = ask(name)
    }
    return values
}

// Keep identity separate from AX lookups so focus changes can be tested without
// opening another application. No field values or selected text are requested.
struct FocusTarget {
    let pid: pid_t
    let bundleID: String?
    let trusted: Bool
    let field: CFTypeRef?
    let window: CFTypeRef?
    let role: String?
    let subrole: String?
    let terminalField: Bool
    let selection: NSRange?
    var secure: Bool { subrole == kAXSecureTextFieldSubrole }

    var identifiable: Bool {
        guard trusted, pid > 0, !secure, let field, let window, !CFEqual(field, window),
              let role else { return false }
        // A generic web area, group or window can remain focused while its inner editor changes.
        return terminalField || [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXTerminal"].contains(role)
    }

    func matches(_ other: FocusTarget) -> Bool {
        guard identifiable, other.identifiable, pid == other.pid, bundleID == other.bundleID,
              role == other.role, subrole == other.subrole, terminalField == other.terminalField,
              selection == other.selection, let field, let current = other.field,
              let window, let parent = other.window else { return false }
        return CFEqual(field, current) && CFEqual(window, parent)
    }
}

extension FocusTarget {
    /// The app tells which window is in front but not that a text field has the focus.
    /// Containers and missing information qualify. Buttons, lists, tables and unknown kinds do not.
    var allowsAttempt: Bool {
        guard trusted, pid > 0, !secure, !terminalField, !identifiable, window != nil else { return false }
        guard field != nil, let role else { return true }
        return [kAXWindowRole, kAXGroupRole, kAXScrollAreaRole, kAXSplitGroupRole, kAXLayoutAreaRole,
                kAXUnknownRole, "AXWebArea"].contains(role)
    }

    /// Still the same window of the same app, with nothing in focus that must not receive a paste.
    /// A terminal that shows up only now would get text that was not kept raw.
    func allowsAttempt(at now: FocusTarget) -> Bool {
        guard allowsAttempt, now.allowsAttempt || (now.identifiable && !now.terminalField),
              pid == now.pid, bundleID == now.bundleID, let window, let current = now.window else { return false }
        return CFEqual(window, current)
    }
}

/// Whether the user clicked or typed since recording began. The system only counts events here,
/// it does not tell which key was pressed. The shortcut itself, with its repeats, is not counted.
struct InputActivity {
    static func system() -> (clicks: UInt32, keys: UInt32) {
        func count(_ type: CGEventType) -> UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: type) }
        return (count(.leftMouseDown) &+ count(.rightMouseDown) &+ count(.otherMouseDown), count(.keyDown))
    }
    private let count: () -> (clicks: UInt32, keys: UInt32)
    private let clicks: UInt32
    private var keys: UInt32
    private var holding: Bool
    private var typed = false

    init(holding: Bool, count: @escaping () -> (clicks: UInt32, keys: UInt32) = InputActivity.system) {
        self.count = count
        self.holding = holding
        (clicks, keys) = count()
    }

    mutating func shortcut(down: Bool) {
        let now = count().keys
        if down, !holding, now &- keys > 1 { typed = true }
        keys = now
        holding = down
    }

    var undisturbed: Bool {
        let now = count()
        return !typed && now.clicks == clicks && (holding || now.keys == keys)
    }
}

/// Some apps expose their input only shortly after the first query. Look again for a moment,
/// but never follow the user to another app or window.
struct TargetSearch {
    enum Result: Equatable { case waiting, found, missing, secure }
    static let limit: TimeInterval = 2.5
    private let start: FocusTarget
    private let deadline: TimeInterval

    init?(_ focus: FocusTarget, at time: TimeInterval) {
        guard focus.trusted, !focus.secure, !focus.identifiable else { return nil }
        start = focus
        deadline = time + Self.limit
    }

    func check(_ now: FocusTarget, at time: TimeInterval) -> Result {
        guard now.pid == start.pid, now.bundleID == start.bundleID else { return .missing }
        if now.secure { return .secure }
        if let window = start.window, let current = now.window, !CFEqual(window, current) { return .missing }
        // Without the original window there is no proof that this is still the same place.
        if now.identifiable, start.window != nil, time <= deadline { return .found }
        return time >= deadline ? .missing : .waiting
    }
}

/// Editors describe their built-in terminal in their own language. Without a match, dictation there would not stay raw.
func isTerminalDescription(_ text: String) -> Bool {
    let words = ["terminal", "终端", "終端", "ターミナル", "端末", "터미널", "терминал", "термінал", "τερματικό"]
    return words.contains { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil }
}

struct Destination {
    let focus: FocusTarget
    var pid: pid_t { focus.pid }
    var bundleID: String? { focus.bundleID }
    var terminalField: Bool { focus.terminalField }
    var secure: Bool { focus.secure }

    init() {
        let front = NSWorkspace.shared.frontmostApplication
        let id = front?.processIdentifier ?? 0
        let trusted = AXIsProcessTrusted()
        let app = AXUIElementCreateApplication(id)
        let elements = trusted && id > 0
            ? attributes(app, [kAXFocusedUIElementAttribute, kAXFocusedWindowAttribute]) : [:]
        func element(_ name: String) -> AXUIElement? {
            guard let value = elements[name],
                  CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }
        let field = element(kAXFocusedUIElementAttribute)
        let window = element(kAXFocusedWindowAttribute)
        var role: String?, subrole: String?, selection: NSRange?
        var terminal = false
        if let field {
            let values = attributes(field, [kAXSubroleAttribute, kAXRoleAttribute,
                                            kAXRoleDescriptionAttribute, kAXSelectedTextRangeAttribute])
            subrole = values[kAXSubroleAttribute] as? String
            if values.isEmpty { subrole = attribute(field, kAXSubroleAttribute) as? String }
            role = values[kAXRoleAttribute] as? String
            let description = values[kAXRoleDescriptionAttribute] as? String ?? ""
            terminal = role == "AXTerminal" || subrole == "AXTerminal" ||
                isTerminalDescription(description)
            var range = CFRange()
            if subrole != kAXSecureTextFieldSubrole,
               let value = values[kAXSelectedTextRangeAttribute],
               CFGetTypeID(value) == AXValueGetTypeID(),
               AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0 {
                selection = NSRange(location: range.location, length: range.length)
            }
        }
        focus = FocusTarget(pid: id, bundleID: front?.bundleIdentifier, trusted: trusted,
                            field: field, window: window, role: role, subrole: subrole,
                            terminalField: terminal, selection: selection)
    }
}

func copyText(_ text: String) -> Bool {
    let board = NSPasteboard.general
    board.prepareForNewContents(with: .currentHostOnly)
    return board.setString(text, forType: .string)
}

// Main-thread-only. Never take ownership of a new copy made during recognition.
// A second rapid paste must restore the original items, not the first transcript.
final class PasteBuffer {
    static let shared = PasteBuffer(.general)
    private let board: NSPasteboard
    private var pending: (stamp: Int, items: [NSPasteboardItem])?
    private var restored: (from: Int, to: Int)?
    init(_ board: NSPasteboard) { self.board = board }

    var stamp: Int { board.changeCount }
    func unchanged(since initial: Int) -> Bool {
        let current = stamp
        return initial == current || (restored?.from == initial && restored?.to == current)
    }

    func restore(_ written: Int) {
        guard let pending, pending.stamp == written else { return }
        self.pending = nil
        guard stamp == written else { return }
        board.prepareForNewContents(with: .currentHostOnly)
        if !pending.items.isEmpty && !board.writeObjects(pending.items) { return }
        restored = (written, stamp)
    }

    func send(_ text: String, since initial: Int, validate: () -> Bool, post: () -> Void) -> Bool {
        let count = stamp
        guard !text.isEmpty, unchanged(since: initial) else { return false }
        var saved = [NSPasteboardItem]()
        if let pending, pending.stamp == count {
            saved = pending.items
        } else {
            guard let originals = board.pasteboardItems else { return false }
            for original in originals {
                let item = NSPasteboardItem()
                // Apps may declare formats they cannot provide. Keep every readable one,
                // but do not touch the clipboard if an item could not be restored at all.
                var kept = original.types.isEmpty
                for type in original.types {
                    if let data = original.data(forType: type), item.setData(data, forType: type) { kept = true }
                }
                guard kept else { return false }
                saved.append(item)
            }
        }
        // Materializing lazy pasteboard data can block. Recheck the full focus after it.
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string),
              item.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
              validate(), stamp == count else { return false }
        board.prepareForNewContents(with: .currentHostOnly)
        let wrote = board.writeObjects([item])
        let written = stamp
        pending = (written, saved)
        guard wrote else { restore(written); return false }
        post()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in self?.restore(written) }
        return true
    }
}

enum PasteOutcome {
    case sent, tried, copied, moved, partial, copyFailed, conflict
    var message: String {
        switch self {
        case .sent: return L("已发送粘贴")
        case .tried: return L("没出现？按 ⌘V")
        case .copied: return L("已复制，请按 ⌘V 粘贴")
        case .moved: return L("输入位置变了，已复制，请按 ⌘V 粘贴")
        case .partial: return L("录音中断，已复制录到的部分，请按 ⌘V")
        case .copyFailed: return L("复制失败，请从菜单重试")
        case .conflict: return L("剪贴板已改变，请从菜单复制上次结果")
        }
    }
    /// What to say afterwards. Text that shows up in its field needs no message, so `sent` alone has none.
    /// `fallback`: polishing was dropped, which the user cannot see from the text.
    /// `app`: some apps never show their input but take the paste, so the reminder would only invite a second one.
    func notice(fallback: Bool, app: String? = nil) -> (text: String, duration: TimeInterval)? {
        let quiet = self == .tried && app == "com.tencent.xinWeChat"
        if fallback { return (L("已保留润色前文字") + (quiet ? "" : " · " + message), 3) }
        if quiet { return nil }
        switch self {
        case .sent: return nil
        case .tried: return (message, 1.2)
        case .partial: return (message, 4)
        default: return (message, 3)
        }
    }
}

/// Presses ⌘V in one app. Never Return.
func pressPaste(_ pid: pid_t) -> Bool {
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return false }
    down.flags = .maskCommand
    up.flags = .maskCommand
    down.postToPid(pid)
    up.postToPid(pid)
    return true
}

/// The recording broke off. Its text is not complete, so it is never pasted, only offered.
func copyPartial(_ text: String, clipboard: Int, buffer: PasteBuffer = .shared,
                 copy: (String) -> Bool = { copyText($0) }) -> PasteOutcome {
    guard buffer.unchanged(since: clipboard) else { return .conflict }
    return copy(text) ? .partial : .copyFailed
}

/// `undisturbed`: no click, typing or password protection since recording began. Without it, an unknown input is only copied.
func insertAfterRelease(_ text: String, into target: Destination, clipboard: Int,
                        buffer: PasteBuffer = .shared, copy: @escaping (String) -> Bool = { copyText($0) },
                        undisturbed: @escaping () -> Bool = { false },
                        focus: @escaping () -> FocusTarget = { Destination().focus },
                        press: @escaping (pid_t) -> Bool = pressPaste,
                        completion: @escaping (PasteOutcome) -> Void) {
    let deadline = ProcessInfo.processInfo.systemUptime + 0.75
    func modifiersDown() -> Bool {
        !NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    }
    // Whatever keeps the text from being pasted, ⌘V must not bring back something older.
    // Only a copy the user made after recording stopped stays untouched.
    func keep(_ outcome: PasteOutcome) {
        guard buffer.unchanged(since: clipboard) else { completion(.conflict); return }
        completion(copy(text) ? outcome : .copyFailed)
    }
    func attempt() {
        guard buffer.unchanged(since: clipboard) else { completion(.conflict); return }
        if !target.focus.trusted && !AXIsProcessTrusted() {
            keep(.copied)
            return
        }
        // There was no known input to return to. The text stays on the clipboard, because nobody can
        // tell whether an attempt worked. A copy made after recording stopped was already ruled out above.
        guard target.focus.identifiable else {
            func possible() -> Bool { undisturbed() && target.focus.allowsAttempt(at: focus()) }
            let attemptable = possible()
            if attemptable, modifiersDown(), ProcessInfo.processInfo.systemUptime < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: attempt)
                return
            }
            guard copy(text) else { completion(.copyFailed); return }
            completion(attemptable && !modifiersDown() && possible() && press(target.pid) ? .tried : .copied)
            return
        }
        if modifiersDown(), ProcessInfo.processInfo.systemUptime < deadline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: attempt)
            return
        }
        guard target.focus.matches(focus()) else { keep(.moved); return }
        guard !modifiersDown() else { keep(.copied); return }
        let sent = buffer.send(text, since: clipboard, validate: {
            target.focus.matches(focus()) && !modifiersDown() &&
                NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid
        }, post: { _ = press(target.pid) })
        if sent { completion(.sent) }
        else { keep(target.focus.matches(focus()) ? .copied : .moved) }
    }
    attempt()
}

extension Destination {
    // AX has a top-left origin on the primary screen. Read only geometry, never selected text.
    func hudAnchor() -> (screen: NSScreen?, caret: CGRect?, field: CGRect?) {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return (nil, nil, nil) }
        func appKit(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        func frame(_ value: CFTypeRef?) -> CGRect? {
            guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            let values = attributes(value as! AXUIElement, [kAXPositionAttribute, kAXSizeAttribute])
            var origin = CGPoint.zero
            var size = CGSize.zero
            guard let pos = values[kAXPositionAttribute], let dim = values[kAXSizeAttribute],
                  CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(dim) == AXValueGetTypeID(),
                  AXValueGetValue(pos as! AXValue, .cgPoint, &origin), AXValueGetValue(dim as! AXValue, .cgSize, &size)
            else { return nil }
            return appKit(CGRect(origin: origin, size: size))
        }
        func screen(at point: CGPoint) -> NSScreen? { screens.first { $0.frame.contains(point) } }

        // Only a real text control is worth avoiding. A button or web page is not the input.
        let field = focus.identifiable ? frame(focus.field).flatMap { $0.width >= 20 && $0.height >= 8 ? $0 : nil } : nil
        if let control = focus.field, CFGetTypeID(control) == AXUIElementGetTypeID() {
            let element = control as! AXUIElement
            var result: CFTypeRef?
            var rect = CGRect.zero
            if let range = attribute(element, kAXSelectedTextRangeAttribute),
               AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                          range, &result) == .success,
               let result, CFGetTypeID(result) == AXValueGetTypeID(),
               AXValueGetValue(result as! AXValue, .cgRect, &rect), rect.height > 0 {
                let caret = appKit(rect)
                if let screen = screen(at: caret.origin) {
                    return (screen, caret.height < 100 ? caret : nil, field)
                }
            }
        }
        if let field, let screen = screen(at: CGPoint(x: field.midX, y: field.midY)) { return (screen, nil, field) }
        if let window = frame(focus.window), let screen = screen(at: CGPoint(x: window.midX, y: window.midY)) {
            return (screen, nil, field)
        }
        return (NSScreen.main, nil, field)
    }
}
