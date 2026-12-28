import AppKit
import ApplicationServices

/// The three questions asked about the field that received the text. Replaced in tests.
struct FieldReader {
    var focus: () -> FocusTarget
    var count: () -> Int?
    /// UTF-16 position and length.
    var read: (Int, Int) -> String?

    init(focus: @escaping () -> FocusTarget, count: @escaping () -> Int?, read: @escaping (Int, Int) -> String?) {
        self.focus = focus
        self.count = count
        self.read = read
    }

    init(_ field: AXUIElement) {
        AXUIElementSetMessagingTimeout(field, 0.25)
        focus = { Destination().focus }
        count = {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(field, kAXNumberOfCharactersAttribute as CFString, &value)
            return (value as? NSNumber)?.intValue
        }
        read = { location, length in
            var range = CFRange(location: location, length: length), value: CFTypeRef?
            guard location >= 0, length > 0, let wanted = AXValueCreate(.cfRange, &range) else { return nil }
            AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString, wanted, &value)
            return value as? String
        }
    }
}

extension FocusTarget {
    /// The same input, wherever the cursor is by now.
    func sameField(as other: FocusTarget) -> Bool {
        guard identifiable, other.identifiable, !terminalField, !other.terminalField, pid == other.pid, bundleID == other.bundleID,
              let field, let current = other.field, let window, let parent = other.window else { return false }
        return CFEqual(field, current) && CFEqual(window, parent)
    }
}

/// Where the dictated text is in its field. Only that passage and a few characters around it are ever read,
/// and every check that needs no text comes first.
struct EditSession {
    static let lifetime: TimeInterval = 60
    static let context = 20
    private static let uncounted = 8
    enum Finding: Equatable {
        /// The passage as it is now.
        case text(String)
        /// The app did not answer. Worth one more try.
        case silent
        case ended(Reason)
    }
    enum Reason: String { case time, moved, size, bounds, surroundings }

    let target: FocusTarget
    let text: String
    private var start: Int
    private let deadline: TimeInterval
    private var total = 0
    private var left = "", right = ""

    /// Nil when nothing may be read there or the cursor position before the paste is not known.
    init?(_ target: FocusTarget, text: String, at time: TimeInterval) {
        guard target.identifiable, !target.terminalField, !text.isEmpty, let selection = target.selection else { return nil }
        self.target = target
        self.text = text
        start = selection.location
        deadline = time + Self.lifetime
    }

    private func barrier(_ now: FocusTarget) -> Finding? {
        if target.sameField(as: now) { return nil }
        // A busy app sometimes tells nothing at all. That is not a different field.
        return now.pid == target.pid && now.field == nil ? .silent : .ended(.moved)
    }

    /// Whether the paste arrived. Nil means not yet.
    mutating func confirm(_ reader: FieldReader, at time: TimeInterval) -> Bool? {
        guard time <= deadline else { return false }
        let now = reader.focus()
        switch barrier(now) {
        case .ended?: return false
        case .silent?, .text?: return nil
        case nil: break
        }
        let length = text.utf16.count
        guard let total = reader.count() else { return nil }
        // Feishu counts its grey hint as text, so the position from before the paste can be wrong.
        // The cursor is behind the pasted text now. Either way the text there must be exactly the same.
        var places = [start]
        if let cursor = now.selection, cursor.length == 0, cursor.location - length != start { places.append(cursor.location - length) }
        guard let start = places.first(where: { $0 >= 0 && $0 + length <= total && reader.read($0, length) == text }) else { return nil }
        let before = min(Self.context, start), rest = min(Self.context, total - start - length)
        guard let left = before == 0 ? "" : reader.read(start - before, before), left.utf16.count == before else { return nil }
        // It also counts a few characters more than can be read. Ask for less, never for more.
        var right: String?
        for after in stride(from: rest, through: max(0, rest - Self.uncounted), by: -1) where right == nil {
            right = after == 0 ? "" : reader.read(start + length, after).flatMap { $0.utf16.count == after ? $0 : nil }
        }
        guard let right else { return nil }
        (self.start, self.total, self.left, self.right) = (start, total, left, right)
        return true
    }

    func look(_ reader: FieldReader, at time: TimeInterval) -> Finding {
        guard time <= deadline else { return .ended(.time) }
        if let barrier = barrier(reader.focus()) { return barrier }
        guard let now = reader.count() else { return .silent }
        let change = now - total
        // Thousands of characters pasted elsewhere stop here, before anything is read.
        guard abs(change) <= Learning.longestChange else { return .ended(.size) }
        let before = left.utf16.count, after = right.utf16.count, length = text.utf16.count + change
        guard length >= 0, start + length + after <= now else { return .ended(.bounds) }
        guard before + length + after > 0 else { return .text("") }
        guard let found = reader.read(start - before, before + length + after) else { return .silent }
        let units = Array(found.utf16)
        guard units.count == before + length + after, units.starts(with: left.utf16),
              units.suffix(after).elementsEqual(right.utf16) else { return .ended(.surroundings) }
        return .text(String(decoding: units[before..<(before + length)], as: UTF16.self))
    }
}

