import AudioToolbox
import CoreAudio
import Foundation

/// Listens to the Mac's output for a moment to tell whether anything is actually playing.
/// Paused players often keep their audio device open, so only real samples count.
enum SoundCheck {
    private final class Flag: @unchecked Sendable { var heard = false }

    static func isPlaying(listenFor seconds: Double = 0.5) async -> Bool {
        // Starting capture blocks while macOS asks for permission, so keep it off the main thread.
        await withCheckedContinuation { done in
            Thread.detachNewThread { done.resume(returning: listen(seconds)) }
        }
    }

    private static func listen(_ seconds: Double) -> Bool {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.name = "SqueezeJam sound check"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return false }
        defer { AudioHardwareDestroyProcessTap(tap) }

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "SqueezeJam sound check",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device) == noErr else { return false }
        defer { AudioHardwareDestroyAggregateDevice(device) }

        let flag = Flag()
        var procedure: AudioDeviceIOProcID?
        let queue = DispatchQueue(label: "local.ldacswitch.soundcheck")
        guard AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue, { _, input, _, _, _ in
            for buffer in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)) {
                guard let data = buffer.mData else { continue }
                let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self),
                                                  count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
                if samples.contains(where: { $0 != 0 }) { flag.heard = true }
            }
        }) == noErr, let procedure else { return false }
        defer { AudioDeviceDestroyIOProcID(device, procedure) }
        guard AudioDeviceStart(device, procedure) == noErr else { return false }
        Thread.sleep(forTimeInterval: seconds)
        AudioDeviceStop(device, procedure)
        return queue.sync { flag.heard }
    }
}

/// Sends Play to whichever app macOS considers "now playing". Unlike the play/pause key,
/// this does nothing if it is already playing.
enum MediaControl {
    private typealias SendCommand = @convention(c) (UInt32, CFDictionary?) -> Bool
    private static let send: SendCommand? = {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        guard let library = dlopen(path, RTLD_LAZY), let symbol = dlsym(library, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(symbol, to: SendCommand.self)
    }()

    @discardableResult
    static func play() -> Bool { send?(0, nil) ?? false }
}
