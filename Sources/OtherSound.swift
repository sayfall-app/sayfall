import AudioToolbox
import CoreAudio
import Foundation

/// What happens to everything else the Mac plays while recording.
enum OtherSoundChoice: Int, CaseIterable { case keep, lower, mute }

/// The output devices, by their stable identifier. Nil means gone or not adjustable by the system.
protocol SoundDevices {
    func standard() -> String?
    func volume(_ uid: String) -> Float?
    func muted(_ uid: String) -> Bool?
    func setVolume(_ uid: String, _ value: Float)
    func setMuted(_ uid: String, _ value: Bool)
    /// A Bluetooth headset in its microphone mode. It keeps a volume and a mute switch of its own for that mode.
    func speaking(_ uid: String) -> Bool
}
extension SoundDevices {
    func speaking(_ uid: String) -> Bool { false }
}

/// One change that has to be taken back. Written down before anything is changed.
struct SoundChange: Codable, Equatable {
    let uid: String
    let mutes: Bool
    let before: Float
    /// What the device really made of it, since many know only a few steps. Nil until that is known.
    var after: Float?
    /// Made in the microphone mode of a headset, and can only be taken back there.
    var speaking: Bool?
    func concerns(_ uid: String, mutes: Bool, speaking: Bool) -> Bool {
        self.uid == uid && self.mutes == mutes && (self.speaking ?? false) == speaking
    }
}

/// Lowers or mutes the default output and takes it back. Use it from one queue only.
final class OtherSound {
    private let devices: SoundDevices
    private let save: ([SoundChange]) -> Void
    private let later: (@escaping () -> Void) -> Void
    private let idle: () -> Void
    private let pause: () -> Void
    private(set) var changes: [SoundChange]
    private var active = false
    private var choice = OtherSoundChoice.keep
    /// The device this recording has changed.
    private var current: String?
    /// Changes looked at in the mode they were made in since the recording ended.
    private var checked = [SoundChange]()

    /// `later` runs the second look, when a headset has returned from its microphone mode.
    /// `idle`: nothing more can be done for now, even if a device that is gone stays on the list.
    init(devices: SoundDevices, changes: [SoundChange], save: @escaping ([SoundChange]) -> Void,
         later: @escaping (@escaping () -> Void) -> Void, idle: @escaping () -> Void = {},
         pause: @escaping () -> Void = {}) {
        self.idle = idle
        self.pause = pause
        self.devices = devices
        self.changes = changes
        self.save = save
        self.later = later
    }

    static func adjustable(_ choice: OtherSoundChoice, _ devices: SoundDevices) -> Bool {
        guard choice != .keep, let uid = devices.standard() else { return true }
        return devices.volume(uid) != nil || (choice == .mute && devices.muted(uid) != nil)
    }

    func begin(_ choice: OtherSoundChoice) {
        guard !active else { return }
        restore(anyMode: false)
        checked = []
        current = nil
        guard choice != .keep, let uid = devices.standard(), devices.muted(uid) != true else { return }
        active = true
        self.choice = choice
        if choice == .mute, devices.muted(uid) == false {
            if let now = devices.volume(uid), now <= 0.01 { return }
            mute(uid)
        } else { turnDown(uid) }
        current = uid
    }

    /// A Bluetooth headset has changed to its microphone mode and may have dropped what `begin` did.
    /// Some ignore the mute switch in that mode, so the volume goes down as well.
    func again() {
        guard active, let uid = current else { return }
        turnDown(uid)
        if choice == .mute, let muted = devices.muted(uid) {
            // Setting what is set already may do nothing.
            if muted { devices.setMuted(uid, false) }
            mute(uid)
        }
    }

    private func mute(_ uid: String) {
        let speaking = devices.speaking(uid)
        changes.removeAll { $0.concerns(uid, mutes: true, speaking: speaking) }
        changes.append(SoundChange(uid: uid, mutes: true, before: 0, after: 1, speaking: speaking))
        save(changes)
        devices.setMuted(uid, true)
    }

