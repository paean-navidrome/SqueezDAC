import CoreBluetooth
import IOBluetooth
import LDACSwitchKit

/// Bluetooth permission, the paired headphone list, and reconnecting through macOS.
@MainActor
final class Bluetooth: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager?

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {}

    var isAllowed: Bool { CBManager.authorization == .allowedAlways }

    /// Shows the macOS prompt if needed and waits for the answer.
    func requestAccess() async -> Bool {
        if CBManager.authorization == .notDetermined {
            manager = CBCentralManager(delegate: self, queue: nil)
            while CBManager.authorization == .notDetermined { try? await Task.sleep(for: .milliseconds(200)) }
            manager = nil
        }
        return isAllowed
    }

    func pairedHeadphones() -> [Headphones] {
        guard isAllowed else { return [] }
        let audio = devices.filter { $0.deviceClassMajor == UInt32(kBluetoothDeviceClassMajorAudio) }
        return audio.sorted { ($0.isConnected() ? 0 : 1, $0.name ?? "") < ($1.isConnected() ? 0 : 1, $1.name ?? "") }
            .compactMap { device in address(device).map { Headphones(id: $0, name: device.name ?? $0) } }
    }

    private var devices: [IOBluetoothDevice] { IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [] }

    private func address(_ device: IOBluetoothDevice) -> String? {
        device.addressString?.lowercased().replacingOccurrences(of: ":", with: "-")
    }

    func isConnected(_ wanted: String) -> Bool {
        devices.first { address($0) == wanted }?.isConnected() ?? false
    }

    /// Connects the way the Bluetooth menu does, and waits until macOS lists the headphones as an output.
    func reconnect(_ wanted: String, attempts: Int) async -> AudioDeviceIDResult {
        guard let device = devices.first(where: { address($0) == wanted }) else { return .notFound }
        for attempt in 1...attempts {
            // The LDAC session can leave a link without audio. macOS only sets up its own
            // audio on a fresh link, so close that one first.
            if device.isConnected() {
                if let id = await output(wanted, within: 1.5) { return .ready(id) }
                device.closeConnection()
                await wait(upTo: 4) { !device.isConnected() }
            }
            log.notice("reconnect attempt \(attempt), old link closed: \(!device.isConnected())")
            device.openConnection(self)
            if let id = await output(wanted, within: 7) { return .ready(id) }
        }
        return .notFound
    }

    private func output(_ wanted: String, within seconds: Double) async -> UInt32? {
        await wait(upTo: seconds) { AudioOutputs.headset(wanted) != nil }
        return AudioOutputs.headset(wanted)
    }

    private func wait(upTo seconds: Double, until done: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(200)) }
    }

    enum AudioDeviceIDResult { case ready(UInt32), notFound }

    @objc func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) {
        log.notice("reconnect result: \(status)")
    }
}
