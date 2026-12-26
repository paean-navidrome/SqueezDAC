import Foundation
import ServiceManagement

/// Whether macOS opens the app at login. macOS keeps the setting, and also lists it in
/// System Settings under Login Items, so read it again whenever the panel opens.
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var isOn = SMAppService.mainApp.status == .enabled

    func refresh() { isOn = SMAppService.mainApp.status == .enabled }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log.error("could not change open at login: \(error.localizedDescription, privacy: .public)")
        }
        refresh()
        log.notice("open at login: \(self.isOn)")
        // Turned off in System Settings, where only the user can turn it back on.
        if on, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}