    private func turnDown(_ uid: String) {
        guard let now = devices.volume(uid) else { return }
        // Two recordings in a row start from the same volume, even if the first is not settled yet.
        let speaking = devices.speaking(uid)
        let old = changes.first { $0.concerns(uid, mutes: false, speaking: speaking) }
        let before = old.map { close(now, $0.before) || close(now, $0.after) ? $0.before : now } ?? now
        guard before > 0.01 else { return }
        let value = choice == .mute ? 0 : before / 5
        var change = SoundChange(uid: uid, mutes: false, before: before, speaking: speaking)
        changes.removeAll { $0.concerns(uid, mutes: false, speaking: speaking) }
        changes.append(change)
        save(changes)
        // The headset only listens to a change, so an unchanged volume takes a short detour.
        let detour: Float? = abs(now - value) < 0.001 ? (value > 0 ? 0 : min(before, 0.07)) : nil
        if let detour { devices.setVolume(uid, detour) }
        devices.setVolume(uid, value)
        // A slow device may still report an earlier volume. Taking that for the new one would leave it low.
        change.after = devices.volume(uid).flatMap { $0 == detour || abs($0 - before) < abs($0 - value) ? nil : $0 } ?? value
        changes[changes.count - 1] = change
        save(changes)
    }

    /// Recording is over. Takes everything back at once, and looks again a moment later.
    func end() {
        guard active else { return }
        active = false
        current = nil
        fadeIn()
        settle()
    }

    /// A headset in its microphone mode is about to go silent for the change back to music.
    /// Music that returns at full volume just before that is heard as a pop, so it comes up in small steps.
    private func fadeIn() {
        for change in changes where change.speaking == true && !change.mutes && devices.speaking(change.uid) {
            guard let now = devices.volume(change.uid), changed(now, change), now < change.before,
                  let at = changes.firstIndex(of: change) else { continue }
            // While the volume is on its way, only an unknown state brings it back after a crash.
            changes[at].after = nil
            save(changes)
            if changes.contains(where: { $0.concerns(change.uid, mutes: true, speaking: true) }), devices.muted(change.uid) == true {
                devices.setMuted(change.uid, false)
            }
            let steps = max(1, min(8, Int(((change.before - now) * 16).rounded(.up))))
            for step in 1...steps {
                devices.setVolume(change.uid, step == steps ? change.before : now + (change.before - now) * Float(step) / Float(steps))
                if step < steps { pause() }
            }
            changes[at].after = change.after
            save(changes)
        }
    }

    /// After a launch, when a device comes back or when a headset changes its mode.
    /// `anyMode`: a headset may just have left the mode, so what still looks changed is taken back in either one.
    func settle(anyMode: Bool = true) {
        guard !active, !changes.isEmpty else { return }
        restore(anyMode: anyMode)
        later { [weak self] in
            guard let self, !self.active else { return }
            self.restore(anyMode: anyMode)
            self.forget()
        }
    }

    /// The app quits, or has crashed. There is no second look.
    func finish() {
        active = false
        restore()
        forget()
    }

    private func restore(anyMode: Bool = true) {
        for change in changes {
            let here = devices.speaking(change.uid) == (change.speaking ?? false)
            guard here || anyMode else { continue }
            if change.mutes {
                // Unmuted already: the user or an earlier attempt did it.
                if devices.muted(change.uid) == true { devices.setMuted(change.uid, false) }
                if here, devices.muted(change.uid) == false { checked.append(change) }
            } else if let now = devices.volume(change.uid) {
                // Any other volume was chosen by the user in the meantime.
                if change.after == nil ? here : changed(now, change) { devices.setVolume(change.uid, change.before) }
                if here, let now = devices.volume(change.uid), !changed(now, change) { checked.append(change) }
            }
        }
    }

    /// Drops what is done. A device that is gone, did not obey or has left the mode too early stays on the list.
    private func forget() {
        let left = changes.filter { change in
            guard devices.speaking(change.uid) == (change.speaking ?? false) else { return !checked.contains(change) }
            if change.mutes { return devices.muted(change.uid) != false }
            guard let now = devices.volume(change.uid) else { return true }
            return changed(now, change)
        }
        if left != changes || left.isEmpty {
            changes = left
            save(left)
        }
        idle()
    }

