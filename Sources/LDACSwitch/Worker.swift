import Foundation
import LDACSwitchKit
import os

let log = Logger(subsystem: "local.ldacswitch", category: "app")

/// Runs the bundled btpipe and reports its events on the main actor.
/// btpipe stops by itself if this app dies, because its stdin closes.
@MainActor
final class Worker {
    private let process = Process()
    private let input = Pipe()
    private(set) var isRunning = false

    init(address: String, quality: Quality,
         onEvent: @escaping @MainActor (WorkerEvent) -> Void,
         onExit: @escaping @MainActor (Int32) -> Void) throws {
        let output = Pipe(), errors = Pipe()
        process.executableURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/btpipe")
        process.arguments = ["--tui-events", "stream", "--takeover", "--input", "tap", "--reconnect",
                             "--sample-rate", "48000", "--bitrate", quality.argument, "--", address]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors

        let finished = DispatchGroup()
        finished.enter()
        process.terminationHandler = { _ in finished.leave() }
        finished.enter()
        Self.readLines(output.fileHandleForReading, done: { finished.leave() }) { line in
            guard let event = WorkerEvent.parse(line) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { onEvent(event) } }
        }
        Self.readLines(errors.fileHandleForReading, done: {}) { line in
            log.info("btpipe: \(String(decoding: line, as: UTF8.self), privacy: .public)")
        }
        try process.run()
        isRunning = true
        // Report the exit only after every buffered event has been delivered.
        finished.notify(queue: .main) { [weak self, process] in
            MainActor.assumeIsolated {
                self?.isRunning = false
                onExit(process.terminationStatus)
            }
        }
    }

    private nonisolated static func readLines(_ handle: FileHandle, done: @escaping () -> Void,
                                              line: @escaping (Data) -> Void) {
        Thread.detachNewThread {
            var buffer = LineBuffer()
            while case let chunk = handle.availableData, !chunk.isEmpty {
                buffer.append(chunk).forEach(line)
            }
            done()
        }
    }

    /// Sends one line of btpipe's control protocol.
    func send(_ line: Data) {
        guard isRunning else { return }
        do { try input.fileHandleForWriting.write(contentsOf: line) }
        catch { log.error("could not update btpipe: \(error.localizedDescription, privacy: .public)") }
    }

    func stop() {
        guard isRunning else { return }
        process.terminate()
        let process = process
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}
