import Foundation

public struct StreamStatus: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case off, starting, streaming, quiet, reconnecting, restoring
        case failed(String)
    }

    public static let historyLength = 60
    /// Seconds of audio with nothing but silence before suggesting a permission problem.
    static let silenceHint = 10

    public var phase: Phase = .off {
        // There is no bitrate to show once LDAC is off, however it was turned off.
        didSet { if !isOn { kbps = nil } }
    }
    public private(set) var kbps: Int?
    public private(set) var history: [Int] = []
    /// btpipe's explanation when it gives up. Shown once the headphones are back.
    public private(set) var failure: String?
    /// Headphone volume from 0 to 127, once the headphones have reported it.
    public private(set) var volume: Int?
    public private(set) var volumeUnavailable = false
    public private(set) var heardSound = false
    /// Whether sound has come through since the headphones last connected.
    public private(set) var heardSinceConnecting = false
    /// Whether something was playing when the headphones last dropped out.
    public private(set) var wasPlaying = false
    private var silentSeconds = 0
    /// Level readings since the last sound, or nil if there was none. btpipe sends 20 a second.
    private var silentReadings: Int?
    /// Gaps between tracks still count as playing.
    static let longestGap = 60

    public init() {}

    public var isOn: Bool {
        switch phase {
        case .starting, .streaming, .quiet, .reconnecting: true
        case .off, .restoring, .failed: false
        }
    }

    public var isBusy: Bool { phase == .restoring }

    /// macOS supplies silence, not an error, when audio recording access is missing.
    public var suspectsMissingAudioAccess: Bool {
        phase == .streaming && !heardSound && silentSeconds >= Self.silenceHint
    }

    /// One short line for the panel's header. Failure reasons are shown separately.
    public var summary: String {
        switch phase {
        case .off: "LDAC is off"
        case .starting: "Switching to LDAC…"
        case .streaming: "Playing over LDAC"
        case .quiet: "LDAC on, nothing playing"
        case .reconnecting: "Reconnecting…"
        case .restoring: "Turning LDAC off…"
        case .failed: "LDAC is off"
        }
    }

    public mutating func begin() {
        self = StreamStatus()
        phase = .starting
    }

    public mutating func apply(_ event: WorkerEvent) {
        if case .failed(let reason) = event { failure = reason }
        // Late events must not turn the switch back on while stopping.
        guard isOn else { return }
        switch event {
        case .captureReady: phase = .quiet
        case .progress: phase = .streaming
        case .waitingForAudio, .suspended:
            phase = .quiet
            kbps = nil
            silentReadings = nil
        case .configured(let target), .targetBitrate(let target):
            if phase == .streaming { kbps = target }
        case .measuredBitrate(let rate):
            guard phase == .streaming else { return }
            kbps = rate
            history = Array((history + [rate]).suffix(Self.historyLength))
            if !heardSound { silentSeconds += 1 }
        case .level(let peak):
            if peak > -59 {
                heardSound = true
                heardSinceConnecting = true
                silentReadings = 0
            } else {
                silentReadings = silentReadings.map { $0 + 1 }
            }
        case .volume(let level):
            volume = level
            volumeUnavailable = level == nil
        case .reconnecting:
            // btpipe repeats this for every attempt, so only the first one knows.
            if phase != .reconnecting { wasPlaying = silentReadings.map { $0 < Self.longestGap } ?? false }
            silentReadings = nil
            heardSinceConnecting = false
            phase = .reconnecting
            kbps = nil
            volume = nil
            volumeUnavailable = false
        case .connecting, .negotiating, .closed, .failed, .ignored: break
        }
    }

    public mutating func setVolume(_ level: Int) {
        if volume != nil { volume = min(127, max(0, level)) }
    }

    /// Whether the headphones are off or away: they dropped out, or never connected in the first place.
    public func headphonesAreGone(wereConnected: Bool) -> Bool {
        phase == .reconnecting || phase == .starting && !wereConnected
    }

    /// What to tell the user once LDAC is off, or nil if all is well. Headphones that were already
    /// gone, such as turned off, aren't expected back.
    public static func switchOffProblem(_ problem: String?, reconnected: Bool, wereGone: Bool) -> String? {
        if let problem { return problem }
        if reconnected || wereGone { return nil }
        return "LDAC is off, but the headphones didn't reconnect. Choose them in the Bluetooth menu."
    }

    /// Turns btpipe's technical errors into something the user can act on.
    public static func explain(_ error: String?) -> String {
        guard let error, !error.isEmpty else { return "LDAC stopped unexpectedly. Try turning it on again." }
        let text = error.lowercased()
        if text.contains("bluetooth classic is unavailable") || text.contains("allow bluetooth access") {
            return "Allow Bluetooth for SqueezeJam in Privacy & Security settings."
        }
        if text.contains("powered off") { return "Bluetooth is turned off." }
        if text.contains("ldac") { return "These headphones aren't offering LDAC. (\(error))" }
        if text.contains("did not publish") || text.contains("not connected") || text.contains("timed out")
            || text.contains("connect peer") || text.contains("could not open") {
            return "Couldn't reach the headphones. Check they're on and nearby. (\(error))"
        }
        return "LDAC stopped: \(error)"
    }
}