/// Follows one field for a minute after a paste. The app reports changes, nothing is polled and nothing is kept.
/// Main thread only. All questions to the other app run on a queue of their own.
final class EditWatcher {
    static let pause: TimeInterval = 1.2
    private let queue = DispatchQueue(label: "com.sayfall.edits", qos: .utility)
    private var run = 0
    private var observer: AXObserver?
    private var waiting: DispatchWorkItem?
    private var limit: Timer?
    private var activation: NSObjectProtocol?
    private var session: EditSession?
    private var reader: FieldReader?
    private var onEdit: ((String) -> Void)?
    var active: Bool { session != nil }

    /// Diagnosis from a terminal: SAYFALL_TRACE_EDITS=1. Prints steps only, never text or app names.
    private static let tracing = ProcessInfo.processInfo.environment["SAYFALL_TRACE_EDITS"] == "1"
    private func trace(_ step: String) { if Self.tracing { FileHandle.standardError.write(Data(("edits: " + step + "\n").utf8)) } }

    /// `onEdit` gets the passage each time the user pauses after changing it.
    func watch(_ target: FocusTarget, text: String, onEdit: @escaping (String) -> Void) {
        stop()
        guard let field = target.field, CFGetTypeID(field) == AXUIElementGetTypeID(),
              let start = EditSession(target, text: text, at: ProcessInfo.processInfo.systemUptime) else { trace("no usable field"); return }
        let current = run, element = field as! AXUIElement
        self.onEdit = onEdit
        session = start
        activation = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                       object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier != target.pid { self?.stop() }
        }
        queue.async { [weak self] in
            var session = start
            let reader = FieldReader(element), deadline = ProcessInfo.processInfo.systemUptime + 1
            var arrived: Bool?
            repeat {
                usleep(50_000)
                arrived = session.confirm(reader, at: ProcessInfo.processInfo.systemUptime)
            } while arrived == nil && ProcessInfo.processInfo.systemUptime < deadline
            DispatchQueue.main.async {
                guard let self, self.run == current else { return }
                guard arrived == true else { self.trace("paste not found"); self.stop(); return }
                self.session = session
                self.reader = reader
                self.observe(element, pid: target.pid)
            }
        }
    }

    private func observe(_ field: AXUIElement, pid: pid_t) {
        var made: AXObserver?
        let changed: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            Unmanaged<EditWatcher>.fromOpaque(context).takeUnretainedValue().changed()
        }
        guard AXObserverCreate(pid, changed, &made) == .success, let made else { stop(); return }
        let me = Unmanaged.passUnretained(self).toOpaque(), current = run
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
        observer = made
        // Registering asks the other app, which may be slow to answer.
        queue.async { [weak self] in
            let status = AXObserverAddNotification(made, field, kAXValueChangedNotification as CFString, me)
            DispatchQueue.main.async {
                guard let self, self.run == current else { return }
                guard status == .success else { self.trace("no notifications"); self.stop(); return }
                self.trace("watching")
                let limit = Timer(timeInterval: EditSession.lifetime, repeats: false) { [weak self] _ in self?.stop() }
                self.limit = limit
                RunLoop.main.add(limit, forMode: .common)
            }
        }
    }

    private func changed() {
        guard active else { return }
        waiting?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.look(again: true) }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause, execute: work)
    }

    private func look(again: Bool) {
        guard let session, let reader else { return }
        let current = run
        queue.async { [weak self] in
            let found = session.look(reader, at: ProcessInfo.processInfo.systemUptime)
            DispatchQueue.main.async {
                guard let self, self.run == current else { return }
                switch found {
                case .text(let text): self.trace("changed"); self.onEdit?(text)
                case .ended(let reason): self.trace("ended: " + reason.rawValue); self.stop()
                case .silent:
                    self.trace(again ? "no answer, trying again" : "no answer")
                    guard again else { self.stop(); return }
                    let work = DispatchWorkItem { [weak self] in self?.look(again: false) }
                    self.waiting = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
                }
            }
        }
    }

    /// Also drops everything that was read.
    func stop() {
        run += 1
        waiting?.cancel()
        waiting = nil
        limit?.invalidate()
        limit = nil
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        session = nil
        reader = nil
        onEdit = nil
    }
}