    /// Still at the volume this change made. Near silence both volumes are close, so the nearer one counts.
    private func changed(_ now: Float, _ change: SoundChange) -> Bool {
        guard let after = change.after else { return false }
        return close(now, after) && abs(now - after) < abs(now - change.before)
    }

    private func close(_ a: Float, _ b: Float?) -> Bool { b.map { abs(a - $0) <= 0.02 } ?? false }
}

/// A second copy of the program that only waits. If the app dies while the sound is changed, it takes the change back.
final class SoundGuard {
    static let argument = "--restore-sound"
    private let executable: URL?
    private let arguments: [String]
    private var process: Process?
    private var input: FileHandle?

    init(executable: URL? = Bundle.main.executableURL, arguments: [String] = [SoundGuard.argument]) {
        self.executable = executable
        self.arguments = arguments
    }

    /// Hands over the latest changes. With none left, the guard may go.
    func watch(_ changes: [SoundChange]) {
        guard !changes.isEmpty else {
            if let input { try? input.write(contentsOf: Data("done\n".utf8)); try? input.close() }
            input = nil
            process = nil
            return
        }
        if process?.isRunning != true { start() }
        guard let input, let line = try? JSONEncoder().encode(changes) else { return }
        try? input.write(contentsOf: line + Data("\n".utf8))
    }

    private func start() {
        guard let executable else { return }
        let next = Process(), pipe = Pipe()
        next.executableURL = executable
        next.arguments = arguments
        next.standardInput = pipe
        next.standardOutput = FileHandle.nullDevice
        next.standardError = FileHandle.nullDevice
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? next.run()) != nil else { return }
        process = next
        input = pipe.fileHandleForWriting
    }

    /// Entry of the second process. Its input ends when the app is gone, for whatever reason.
    static func serve(_ devices: SoundDevices, save: @escaping ([SoundChange]) -> Void) -> Never {
        for name in [SIGINT, SIGTERM, SIGHUP] { signal(name, SIG_IGN) }
        var changes = [SoundChange]()
        while let line = readLine() {
            if line == "done" { exit(0) }
            if let next = try? JSONDecoder().decode([SoundChange].self, from: Data(line.utf8)) { changes = next }
        }
        OtherSound(devices: devices, changes: changes, save: save, later: { _ in }).finish()
        exit(0)
    }
}

struct SystemSound: SoundDevices {
    private func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private let system = AudioObjectID(kAudioObjectSystemObject)

    private func device(_ uid: String) -> AudioDeviceID? {
        var key = address(kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal)
        var name = uid as CFString, id = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(system, &key, UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }
    func standard() -> String? {
        var key = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var id = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &key, 0, nil, &size, &id) == noErr, id != kAudioObjectUnknown else { return nil }
        var name: Unmanaged<CFString>?
        key = address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal)
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
    /// The device and the property, if the system may change it.
    private func adjustable(_ uid: String, _ selector: AudioObjectPropertySelector) -> (AudioDeviceID, AudioObjectPropertyAddress)? {
        guard let id = device(uid) else { return nil }
        var key = address(selector), can: DarwinBoolean = false
        guard AudioObjectHasProperty(id, &key), AudioObjectIsPropertySettable(id, &key, &can) == noErr, can.boolValue else { return nil }
        return (id, key)
    }
    func volume(_ uid: String) -> Float? {
        guard case (let id, var key)? = adjustable(uid, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) else { return nil }
        var value: Float32 = 0, size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(id, &key, 0, nil, &size, &value) == noErr ? value : nil
    }
    func setVolume(_ uid: String, _ value: Float) {
        guard case (let id, var key)? = adjustable(uid, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) else { return }
        var value = Float32(min(1, max(0, value)))
        let old = volume(uid)
        AudioObjectSetPropertyData(id, &key, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        if let old, abs(old - value) > 0.001 { wait { volume(uid) != old } }
    }
    func muted(_ uid: String) -> Bool? {
        guard case (let id, var key)? = adjustable(uid, kAudioDevicePropertyMute) else { return nil }
        var value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &key, 0, nil, &size, &value) == noErr ? value != 0 : nil
    }
    func setMuted(_ uid: String, _ value: Bool) {
        guard case (let id, var key)? = adjustable(uid, kAudioDevicePropertyMute) else { return }
        var value: UInt32 = value ? 1 : 0
        AudioObjectSetPropertyData(id, &key, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        wait { muted(uid) == (value != 0) }
    }
    func speaking(_ uid: String) -> Bool {
        guard let id = device(uid) else { return false }
        var key = address(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal), kind: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &kind) == noErr, kind == kAudioDeviceTransportTypeBluetooth else { return false }
        var rate = Float64(0)
        key = address(kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal)
        size = UInt32(MemoryLayout<Float64>.size)
        // Calls run at 8, 16 or 24 kHz, music at 44.1 or 48 kHz.
        return AudioObjectGetPropertyData(id, &key, 0, nil, &size, &rate) == noErr && rate > 0 && rate < 32_000
    }
    /// A device may take a moment to report its new state, and that report decides how it is restored.
    private func wait(_ done: () -> Bool) {
        for _ in 0..<10 where !done() { usleep(10_000) }
    }
    /// Devices were added or removed.
    func watch(_ queue: DispatchQueue, _ change: @escaping () -> Void) {
        var key = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(system, &key, queue) { _, _ in change() }
    }
    /// A headset changes its mode. Returns the device that is watched now, since its number changes when it reconnects.
    func watchMode(_ uid: String, except known: Set<AudioDeviceID>, _ queue: DispatchQueue, _ change: @escaping () -> Void) -> AudioDeviceID? {
        guard let id = device(uid), !known.contains(id) else { return nil }
        var key = address(kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal)
        return AudioObjectAddPropertyListenerBlock(id, &key, queue) { _, _ in change() } == noErr ? id : nil
    }
}

