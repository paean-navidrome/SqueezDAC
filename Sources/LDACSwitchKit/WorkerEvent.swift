import Foundation

/// LDAC quality choices and how btpipe spells them on its command line and in live updates.
public enum Quality: String, CaseIterable, Identifiable, Sendable {
    case stable, balanced, best
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .best: "Best"
        case .balanced: "Balanced"
        case .stable: "Stable"
        }
    }

    public var detail: String {
        switch self {
        case .best: "Up to 990 kbps"
        case .balanced: "Up to 660 kbps"
        case .stable: "330 kbps, fewest dropouts"
        }
    }

    public var argument: String {
        switch self {
        case .best: "auto"
        case .balanced: "auto-max:660"
        case .stable: "330"
        }
    }

    /// One line of btpipe's control protocol. Must match the 48 kHz stream the app starts.
    public var controlLine: Data {
        let bitrate = switch self {
        case .best: #""Auto""#
        case .balanced: #"{"AutoMax":660}"#
        case .stable: #"{"Fixed":330}"#
        }
        return Data((#"{"Configure":{"sample_rate":"Hz48000","bit_depth":"Float32","bitrate":"#
            + bitrate + #","channel_mode":"Stereo","crossfeed":"Off"}}"# + "\n").utf8)
    }
}

/// Asks btpipe to change the headphones' own volume, from 0 to 127.
public func volumeControlLine(_ level: Int) -> Data {
    Data("{\"Volume\":\(min(127, max(0, level)))}\n".utf8)
}

/// The parts of btpipe's JSON event stream that the app uses.
public enum WorkerEvent: Equatable, Sendable {
    case connecting, negotiating, captureReady, waitingForAudio, suspended, progress, closed
    case configured(targetKbps: Int)
    case targetBitrate(Int)
    case measuredBitrate(Int)
    case level(peakDB: Double)
    case reconnecting(reason: String)
    /// Headphone volume from 0 to 127, or nil when the headphones don't allow remote control.
    case volume(Int?)
    case failed(String)
    case ignored

    public static func parse(_ line: Data) -> WorkerEvent? {
        guard let root = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        if let message = root["Error"] as? String { return .failed(message) }
        guard let playback = root["Playback"] else { return .ignored }
        if let name = playback as? String {
            return switch name {
            case "Connecting": .connecting
            case "Negotiating": .negotiating
            case "Suspended": .suspended
            default: .ignored
            }
        }
        guard let (name, value) = (playback as? [String: Any])?.first else { return nil }
        let body = value as? [String: Any] ?? [:]
        func number(_ key: String) -> Double? { (body[key] as? NSNumber)?.doubleValue }
        switch name {
        case "Configured", "SettingsChanged":
            return number("target_kbps").map { .configured(targetKbps: Int($0)) }
        case "BitrateChanged": return number("target_kbps").map { .targetBitrate(Int($0)) }
        case "TrendSample": return number("payload_kbps").map { .measuredBitrate(Int($0.rounded())) }
        case "AudioLevel":
            guard let left = number("left_peak_db"), let right = number("right_peak_db") else { return nil }
            return .level(peakDB: max(left, right))
        case "VolumeChanged":
            let level = (body["Hardware"] as? [String: Any])?["level"] as? NSNumber
            return .volume(level?.intValue)
        case "Reconnecting": return .reconnecting(reason: body["reason"] as? String ?? "")
        case "CaptureReady": return .captureReady
        case "WaitingForAudio": return .waitingForAudio
        case "Progress": return .progress
        case "Closed": return .closed
        default: return .ignored
        }
    }
}

/// Splits a byte stream into lines, keeping any partial line for the next chunk.
public struct LineBuffer: Sendable {
    private var pending = Data()
    public init() {}
    public mutating func append(_ chunk: Data) -> [Data] {
        pending.append(chunk)
        var lines: [Data] = []
        while let end = pending.firstIndex(of: 0x0A) {
            lines.append(Data(pending[pending.startIndex..<end]))
            pending = Data(pending[pending.index(after: end)...])
        }
        return lines
    }
}
