import CoreAudio
import AudioToolbox
import Foundation

struct AudioInput: Identifiable, Equatable {
    let id: String // Stable Core Audio UID. Numeric device IDs change on reconnect.
    let device: AudioDeviceID
    let name: String
    let builtIn: Bool
    var displayName: String { builtIn ? L("内置麦克风") + " · " + name : name }

    private static func property(_ selector: AudioObjectPropertySelector,
                                 scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func deviceList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioDeviceID]? {
        var address = property(selector)
        var size: UInt32 = 0
        let stride = MemoryLayout<AudioDeviceID>.stride
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr,
              size > 0, Int(size) % stride == 0 else { return nil }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / stride)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return nil }
        return Array(ids.prefix(Int(size) / stride))
    }

    private static func transport(_ device: AudioDeviceID) -> UInt32? {
        var key = property(kAudioDevicePropertyTransportType)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(device, &key, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    /// Its microphone only works after the headset has left its music mode.
    static func bluetooth(_ device: AudioDeviceID) -> Bool {
        [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport(device))
    }

    private static func hasInput(_ device: AudioDeviceID) -> Bool? {
        var key = property(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeInput)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &key, 0, nil, &bytes) == noErr else { return nil }
        return bytes > 0
    }

    // AVAudioEngine may bind a private aggregate made of the default input and
    // a separate output. Only unwrap an unambiguous, active input member.
    static func onlyInput(in members: [AudioDeviceID], supportsInput: (AudioDeviceID) -> Bool?) -> AudioDeviceID? {
        var input: AudioDeviceID?
        for member in members {
            guard member != kAudioObjectUnknown, let enabled = supportsInput(member) else { return nil }
            if enabled {
                guard input == nil else { return nil }
                input = member
            }
        }
        return input
    }

    static func routedInput(_ unit: AudioUnit?, selected: AudioDeviceID?) -> AudioDeviceID? {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard let unit, let selected,
              AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                   kAudioUnitScope_Global, 0, &device, &size) == noErr,
              device != kAudioObjectUnknown else { return nil }
        if device == selected { return device }
        guard transport(device) == kAudioDeviceTransportTypeAggregate,
              let members = deviceList(device, kAudioAggregateDevicePropertyActiveSubDeviceList)
        else { return nil }
        return onlyInput(in: members, supportsInput: hasInput)
    }

    static func devices() -> [AudioInput] {
        guard let ids = deviceList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices) else { return [] }
        return ids.compactMap { device in
            guard hasInput(device) == true else { return nil }
            func string(_ selector: AudioObjectPropertySelector) -> String? {
                var key = property(selector)
                var value: Unmanaged<CFString>?
                var length = UInt32(MemoryLayout.size(ofValue: value))
                guard AudioObjectGetPropertyData(device, &key, 0, nil, &length, &value) == noErr else { return nil }
                return value?.takeRetainedValue() as String?
            }
            guard let id = string(kAudioDevicePropertyDeviceUID), let name = string(kAudioObjectPropertyName) else { return nil }
            return AudioInput(id: id, device: device, name: name,
                              builtIn: transport(device) == kAudioDeviceTransportTypeBuiltIn)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func current(_ uid: String) -> AudioDeviceID? {
        if !uid.isEmpty { return devices().first { $0.id == uid }?.device }
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        var key = property(kAudioHardwarePropertyDefaultInputDevice)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &key, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        return device
    }
}
