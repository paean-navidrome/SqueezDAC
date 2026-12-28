import AppKit
import LDACSwitchKit

@MainActor
final class Controller: ObservableObject {
    @Published private(set) var status = StreamStatus()
    @Published private(set) var headphones: [Headphones] = []
    @Published var selection: String? {
        didSet { UserDefaults.standard.set(selection, forKey: "headphones") }
    }
    @Published var quality: Quality {
        didSet {
            UserDefaults.standard.set(quality.rawValue, forKey: "quality")
            if status.isOn { worker?.send(quality.controlLine) }
        }
    }

    @Published var showsBitrate: Bool {
        didSet { UserDefaults.standard.set(showsBitrate, forKey: "showsBitrate") }
    }

    /// How long to keep trying after the headphones drop out before giving the Mac its sound back.
    private static let reconnectLimit = Duration.seconds(120)

    private let bluetooth = Bluetooth()
    private let speakers = SpeakerGuard()
    private lazy var volumeKeys = VolumeKeys { [weak self] in self?.setVolume($0) }
    private var shouldResume = false
    private var worker: Worker?
    private var previousOutput: String?
    private var giveUp: Task<Void, Never>?
    private var stopReason: String?
    /// Whether the headphones were with the Mac when LDAC was turned on.
    private var wereConnected = false
    /// Whether the headphones were already gone when LDAC was turned off.
    private var headphonesGone = false

    init() {
        selection = UserDefaults.standard.string(forKey: "headphones")
        quality = UserDefaults.standard.string(forKey: "quality").flatMap(Quality.init) ?? .best
        showsBitrate = UserDefaults.standard.object(forKey: "showsBitrate") as? Bool ?? true
        refreshHeadphones()
        // Puts back a volume that a crash left borrowed.
        _ = volumeKeys
    }

    func refreshHeadphones() {
        headphones = bluetooth.pairedHeadphones()
        guard !headphones.isEmpty, !headphones.contains(where: { $0.id == selection }) else { return }
        selection = headphones.first?.id
    }

    func toggle(_ on: Bool) { on ? start() : stop() }

    func start() {
        guard !status.isOn, !status.isBusy else { return }
        status.begin()
        stopReason = nil
        headphonesGone = false
        Task {
            guard await bluetooth.requestAccess() else {
                return fail("Allow Bluetooth for SqueezeJam in Privacy & Security settings.")
            }
            refreshHeadphones()
            // Players pause when the headphones disconnect for the switch, so note whether one was playing.
            let wasPlaying = await SoundCheck.isPlaying()
            // The switch may have been turned off while a prompt was open.
            guard status.phase == .starting else { return }
            guard let selection else { return fail("Pair your headphones with this Mac first.") }
            shouldResume = wasPlaying
            log.notice("sound was playing before the switch: \(wasPlaying)")
            wereConnected = bluetooth.isConnected(selection)
            previousOutput = AudioOutputs.defaultUID
            speakers.engage(headset: selection)
            do {
                // The controller lives as long as the app, so these need no weak references.
                worker = try Worker(address: selection, quality: quality, onEvent: handle, onExit: exited)
                log.notice("starting LDAC")
            } catch {
                speakers.release()
                fail("Couldn't start btpipe: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        guard status.isOn else { return }
        guard let worker else { status.phase = .off; return }
        headphonesGone = status.headphonesAreGone(wereConnected: wereConnected)
        status.phase = .restoring
        volumeKeys.release()
        speakers.engage(headset: selection ?? "")
        worker.stop()
    }

    /// Stops streaming and returns once the headphones are back with macOS.
    func stopAndWait() async {
        stop()
        while worker != nil || status.isBusy { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func setVolume(_ level: Int) {
        guard status.volume != nil, status.volume != level else { return }
        status.setVolume(level)
        volumeKeys.show(level, headset: selection ?? "")
        worker?.send(volumeControlLine(level))
    }

    /// Shows the headphones' volume on the Mac's volume control. Not before audio is streaming:
    /// until then the Mac's output is muted on purpose.
    private func showVolume() {
        guard status.phase == .streaming || status.phase == .quiet, let level = status.volume else { return }
        volumeKeys.show(level, headset: selection ?? "")
    }

    /// Continues what was playing before the switch or a dropout, if the player paused itself.
    private func resumePlayback() async {
        for attempt in 1...2 {
            try? await Task.sleep(for: .seconds(1.5))
            guard status.isOn, !status.heardSinceConnecting else { return }
            log.notice("resuming playback, attempt \(attempt): sent \(MediaControl.play())")
        }
    }

    private func fail(_ message: String) {
        log.error("\(message, privacy: .public)")
        status.phase = .failed(message)
    }

    private func handle(_ event: WorkerEvent) {
        let before = status.phase
        status.apply(event)
        if case .measuredBitrate(let rate) = event { log.debug("bitrate \(rate) kbps") }
        if case .volume(let level) = event {
            log.notice("headphone volume: \(level.map(String.init) ?? "not available", privacy: .public)")
            showVolume()
        }
        guard status.phase != before else { return }
        log.notice("phase: \(String(describing: self.status.phase), privacy: .public)")
        switch status.phase {
        case .quiet, .streaming:
            giveUp?.cancel()
            giveUp = nil
            speakers.release()
            showVolume()
            if shouldResume {
                shouldResume = false
                Task { await resumePlayback() }
            }
        case .reconnecting:
            // Players pause once the headphones are back, the same as for the switch.
            shouldResume = shouldResume || status.wasPlaying
            log.notice("sound was playing before the dropout: \(self.status.wasPlaying)")
            volumeKeys.release()
            speakers.engage(headset: selection ?? "")
            guard giveUp == nil else { return }
            giveUp = Task { [weak self] in
                try? await Task.sleep(for: Self.reconnectLimit)
                guard !Task.isCancelled, let self else { return }
                self.stopReason = "The headphones didn't come back, so LDAC was turned off."
                self.stop()
            }
        default: break
        }
    }

    private func exited(_ code: Int32) {
        log.notice("btpipe exited with \(code)")
        giveUp?.cancel()
        giveUp = nil
        var problem = stopReason
        if status.isOn { problem = StreamStatus.explain(status.failure) }
        status.phase = .restoring
        worker = nil
        volumeKeys.release()
        speakers.engage(headset: selection ?? "")
        Task { await restore(problem) }
    }

    /// Reconnects the headphones to macOS and puts back whichever output was in use before.
    private func restore(_ problem: String?) async {
        guard let selection else { return }
        try? await Task.sleep(for: .seconds(1))
        var result = Bluetooth.AudioDeviceIDResult.notFound
        // Headphones that were never there have nothing to go back to, and trying keeps the Mac muted.
        if !headphonesGone || wereConnected || bluetooth.isConnected(selection) {
            result = await bluetooth.reconnect(selection, attempts: problem == nil && !headphonesGone ? 3 : 1)
        }
        // macOS may pick an output itself when the headphones appear. Let it settle first.
        try? await Task.sleep(for: .seconds(1))
        if case .ready(let headset) = result {
            let previous = previousOutput.flatMap(AudioOutputs.find)
            AudioOutputs.makeDefault(previous ?? headset)
        }
        speakers.release()
        var reconnected = true
        if case .notFound = result { reconnected = false }
        if let message = StreamStatus.switchOffProblem(problem, reconnected: reconnected, wereGone: headphonesGone) {
            fail(message)
        } else {
            status.phase = .off
        }
        log.notice("restore finished")
    }

    func openAudioSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
