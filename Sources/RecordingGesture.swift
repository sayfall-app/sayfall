import Foundation

/// Interprets Carbon event timestamps, not elapsed UI time (opening an audio device can block).
struct RecordingGesture {
    enum Phase: Equatable { case idle, held(TimeInterval), waiting(TimeInterval), continuous }
    enum Action: Equatable { case none, start, discard, submit }
    private(set) var phase = Phase.idle
    private(set) var keyDown = false
    private var lastTransition = -TimeInterval.infinity
    static let holdTime: TimeInterval = 0.25
    static let doubleTime: TimeInterval = 0.35

    // If the shortcut is pressed while input is disabled, ignore repeats even
    // after processing ends. The next physical key-up clears the latch.
    mutating func suppressUntilRelease(at time: TimeInterval) {
        guard !recording, time.isFinite, time > lastTransition else { return }
        lastTransition = time
        phase = .idle
        keyDown = true
    }

    mutating func press(at time: TimeInterval, smart: Bool, doubleTap: Bool) -> Action {
        guard !keyDown, time.isFinite, time > lastTransition else { return .none }
        lastTransition = time
        keyDown = true
        switch phase {
        case .continuous: return stop()
        case .held: return .none
        // Decimal timestamps at exactly 350 ms can differ by one floating-point step.
        case .waiting(let until) where smart && doubleTap && time <= until.nextUp:
            phase = .continuous
        default: phase = smart ? .held(time) : .continuous
        }
        return .start
    }

    mutating func release(at time: TimeInterval, doubleTap: Bool) -> Action {
        guard keyDown, time.isFinite, time >= lastTransition else { return .none }
        lastTransition = time
        keyDown = false
        guard case .held(let start) = phase else { return .none }
        if time >= start + Self.holdTime { return stop() }
        // Drop all audio immediately, even during the double-tap interval.
        phase = doubleTap ? .waiting(time + Self.doubleTime) : .idle
        return .discard
    }

    mutating func menu() -> Action {
        if recording { return stop() }
        phase = .continuous
        return .start
    }

    var recording: Bool {
        switch phase {
        case .continuous, .held: return true
        default: return false
        }
    }

    mutating func stop() -> Action {
        guard recording else { return .none }
        phase = .idle
        return .submit
    }

    mutating func cancel() -> Action {
        defer { phase = .idle }
        // Keep the key-down latch until the physical release, even after cancellation.
        return recording ? .discard : .none
    }
}

/// What a recording is for. Fixed when it starts.
enum RecordingUse: CaseIterable { case dictation, note }

/// One recording at a time for two shortcuts. While one use records, the other one does nothing,
/// and a tap on each shortcut is never a double tap.
struct SharedGesture {
    private var gesture = RecordingGesture()
    private(set) var use = RecordingUse.dictation
    var phase: RecordingGesture.Phase { gesture.phase }
    var keyDown: Bool { gesture.keyDown }
    var recording: Bool { gesture.recording }

    /// False when the other use is recording. Each shortcut reports only real presses, so its state can start over.
    private mutating func take(_ next: RecordingUse) -> Bool {
        guard next != use else { return true }
        guard !recording else { return false }
        gesture = RecordingGesture()
        use = next
        return true
    }
    mutating func press(_ use: RecordingUse, at time: TimeInterval, smart: Bool, doubleTap: Bool) -> RecordingGesture.Action {
        take(use) ? gesture.press(at: time, smart: smart, doubleTap: doubleTap) : .none
    }
    mutating func release(_ use: RecordingUse, at time: TimeInterval, doubleTap: Bool) -> RecordingGesture.Action {
        use == self.use ? gesture.release(at: time, doubleTap: doubleTap) : .none
    }
    mutating func suppressUntilRelease(_ use: RecordingUse, at time: TimeInterval) {
        if take(use) { gesture.suppressUntilRelease(at: time) }
    }
    mutating func menu(_ use: RecordingUse) -> RecordingGesture.Action { take(use) ? gesture.menu() : .none }
    mutating func stop() -> RecordingGesture.Action { gesture.stop() }
    mutating func cancel() -> RecordingGesture.Action { gesture.cancel() }
}

// When Carbon misses an up event (e.g. a modifier was lifted first), use only
// the registered primary key. Never synthesize a release without seeing it down.
struct ReleaseCheck {
    private var firstUp: TimeInterval?
    mutating func missingRelease(at time: TimeInterval, pressed: Bool) -> TimeInterval? {
        if pressed { firstUp = nil; return nil }
        guard let firstUp else { firstUp = time; return nil }
        return time - firstUp >= 0.06 ? firstUp : nil
    }
}
