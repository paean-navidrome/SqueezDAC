import CoreAudio
import Foundation

/// Small wrappers around the Core Audio device list.
enum AudioOutputs {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static var defaultID: AudioDeviceID? {
        var property = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(system, &property, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    static var defaultUID: String? { defaultID.flatMap(uid) }

    static func uid(_ id: AudioDeviceID) -> String? {
        var property = address(kAudioDevicePropertyDeviceUID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static var all: [AudioDeviceID] {
        var property = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &property, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { id in
            var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
            var bytes: UInt32 = 0
            return AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr && bytes > 0
        }
    }

    static func find(uid wanted: String) -> AudioDeviceID? { all.first { uid($0) == wanted } }

    /// Bluetooth outputs have UIDs that start with the headset's address.
    static func headset(_ bluetoothAddress: String) -> AudioDeviceID? {
        all.first { uid($0)?.lowercased().hasPrefix(bluetoothAddress) == true }
    }

    @discardableResult
    static func makeDefault(_ id: AudioDeviceID) -> Bool {
        var property = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = id
        return AudioObjectSetPropertyData(system, &property, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id) == noErr
    }

    static func isMuted(_ id: AudioDeviceID) -> Bool? {
        var property = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }

    @discardableResult
    static func setMuted(_ id: AudioDeviceID, _ muted: Bool) -> Bool {
        var property = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(id, &property, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    static func onDefaultChange(_ action: @escaping () -> Void) {
        var property = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(system, &property, .main) { _, _ in action() }
    }
}

/// Keeps audio from spilling out of the Mac's speakers while the headphones are between connections.
/// The muted device is saved so that it can be unmuted at the next launch if the app crashes.
@MainActor
final class SpeakerGuard {
    private static let savedKey = "mutedOutputUID"
    private var headset: String?

    init() {
        release()
        AudioOutputs.onDefaultChange { [weak self] in
            MainActor.assumeIsolated { self?.muteIfNeeded() }
        }
    }

    func engage(headset: String) {
        self.headset = headset
        muteIfNeeded()
    }

    private func muteIfNeeded() {
        guard let headset, let id = AudioOutputs.defaultID, let uid = AudioOutputs.uid(id),
              !uid.lowercased().hasPrefix(headset),
              UserDefaults.standard.string(forKey: Self.savedKey) == nil,
              // Leave outputs alone if the user muted them already.
              AudioOutputs.isMuted(id) == false else { return }
        UserDefaults.standard.set(uid, forKey: Self.savedKey)
        AudioOutputs.setMuted(id, true)
        log.notice("muted the Mac's output while switching")
    }

    func release() {
        headset = nil
        guard let uid = UserDefaults.standard.string(forKey: Self.savedKey) else { return }
        if let id = AudioOutputs.find(uid: uid) { AudioOutputs.setMuted(id, false) }
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
        log.notice("unmuted the Mac's output")
    }
}
