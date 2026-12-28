import AppKit
import SwiftUI
import XCTest
@testable import LDACSwitchKit

final class StatusTests: XCTestCase {
    private func parse(_ text: String) -> WorkerEvent? { WorkerEvent.parse(Data(text.utf8)) }

    private func streaming() -> StreamStatus {
        var status = StreamStatus()
        status.begin()
        for event: WorkerEvent in [.connecting, .configured(targetKbps: 990), .captureReady, .progress] { status.apply(event) }
        return status
    }

    func testParsesRealBtpipeLines() {
        XCTAssertEqual(parse(#"{"Playback":"Connecting"}"#), .connecting)
        XCTAssertEqual(parse(#"{"Playback":{"TrendSample":{"second":0,"media_submit_peak":{"secs":0,"nanos":48938458},"payload_kbps":973.29,"target_kbps":882}}}"#), .measuredBitrate(973))
        XCTAssertEqual(parse(#"{"Playback":{"BitrateChanged":{"target_kbps":882}}}"#), .targetBitrate(882))
        XCTAssertEqual(parse(#"{"Playback":{"AudioLevel":{"left_peak_db":-18.2,"right_peak_db":-17.2,"left_rms_db":-25,"right_rms_db":-24,"clipped":0,"spectrum_db":[]}}}"#), .level(peakDB: -17.2))
        XCTAssertEqual(parse(#"{"Playback":{"Reconnecting":{"reason":"gone","retry_in":{"secs":1,"nanos":0}}}}"#), .reconnecting(reason: "gone"))
        XCTAssertEqual(parse(#"{"Playback":{"WaitingForAudio":"Tap"}}"#), .waitingForAudio)
        XCTAssertEqual(parse(#"{"Error":"Bluetooth Classic is unavailable"}"#), .failed("Bluetooth Classic is unavailable"))
        XCTAssertEqual(parse(#"{"Playback":{"SomethingNew":{}}}"#), .ignored)
        XCTAssertNil(parse("not json"))
    }

    /// Replays a complete recording of the XM4 test when its path is supplied.
    func testReplaysRecordedSession() throws {
        guard let path = ProcessInfo.processInfo.environment["LDAC_RECORDING"] else { throw XCTSkip("no recording") }
        var status = StreamStatus(), buffer = LineBuffer(), phases: [StreamStatus.Phase] = []
        status.begin()
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        for start in stride(from: 0, to: data.count, by: 777) {
            for line in buffer.append(data[start..<min(start + 777, data.count)]) {
                status.apply(try XCTUnwrap(WorkerEvent.parse(line)))
                if phases.last != status.phase { phases.append(status.phase) }
            }
        }
        XCTAssertEqual(phases, [.starting, .quiet, .streaming])
        XCTAssertEqual(status.kbps, 990)
        XCTAssertEqual(status.history.count, 36)
        XCTAssertFalse(status.suspectsMissingAudioAccess)
    }

    func testLinesSplitAcrossChunks() {
        var buffer = LineBuffer()
        XCTAssertEqual(buffer.append(Data("ab".utf8)), [])
        XCTAssertEqual(buffer.append(Data("c\nde\nf".utf8)), [Data("abc".utf8), Data("de".utf8)])
        XCTAssertEqual(buffer.append(Data("\n".utf8)), [Data("f".utf8)])
    }

    func testDropAndRecovery() {
        var status = streaming()
        status.apply(.measuredBitrate(990))
        status.apply(.reconnecting(reason: "gone"))
        XCTAssertEqual(status.phase, .reconnecting)
        XCTAssertNil(status.kbps)
        XCTAssertTrue(status.isOn)
        for event: WorkerEvent in [.negotiating, .captureReady, .progress] { status.apply(event) }
        XCTAssertEqual(status.phase, .streaming)
    }

    func testDropoutRemembersWhetherSoundWasPlaying() {
        let gone = WorkerEvent.reconnecting(reason: "gone")
        func dropped(after events: [WorkerEvent]) -> StreamStatus {
            var status = streaming()
            (events + [gone]).forEach { status.apply($0) }
            return status
        }
        let sound = WorkerEvent.level(peakDB: -20), silence = WorkerEvent.level(peakDB: -60)
        XCTAssertFalse(dropped(after: [silence]).wasPlaying)
        XCTAssertTrue(dropped(after: [sound]).wasPlaying)
        XCTAssertTrue(dropped(after: [sound] + Array(repeating: silence, count: 59)).wasPlaying, "a gap between tracks")
        XCTAssertFalse(dropped(after: [sound] + Array(repeating: silence, count: 60)).wasPlaying, "paused")
        XCTAssertFalse(dropped(after: [sound, .waitingForAudio]).wasPlaying)

        var status = dropped(after: [sound])
        status.apply(gone)
        XCTAssertTrue(status.wasPlaying, "every reconnection attempt is reported")
        XCTAssertFalse(status.heardSinceConnecting)
        for event: WorkerEvent in [.captureReady, .progress, silence] { status.apply(event) }
        XCTAssertFalse(status.heardSinceConnecting, "still paused, so it needs resuming")
        status.apply(sound)
        XCTAssertTrue(status.heardSinceConnecting)
    }

    func testKnowsWhenTheHeadphonesAreGone() {
        var status = StreamStatus()
        status.begin()
        XCTAssertTrue(status.headphonesAreGone(wereConnected: false), "never turned on")
        XCTAssertFalse(status.headphonesAreGone(wereConnected: true), "still switching over")
        status = streaming()
        XCTAssertFalse(status.headphonesAreGone(wereConnected: false), "turned on after LDAC was")
        status.apply(.reconnecting(reason: "gone"))
        XCTAssertTrue(status.headphonesAreGone(wereConnected: true), "dropped out")
    }

    func testHeadphonesThatWereOffAreNotAProblem() {
        func problem(_ problem: String? = nil, reconnected: Bool, wereGone: Bool) -> String? {
            StreamStatus.switchOffProblem(problem, reconnected: reconnected, wereGone: wereGone)
        }
        XCTAssertNil(problem(reconnected: true, wereGone: false))
        XCTAssertNil(problem(reconnected: false, wereGone: true), "turned off before LDAC was")
        XCTAssertNotNil(problem(reconnected: false, wereGone: false), "should have come back")
        XCTAssertEqual(problem("x", reconnected: false, wereGone: true), "x", "real problems still show")
    }

    func testLateEventsCannotTurnItBackOn() {
        for phase: StreamStatus.Phase in [.off, .restoring, .failed("x")] {
            var status = streaming()
            status.phase = phase
            status.apply(.progress)
            status.apply(.captureReady)
            XCTAssertEqual(status.phase, phase)
        }
    }

    func testBitrateIsShownOnlyWhileOn() {
        for phase: StreamStatus.Phase in [.off, .restoring, .failed("x")] {
            var status = streaming()
            status.apply(.measuredBitrate(990))
            XCTAssertEqual(status.kbps, 990)
            status.phase = phase
            XCTAssertNil(status.kbps)
            // A late reading must not bring it back.
            status.apply(.measuredBitrate(990))
            status.apply(.targetBitrate(660))
            XCTAssertNil(status.kbps)
        }
        var status = StreamStatus()
        status.begin()
        XCTAssertNil(status.kbps)
    }

    func testSpeakersStepTheVolumeByATenthWithinItsRange() {
        XCTAssertEqual(VolumeSlider.stepped(64, by: 0.1), 77)
        XCTAssertEqual(VolumeSlider.stepped(64, by: -0.1), 51)
        XCTAssertEqual(VolumeSlider.stepped(5, by: -0.1), 0)
        XCTAssertEqual(VolumeSlider.stepped(120, by: 0.1), 127)
    }

    func testSilenceHintNeedsContinuousSilence() {
        var silent = streaming(), audible = streaming()
        audible.apply(.level(peakDB: -20))
        for _ in 0..<StreamStatus.silenceHint {
            silent.apply(.level(peakDB: -60))
            silent.apply(.measuredBitrate(990))
            audible.apply(.measuredBitrate(990))
        }
        XCTAssertTrue(silent.suspectsMissingAudioAccess)
        XCTAssertFalse(audible.suspectsMissingAudioAccess)
    }

    func testVolume() throws {
        XCTAssertEqual(parse(#"{"Playback":{"VolumeChanged":{"Hardware":{"level":42}}}}"#), .volume(42))
        XCTAssertEqual(parse(#"{"Playback":{"VolumeChanged":"Software"}}"#), .volume(nil))
        XCTAssertEqual(String(decoding: volumeControlLine(200), as: UTF8.self), "{\"Volume\":127}\n")
        var status = streaming()
        status.setVolume(90)
        XCTAssertNil(status.volume, "volume must stay unknown until the headphones report it")
        status.apply(.volume(42))
        status.setVolume(90)
        XCTAssertEqual(status.volume, 90)
        status.apply(.reconnecting(reason: "gone"))
        XCTAssertNil(status.volume)
        status.apply(.volume(nil))
        XCTAssertTrue(status.volumeUnavailable)
    }

    func testHistoryIsBounded() {
        var status = streaming()
        for rate in 0..<200 { status.apply(.measuredBitrate(rate)) }
        XCTAssertEqual(status.history.count, StreamStatus.historyLength)
        XCTAssertEqual(status.history.last, 199)
    }

    func testControlLinesAreSingleJSONLines() throws {
        for quality in Quality.allCases {
            let line = quality.controlLine
            XCTAssertEqual(line.filter { $0 == 0x0A }.count, 1)
            XCTAssertNotNil(try JSONSerialization.jsonObject(with: line) as? [String: Any])
        }
    }

    /// Writes pictures of the panel for a visual check when a folder is supplied.
    @MainActor func testRenderPanel() throws {
        guard let folder = ProcessInfo.processInfo.environment["LDAC_SNAPSHOTS"] else { throw XCTSkip("no folder") }
        var live = streaming()
        for rate in [990, 990, 882, 660, 660, 768, 882] + Array(repeating: 990, count: 30) + [882, 768, 768, 882] + Array(repeating: 990, count: 19) { live.apply(.measuredBitrate(rate)) }
        live.apply(.level(peakDB: -20))
        live.apply(.volume(70))
        var failed = StreamStatus()
        failed.phase = .failed(StreamStatus.explain("Classic L2CAP channel open timed out"))
        let shots: [(String, StreamStatus, NSAppearance.Name)] = [
            ("off", StreamStatus(), .darkAqua), ("live", live, .darkAqua), ("failed", failed, .darkAqua), ("light", live, .aqua),
        ]
        for (name, status, appearance) in shots {
            let view = NSHostingView(rootView: PanelView(
                status: status, headphones: [Headphones(id: "a", name: "My Headphones"), Headphones(id: "b", name: "Other")],
                selection: .constant("a"), quality: .constant(.best), showsBitrate: .constant(true), opensAtLogin: .constant(true), toggle: { _ in }, setVolume: { _ in },
                openAudioSettings: {}, quit: {})
                .background(Color(nsColor: .windowBackgroundColor)))
            view.appearance = NSAppearance(named: appearance)
            view.frame.size = view.fittingSize
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            try XCTUnwrap(image.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: folder).appending(path: "\(name).png"))
        }
    }
}