/// The app's side: a queue of its own, so a slow device never delays a recording, and the list on disk.
final class SoundKeeper {
    static let key = "soundChanges"
    private let queue = DispatchQueue(label: "com.sayfall.sound")
    private let sound: OtherSound
    private let devices = SystemSound()
    private var watched = Set<AudioDeviceID>()

    static func store(_ defaults: UserDefaults) -> ([SoundChange]) -> Void {
        { changes in
            if changes.isEmpty { defaults.removeObject(forKey: key) }
            else { defaults.set(try? JSONEncoder().encode(changes), forKey: key) }
        }
    }

    init(_ defaults: UserDefaults) {
        let old = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([SoundChange].self, from: $0) } ?? []
        let watcher = SoundGuard(), store = Self.store(defaults), queue = queue
        sound = OtherSound(devices: devices, changes: old, save: { store($0); watcher.watch($0) },
                           later: { queue.asyncAfter(deadline: .now() + 2, execute: $0) },
                           idle: { watcher.watch([]) }, pause: { usleep(12_000) })
        queue.async { [self] in sound.settle(); watchModes() }
        devices.watch(queue) { [weak self] in self?.sound.settle(anyMode: false); self?.watchModes() }
    }
    /// What is left over from the microphone mode of a headset is taken back when it is in that mode again.
    private func watchModes() {
        for uid in Set(sound.changes.filter { $0.speaking == true }.map(\.uid)) {
            if let id = devices.watchMode(uid, except: watched, queue, { [weak self] in self?.sound.settle(anyMode: false) }) { watched.insert(id) }
        }
    }
    func begin(_ choice: OtherSoundChoice) { queue.async { [sound] in sound.begin(choice) } }
    func again() { queue.async { [self] in sound.again(); watchModes() } }
    func end() { queue.async { [sound] in sound.end() } }
    /// `close` runs on the main thread. A headset leaves its microphone mode as soon as the microphone is closed,
    /// so that comes last. If a device hangs, the microphone does not stay open for it.
    func end(then close: @escaping () -> Void) {
        queue.async { [sound] in sound.end(); DispatchQueue.main.async(execute: close) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: close)
    }
    /// Waits a moment only. If a device hangs, the guard and the next launch take over.
    func finish() {
        let done = DispatchSemaphore(value: 0)
        queue.async { [sound] in sound.finish(); done.signal() }
        _ = done.wait(timeout: .now() + 1)
    }
}
