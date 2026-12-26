import AudioToolbox
import CoreAudio
import Foundation

/// Lets the Mac's volume keys control the headphones during LDAC.
///
/// The keys always act on macOS's current output, which is silent while LDAC is on. That output's
/// volume and mute setting are borrowed as a stand-in for the headphones' volume, and put back afterwards.
@MainActor
final class VolumeKeys {
    private static let savedKey = "borrowedOutputVolume"
    private var device: AudioDeviceID?
    private var listener: AudioObjectPropertyListenerBlock?
    private var level = 0
    private let changed: (Int) -> Void

    init(changed: @escaping (Int) -> Void) {
        self.changed = changed
        restoreSaved()
    }

    /// Shows a headphone volume (0–127) on the Mac's volume control, borrowing it if needed.
    func show(_ level: Int, headset: String) {
        self.level = level
        if device == nil { borrow(headset: headset) }
        guard let device else { return }
        if AudioOutputs.isMuted(device) == true {
            // Muted already means zero. Keeping the volume lets the mute key bring it back.
            if level == 0 { return }
            // Left muted, the Mac would keep reporting zero and silence the headphones again.
            AudioOutputs.setMuted(device, false)
        }
        if abs(Self.read(device) - level) > 1 { Self.write(device, Float32(level) / 127) }
    }

    private func borrow(headset: String) {
        guard let id = AudioOutputs.defaultID, let uid = AudioOutputs.uid(id),
              !uid.lowercased().hasPrefix(headset), let volume = Self.volume(id), Self.isSettable(id) else { return }
        UserDefaults.standard.set(["uid": uid, "volume": Double(volume), "muted": AudioOutputs.isMuted(id) == true],
                                  forKey: Self.savedKey)
        device = id
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.deviceChanged() }
        }
        listener = block
        for selector in Self.watched {
            var property = AudioOutputs.address(selector, kAudioDevicePropertyScopeOutput)
            AudioObjectAddPropertyListenerBlock(id, &property, .main, block)
        }
    }

    private func deviceChanged() {
        guard let device else { return }
        let wanted = AudioOutputs.isMuted(device) == true ? 0 : Self.read(device)
        // Differences of one step are rounding, not a key press.
        guard abs(wanted - level) > 1 || (wanted == 0 && level != 0) else { return }
        level = wanted
        changed(wanted)
    }

    /// Gives the Mac's volume control back.
    func release() {
        if let device, let listener {
            for selector in Self.watched {
                var property = AudioOutputs.address(selector, kAudioDevicePropertyScopeOutput)
                AudioObjectRemovePropertyListenerBlock(device, &property, .main, listener)
            }
        }
        device = nil
        listener = nil
        restoreSaved()
    }

    private func restoreSaved() {
        guard let saved = UserDefaults.standard.dictionary(forKey: Self.savedKey),
              let uid = saved["uid"] as? String, let volume = saved["volume"] as? Double else { return }
        if let id = AudioOutputs.find(uid: uid) {
            Self.write(id, Float32(volume))
            if let muted = saved["muted"] as? Bool { AudioOutputs.setMuted(id, muted) }
        }
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
    }

    private static let mainVolume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    private static let watched = [mainVolume, kAudioDevicePropertyMute]

    private static func volume(_ id: AudioDeviceID) -> Float32? {
        var property = AudioOutputs.address(mainVolume, kAudioDevicePropertyScopeOutput)
        var value: Float32 = 0, size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func read(_ id: AudioDeviceID) -> Int { Int(((volume(id) ?? 0) * 127).rounded()) }

    private static func isSettable(_ id: AudioDeviceID) -> Bool {
        var property = AudioOutputs.address(mainVolume, kAudioDevicePropertyScopeOutput)
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(id, &property, &settable) == noErr && settable.boolValue
    }

    private static func write(_ id: AudioDeviceID, _ value: Float32) {
        var property = AudioOutputs.address(mainVolume, kAudioDevicePropertyScopeOutput)
        var value = min(1, max(0, value))
        AudioObjectSetPropertyData(id, &property, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
    }
}
